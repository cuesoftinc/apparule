package ads

import (
	"context"
	"fmt"
	"strconv"
	"strings"
	"time"

	"github.com/redis/go-redis/v9"
)

// Redis is Counters on the Redis the rate limiter already uses.
//
// Keys: claim:<serve>:<kind> (NX, ttl), freq:<viewer>:<campaign>:<placement>:<day>,
// cnt:<campaign>:<placement>:<day>:<imp|clk>, hll:<campaign>:<placement>:<day>,
// and the set dirty of cnt prefixes a drain has not taken yet.
type Redis struct {
	client *redis.Client
	prefix string
}

func NewRedis(client *redis.Client, prefix string) *Redis {
	return &Redis{client: client, prefix: prefix}
}

func (r *Redis) key(parts ...string) string {
	k := "ads:" + strings.Join(parts, ":")
	if r.prefix != "" {
		return r.prefix + ":" + k
	}
	return k
}

func (r *Redis) Claim(ctx context.Context, serveID, kind string, ttl time.Duration) (bool, error) {
	return r.client.SetNX(ctx, r.key("claim", serveID, kind), 1, ttl).Result()
}

func (r *Redis) Frequency(ctx context.Context, viewerID, campaignID, placement, day string) (int, error) {
	k := r.key("freq", viewerID, campaignID, placement, day)
	pipe := r.client.TxPipeline()
	incr := pipe.Incr(ctx, k)
	pipe.Expire(ctx, k, 48*time.Hour)
	if _, err := pipe.Exec(ctx); err != nil {
		return 0, err
	}
	return int(incr.Val()), nil
}

func (r *Redis) Count(ctx context.Context, campaignID, placement, day, kind, viewerID string) error {
	field := "imp"
	if kind == EventClick {
		field = "clk"
	}
	base := strings.Join([]string{campaignID, placement, day}, ":")
	pipe := r.client.TxPipeline()
	pipe.Incr(ctx, r.key("cnt", base, field))
	pipe.Expire(ctx, r.key("cnt", base, field), 72*time.Hour)
	if kind == EventImpression {
		pipe.PFAdd(ctx, r.key("hll", base), viewerID)
		pipe.Expire(ctx, r.key("hll", base), 72*time.Hour)
	}
	pipe.SAdd(ctx, r.key("dirty"), base)
	_, err := pipe.Exec(ctx)
	return err
}

// Drain pops each dirty member, then takes its counts with GETDEL, so two
// instances never take the same count; a writer that adds after the take
// marks the member dirty again for the next drain.
func (r *Redis) Drain(ctx context.Context) ([]Delta, error) {
	var out []Delta
	for {
		base, err := r.client.SPop(ctx, r.key("dirty")).Result()
		if err == redis.Nil {
			return out, nil
		}
		if err != nil {
			return out, err
		}
		parts := strings.Split(base, ":")
		if len(parts) != 3 {
			continue
		}
		d := Delta{CampaignID: parts[0], Placement: parts[1], Day: parts[2]}
		if d.Impressions, err = r.take(ctx, r.key("cnt", base, "imp")); err != nil {
			return out, err
		}
		if d.Clicks, err = r.take(ctx, r.key("cnt", base, "clk")); err != nil {
			return out, err
		}
		if d.Impressions == 0 && d.Clicks == 0 {
			continue
		}
		if d.Reach, err = r.client.PFCount(ctx, r.key("hll", base)).Result(); err != nil {
			return out, err
		}
		out = append(out, d)
	}
}

func (r *Redis) take(ctx context.Context, key string) (int64, error) {
	s, err := r.client.GetDel(ctx, key).Result()
	if err == redis.Nil {
		return 0, nil
	}
	if err != nil {
		return 0, err
	}
	n, err := strconv.ParseInt(s, 10, 64)
	if err != nil {
		return 0, fmt.Errorf("counter %s: %w", key, err)
	}
	return n, nil
}

func (r *Redis) Ping(ctx context.Context) error { return r.client.Ping(ctx).Err() }
