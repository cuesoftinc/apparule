package testredis

import (
	"context"
	"os"
	"testing"
	"time"

	"github.com/alicebob/miniredis/v2"
	"github.com/redis/go-redis/v9"
)

func client(t *testing.T) (*redis.Client, *miniredis.Miniredis) {
	t.Helper()
	if addr := os.Getenv("TEST_REDIS_ADDR"); addr != "" {
		c := redis.NewClient(&redis.Options{Addr: addr})
		t.Cleanup(func() { _ = c.Close() })
		return c, nil
	}
	m := miniredis.RunT(t)
	c := redis.NewClient(&redis.Options{Addr: m.Addr()})
	t.Cleanup(func() { _ = c.Close() })
	return c, m
}

func TestSweepDeletesOnlyPrefixesWhoseRunIsGone(t *testing.T) {
	c, _ := client(t)
	ctx := context.Background()
	dead := Root + "1000000000000000001"
	for _, k := range []string{dead + ":ads:dirty", dead + ":ads:cnt:c:feed:d:imp"} {
		if err := c.Set(ctx, k, 1, 0).Err(); err != nil {
			t.Fatal(err)
		}
	}
	if err := c.Set(ctx, "other:ads:dirty", 1, 0).Err(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { c.Del(ctx, "other:ads:dirty", dead+":ads:dirty", dead+":ads:cnt:c:feed:d:imp") })
	var live string
	t.Run("live", func(t *testing.T) {
		live = Prefix(t, c)
		if err := c.Set(ctx, live+":ads:dirty", 1, 0).Err(); err != nil {
			t.Fatal(err)
		}
		if n, _ := Count(ctx, c, dead); n != 0 {
			t.Errorf("Prefix left %d keys of a dead run", n)
		}
		swept, err := Sweep(ctx, c)
		if err != nil || len(swept) != 0 {
			t.Errorf("swept %v, %v while the run is live", swept, err)
		}
		if n, _ := Count(ctx, c, live); n != 2 {
			t.Errorf("live run has %d keys; want 2", n)
		}
	})
	if n, _ := Count(ctx, c, live); n != 0 {
		t.Errorf("the ended run left %d keys", n)
	}
	if n, _ := c.Exists(ctx, "other:ads:dirty").Result(); n != 1 {
		t.Error("a key outside the test root was deleted")
	}
}

// A killed run stops refreshing its alive key; once it expires, Sweep takes the rest.
func TestSweepTakesAKilledRunAfterItsAliveKeyExpires(t *testing.T) {
	c, m := client(t)
	if m == nil {
		t.Skip("needs miniredis to move time")
	}
	ctx := context.Background()
	p := Root + "1000000000000000002"
	_ = c.Set(ctx, alive(p), 1, AliveTTL).Err()
	_ = c.SAdd(ctx, p+":ads:dirty", "c:feed:d").Err()
	if swept, _ := Sweep(ctx, c); len(swept) != 0 {
		t.Fatalf("swept %v before the alive key expired", swept)
	}
	m.FastForward(AliveTTL + time.Second)
	if swept, err := Sweep(ctx, c); err != nil || len(swept) != 1 || swept[0] != p {
		t.Fatalf("swept %v, %v; want [%s]", swept, err, p)
	}
	if n, _ := Count(ctx, c, p); n != 0 {
		t.Errorf("%d keys left", n)
	}
}

func TestDeletePrefixRefusesAnythingButATestPrefix(t *testing.T) {
	c, _ := client(t)
	for _, p := range []string{"", "ads", Root + "1:x", Root + "*"} {
		if err := DeletePrefix(context.Background(), c, p); err == nil {
			t.Errorf("DeletePrefix(%q) ran", p)
		}
	}
}
