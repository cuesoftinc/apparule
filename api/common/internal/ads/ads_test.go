package ads

import (
	"context"
	"os"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/redis/go-redis/v9"
)

func TestServeTokensAreSignedAndTamperProof(t *testing.T) {
	s := NewSigner([]byte("secret"))
	now := time.Now()
	token, sv := s.Issue("c1", "v1", PlacementFeed, time.Hour, now)
	got, err := s.Parse(token)
	if err != nil || got != sv || got.CampaignID != "c1" || got.ViewerID != "v1" || got.Placement != PlacementFeed || got.ExpiresAt != now.Add(time.Hour).Unix() {
		t.Fatalf("parse: %+v %v", got, err)
	}
	other, _ := s.Issue("c1", "v1", PlacementFeed, time.Hour, now)
	if other == token {
		t.Fatalf("two tokens for the same card are equal: each serve is single-use")
	}
	parts := strings.Split(token, ".")
	bad := map[string]string{
		"empty":           "",
		"no signature":    parts[0] + "." + parts[1],
		"other signature": parts[0] + "." + parts[1] + "." + strings.Split(other, ".")[2],
		"other payload":   parts[0] + "." + strings.Split(other, ".")[1] + "." + parts[2],
		"wrong version":   "s2." + parts[1] + "." + parts[2],
		"trailing":        token + ".x",
		"not base64":      "s1.%%%." + parts[2],
	}
	for name, tok := range bad {
		if _, err := s.Parse(tok); err == nil {
			t.Fatalf("%s: accepted", name)
		}
	}
	if _, err := NewSigner([]byte("another")).Parse(token); err == nil {
		t.Fatalf("a token verified under another key")
	}
	if NewSigner(nil) != nil {
		t.Fatalf("an empty secret made a signer")
	}
	var none *Signer
	if _, err := none.Parse(token); err == nil {
		t.Fatalf("a nil signer parsed a token")
	}
}

// counters runs the same contract over both implementations.
func counters(t *testing.T, c Counters) {
	ctx := context.Background()
	if err := c.Ping(ctx); err != nil {
		t.Fatal(err)
	}
	// A serve id has one use per kind, even under concurrency.
	var wg sync.WaitGroup
	var mu sync.Mutex
	firsts := 0
	for i := 0; i < 20; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			ok, err := c.Claim(ctx, "serve-1", EventImpression, time.Hour)
			if err != nil {
				t.Error(err)
			}
			if ok {
				mu.Lock()
				firsts++
				mu.Unlock()
			}
		}()
	}
	wg.Wait()
	if firsts != 1 {
		t.Fatalf("%d claims won, want 1", firsts)
	}
	if ok, _ := c.Claim(ctx, "serve-1", EventClick, time.Hour); !ok {
		t.Fatalf("a click shares the impression's single use")
	}
	// Frequency counts up per viewer, campaign, placement and day.
	for want := 1; want <= 4; want++ {
		if n, err := c.Frequency(ctx, "v", "c", PlacementFeed, "2026-12-05"); err != nil || n != want {
			t.Fatalf("frequency %d %v, want %d", n, err, want)
		}
	}
	if n, _ := c.Frequency(ctx, "v", "c", PlacementStory, "2026-12-05"); n != 1 {
		t.Fatalf("placements share a frequency count")
	}
	if n, _ := c.Frequency(ctx, "w", "c", PlacementFeed, "2026-12-05"); n != 1 {
		t.Fatalf("viewers share a frequency count")
	}
	// Counts are taken once: a drain returns them and the next returns nothing.
	for i := 0; i < 5; i++ {
		_ = c.Count(ctx, "c9", PlacementFeed, "2026-12-05", EventImpression, "v"+string(rune('a'+i%3)))
	}
	_ = c.Count(ctx, "c9", PlacementFeed, "2026-12-05", EventClick, "va")
	_ = c.Count(ctx, "c9", PlacementStory, "2026-12-05", EventImpression, "va")
	got, err := c.Drain(ctx)
	if err != nil {
		t.Fatal(err)
	}
	byKey := map[string]Delta{}
	for _, d := range got {
		byKey[d.CampaignID+d.Placement] = d
	}
	feed := byKey["c9"+PlacementFeed]
	if len(got) != 2 || feed.Impressions != 5 || feed.Clicks != 1 || feed.Reach != 3 || feed.Day != "2026-12-05" || byKey["c9"+PlacementStory].Impressions != 1 {
		t.Fatalf("drain: %+v", got)
	}
	if again, _ := c.Drain(ctx); len(again) != 0 {
		t.Fatalf("a second drain returned %+v", again)
	}
	// New counts after a drain are counted from zero, reach keeps the day's distinct viewers.
	_ = c.Count(ctx, "c9", PlacementFeed, "2026-12-05", EventImpression, "vz")
	after, _ := c.Drain(ctx)
	if len(after) != 1 || after[0].Impressions != 1 || after[0].Reach != 4 {
		t.Fatalf("after a drain: %+v", after)
	}
}

func TestMemoryCounters(t *testing.T) {
	m := NewMemory()
	counters(t, m)
	m.Down = true
	ctx := context.Background()
	if _, err := m.Claim(ctx, "x", EventImpression, time.Hour); err == nil {
		t.Fatalf("a downed counter claimed")
	}
	if _, err := m.Frequency(ctx, "v", "c", PlacementFeed, "d"); err == nil {
		t.Fatalf("a downed counter counted")
	}
	if m.Ping(ctx) == nil {
		t.Fatalf("a downed counter answered a ping")
	}
}

// TestRedisCounters runs the same contract on a real Redis: TEST_REDIS_ADDR=host:port.
func TestRedisCounters(t *testing.T) {
	addr := os.Getenv("TEST_REDIS_ADDR")
	if addr == "" {
		t.Skip("TEST_REDIS_ADDR is not set")
	}
	client := redis.NewClient(&redis.Options{Addr: addr})
	t.Cleanup(func() { _ = client.Close() })
	prefix := "adtest" + time.Now().Format("150405.000000")
	t.Cleanup(func() {
		keys, _ := client.Keys(context.Background(), prefix+":*").Result()
		if len(keys) > 0 {
			client.Del(context.Background(), keys...)
		}
	})
	counters(t, NewRedis(client, prefix))
	// A Redis that cannot be reached is an error, never a silent zero.
	dead := NewRedis(redis.NewClient(&redis.Options{Addr: "127.0.0.1:1", DialTimeout: 100 * time.Millisecond, MaxRetries: -1}), prefix)
	if _, err := dead.Frequency(context.Background(), "v", "c", PlacementFeed, "d"); err == nil {
		t.Fatalf("an unreachable Redis counted")
	}
	if _, err := dead.Drain(context.Background()); err == nil {
		t.Fatalf("an unreachable Redis drained")
	}
}
