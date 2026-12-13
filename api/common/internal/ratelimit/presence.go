package ratelimit

import (
	"context"
	"encoding/json"
	"fmt"
	"strconv"
	"time"

	"github.com/redis/go-redis/v9"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
)

// roomTTL outlives any live stream (the cap is 4 hours) so an abandoned room
// cleans itself up.
const roomTTL = 6 * time.Hour

// Presence keeps live rooms in Redis: a sorted set of viewers scored by their
// last sighting, a set of every account that joined, and pub/sub pings for
// api/realtime on the channel `live:<stream id>`. It satisfies service.Presence.
type Presence struct {
	client *redis.Client
	prefix string
	window time.Duration
}

// NewPresence returns nil when REDIS_HOST is unset; the service then counts in process.
func NewPresence(cfg config.Redis, window time.Duration) *Presence {
	l := New(cfg)
	if l == nil {
		return nil
	}
	return &Presence{client: l.client, prefix: cfg.KeyPrefix, window: window}
}

func (p *Presence) key(kind, stream string) string {
	k := fmt.Sprintf("live:%s:%s", stream, kind)
	if p.prefix != "" {
		return p.prefix + ":" + k
	}
	return k
}

// Channel is where a room's pings are published.
func (p *Presence) Channel(stream string) string {
	if p.prefix != "" {
		return p.prefix + ":live:" + stream
	}
	return "live:" + stream
}

func score(t time.Time) float64 { return float64(t.UnixMilli()) }

func (p *Presence) Join(ctx context.Context, stream, account string) (bool, error) {
	pipe := p.client.TxPipeline()
	pipe.ZAdd(ctx, p.key("v", stream), redis.Z{Score: score(time.Now()), Member: account})
	pipe.Expire(ctx, p.key("v", stream), roomTTL)
	added := pipe.SAdd(ctx, p.key("u", stream), account)
	pipe.Expire(ctx, p.key("u", stream), roomTTL)
	if _, err := pipe.Exec(ctx); err != nil {
		return false, err
	}
	return added.Val() > 0, nil
}

func (p *Presence) Touch(ctx context.Context, stream, account string) error {
	return p.client.ZAddArgs(ctx, p.key("v", stream), redis.ZAddArgs{XX: true, Members: []redis.Z{{Score: score(time.Now()), Member: account}}}).Err()
}

func (p *Presence) Count(ctx context.Context, stream string) (int, error) {
	k := p.key("v", stream)
	cutoff := score(time.Now().Add(-p.window))
	if err := p.client.ZRemRangeByScore(ctx, k, "-inf", fmt.Sprintf("(%f", cutoff)).Err(); err != nil {
		return 0, err
	}
	n, err := p.client.ZCount(ctx, k, fmt.Sprintf("(%f", cutoff), "+inf").Result()
	return int(n), err
}

func (p *Presence) Unique(ctx context.Context, stream string) (int, error) {
	n, err := p.client.SCard(ctx, p.key("u", stream)).Result()
	return int(n), err
}

func (p *Presence) React(ctx context.Context, stream, kind string, n int) error {
	pipe := p.client.TxPipeline()
	pipe.HIncrBy(ctx, p.key("r", stream), kind, int64(n))
	pipe.Expire(ctx, p.key("r", stream), roomTTL)
	_, err := pipe.Exec(ctx)
	return err
}

func (p *Presence) Reactions(ctx context.Context, stream string) (map[string]int, error) {
	raw, err := p.client.HGetAll(ctx, p.key("r", stream)).Result()
	if err != nil {
		return nil, err
	}
	out := make(map[string]int, len(raw))
	for k, v := range raw {
		n, _ := strconv.Atoi(v)
		out[k] = n
	}
	return out, nil
}

func (p *Presence) Forget(ctx context.Context, stream string) error {
	return p.client.Del(ctx, p.key("v", stream), p.key("u", stream), p.key("r", stream)).Err()
}

func (p *Presence) Publish(ctx context.Context, stream string, frame any) error {
	raw, err := json.Marshal(frame)
	if err != nil {
		return err
	}
	return p.client.Publish(ctx, p.Channel(stream), raw).Err()
}

func (p *Presence) Close() error { return p.client.Close() }
