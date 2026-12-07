package ratelimit

import (
	"context"
	"encoding/json"
	"testing"
	"time"

	"github.com/alicebob/miniredis/v2"
	"github.com/redis/go-redis/v9"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
)

func newPresence(t *testing.T, prefix string) (*Presence, *miniredis.Miniredis) {
	t.Helper()
	mr := miniredis.RunT(t)
	host, port := mr.Host(), mr.Port()
	p := NewPresence(config.Redis{Host: host, Port: port, KeyPrefix: prefix}, 45*time.Second)
	if p == nil {
		t.Fatal("a configured Redis gave no presence")
	}
	t.Cleanup(func() { _ = p.Close() })
	return p, mr
}

func TestNewPresenceIsNilWithoutRedis(t *testing.T) {
	if NewPresence(config.Redis{}, time.Minute) != nil {
		t.Fatal("no REDIS_HOST must give no presence, so the service counts in process")
	}
}

func TestPresenceCountsViewersWithinTheWindowAndUniquesForever(t *testing.T) {
	p, mr := newPresence(t, "test")
	ctx := context.Background()
	for _, who := range []string{"a", "b", "c"} {
		first, err := p.Join(ctx, "s1", who)
		if err != nil || !first {
			t.Fatalf("join %s: first=%v err=%v", who, first, err)
		}
	}
	if first, _ := p.Join(ctx, "s1", "a"); first {
		t.Fatal("a second join is not a first")
	}
	if n, _ := p.Count(ctx, "s1"); n != 3 {
		t.Fatalf("viewers: %d", n)
	}
	if n, _ := p.Unique(ctx, "s1"); n != 3 {
		t.Fatalf("unique: %d", n)
	}
	if n, _ := p.Count(ctx, "other-room"); n != 0 {
		t.Fatalf("another room: %d", n)
	}
	// Touch refreshes a viewer who joined and never adds one who did not.
	if err := p.Touch(ctx, "s1", "stranger"); err != nil {
		t.Fatal(err)
	}
	if n, _ := p.Count(ctx, "s1"); n != 3 {
		t.Fatalf("a touch added a viewer: %d", n)
	}
	// Viewers not seen for the window drop out; the unique count keeps them.
	old := float64(time.Now().Add(-time.Minute).UnixMilli())
	if _, err := mr.ZAdd("test:live:s1:v", old, "b"); err != nil {
		t.Fatal(err)
	}
	if n, _ := p.Count(ctx, "s1"); n != 2 {
		t.Fatalf("viewers after b went quiet: %d", n)
	}
	if err := p.Touch(ctx, "s1", "c"); err != nil {
		t.Fatal(err)
	}
	if n, _ := p.Unique(ctx, "s1"); n != 3 {
		t.Fatalf("unique after b left: %d", n)
	}
	if err := p.Forget(ctx, "s1"); err != nil {
		t.Fatal(err)
	}
	if n, _ := p.Count(ctx, "s1"); n != 0 {
		t.Fatalf("after forget: %d", n)
	}
	if n, _ := p.Unique(ctx, "s1"); n != 0 {
		t.Fatalf("unique after forget: %d", n)
	}
	if ttl := mr.TTL("test:live:s2:v"); ttl != 0 {
		t.Fatalf("an unused room has a key: %v", ttl)
	}
	_, _ = p.Join(ctx, "s2", "a")
	if ttl := mr.TTL("test:live:s2:v"); ttl <= 0 || ttl > roomTTL {
		t.Fatalf("a room cleans itself up: ttl %v", ttl)
	}
}

func TestPresencePublishesPointersOnTheRoomChannel(t *testing.T) {
	p, mr := newPresence(t, "")
	ctx := context.Background()
	sub := redis.NewClient(&redis.Options{Addr: mr.Addr()})
	defer sub.Close()
	ps := sub.Subscribe(ctx, "live:s1")
	defer ps.Close()
	if _, err := ps.Receive(ctx); err != nil {
		t.Fatal(err)
	}
	if err := p.Publish(ctx, "s1", map[string]any{"t": "live.comments", "live_id": "s1"}); err != nil {
		t.Fatal(err)
	}
	select {
	case msg := <-ps.Channel():
		var frame map[string]any
		if err := json.Unmarshal([]byte(msg.Payload), &frame); err != nil || frame["t"] != "live.comments" || frame["live_id"] != "s1" {
			t.Fatalf("frame: %q %v", msg.Payload, err)
		}
	case <-time.After(2 * time.Second):
		t.Fatal("no ping reached the room channel")
	}
	if got := p.Channel("s1"); got != "live:s1" {
		t.Fatalf("channel: %s", got)
	}
	if got := (&Presence{prefix: "stg"}).Channel("s1"); got != "stg:live:s1" {
		t.Fatalf("prefixed channel: %s", got)
	}
}
