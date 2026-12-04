package ratelimit

import (
	"bytes"
	"context"
	"fmt"
	"log/slog"
	"strings"
	"testing"
	"time"

	"github.com/alicebob/miniredis/v2"
	"github.com/redis/go-redis/v9"
)

func guardAt(now *time.Time, max int) (*MemoryProofGuard, *bytes.Buffer) {
	var logs bytes.Buffer
	g := NewMemoryProofGuard()
	g.max = max
	g.now = func() time.Time { return *now }
	g.log = slog.New(slog.NewTextHandler(&logs, nil))
	return g, &logs
}

func TestMemoryProofGuardFloodOfOtherKeysKeepsTargetCount(t *testing.T) {
	now := time.Unix(1_700_000_000, 0)
	g, _ := guardAt(&now, 50)
	ctx := context.Background()

	for i := 0; i < 3; i++ {
		if ok, err := g.Hit(ctx, "target", 3, time.Hour); err != nil || !ok {
			t.Fatalf("hit %d: ok=%v err=%v", i, ok, err)
		}
	}
	for i := 0; i < 500; i++ {
		_, _ = g.Hit(ctx, fmt.Sprintf("flood-%d", i), 3, time.Hour)
	}
	if ok, _ := g.Hit(ctx, "target", 3, time.Hour); ok {
		t.Fatal("a flood of other keys reset the target's count")
	}
}

func TestMemoryProofGuardAFullTableAdmitsANewKeyUncountedAndWarns(t *testing.T) {
	now := time.Unix(1_700_000_000, 0)
	g, logs := guardAt(&now, 5)
	ctx := context.Background()
	for i := 0; i < 5; i++ {
		if ok, _ := g.Hit(ctx, fmt.Sprintf("k%d", i), 10, time.Hour); !ok {
			t.Fatalf("key %d refused before the guard was full", i)
		}
	}
	for i := 0; i < 20; i++ {
		if ok, err := g.Hit(ctx, "new", 1, time.Hour); !ok || err != nil {
			t.Fatalf("call %d of a new caller was locked out by a full table: ok=%v err=%v", i, ok, err)
		}
	}
	if g.hits.len() != 5 {
		t.Fatalf("the table grew past its bound: %d", g.hits.len())
	}
	if !strings.Contains(logs.String(), "level=WARN") || !strings.Contains(logs.String(), "proof_guard.full") {
		t.Fatalf("no warning: %q", logs)
	}
	if n := strings.Count(logs.String(), "proof_guard.full"); n != 1 {
		t.Fatalf("the warning was logged %d times in one minute, want 1: %s", n, logs)
	}
	if ok, _ := g.Hit(ctx, "k0", 1, time.Hour); ok {
		t.Fatal("a counted key was not counted")
	}
}

func TestMemoryProofGuardWarnsAgainAfterTheMinute(t *testing.T) {
	now := time.Unix(1_700_000_000, 0)
	g, logs := guardAt(&now, 1)
	ctx := context.Background()
	_, _ = g.Hit(ctx, "held", 10, 24*time.Hour)
	_, _ = g.Hit(ctx, "a", 10, 24*time.Hour)
	_, _ = g.Hit(ctx, "b", 10, 24*time.Hour)
	now = now.Add(fullWarnEvery - time.Second)
	_, _ = g.Hit(ctx, "c", 10, 24*time.Hour)
	if n := strings.Count(logs.String(), "proof_guard.full"); n != 1 {
		t.Fatalf("%d warnings before the minute is up", n)
	}
	now = now.Add(2 * time.Second)
	_, _ = g.Hit(ctx, "d", 10, 24*time.Hour)
	if n := strings.Count(logs.String(), "proof_guard.full"); n != 2 {
		t.Fatalf("%d warnings after the minute, want 2: %s", n, logs)
	}
	if !strings.Contains(logs.String(), "uncounted=3") {
		t.Fatalf("the second warning does not count the keys let through since the first: %s", logs)
	}
}

func TestMemoryProofGuardEvictsExpiredEntriesEarliestFirstAndOnlyThose(t *testing.T) {
	now := time.Unix(1_700_000_000, 0)
	g, _ := guardAt(&now, 100)
	ctx := context.Background()
	// slots of 10 minutes, one key per slot, in reverse order of expiry
	for i := 5; i >= 1; i-- {
		now = time.Unix(1_700_000_000, 0).Add(time.Duration(i) * 10 * time.Minute)
		_, _ = g.Hit(ctx, fmt.Sprintf("k%d", i), 10, 10*time.Minute)
	}
	if g.hits.len() != 5 {
		t.Fatalf("%d entries", g.hits.len())
	}
	now = time.Unix(1_700_000_000, 0).Add(5*10*time.Minute + time.Second)
	_, _ = g.Hit(ctx, "probe", 10, 10*time.Minute)
	// the slots that began at 10..40 minutes have ended; 50 minutes began the last one live now
	left := map[string]bool{}
	for _, e := range g.hits.byKey {
		left[strings.SplitN(e.key, ":", 2)[0]] = true
	}
	if len(left) != 2 || !left["k5"] || !left["probe"] {
		t.Fatalf("expected k5 and probe to remain, have %v", left)
	}
}

func TestMemoryProofGuardRoomMadeByExpiryIsUsedAndCounted(t *testing.T) {
	now := time.Unix(1_700_000_000, 0)
	g, logs := guardAt(&now, 5)
	ctx := context.Background()
	for i := 0; i < 5; i++ {
		_, _ = g.Hit(ctx, fmt.Sprintf("k%d", i), 10, time.Hour)
	}
	now = now.Add(2 * time.Hour)
	for i := 0; i < 2; i++ {
		if ok, _ := g.Hit(ctx, "new", 1, time.Hour); (i == 0) != ok {
			t.Fatalf("call %d: ok=%v; an entry made room and must be counted", i, ok)
		}
	}
	if g.hits.len() != 1 || strings.Contains(logs.String(), "proof_guard.full") {
		t.Fatalf("%d entries; log %q", g.hits.len(), logs)
	}
}

func TestMemoryProofGuardNeverScansTheTableOnARequestWithNothingExpired(t *testing.T) {
	now := time.Unix(1_700_000_000, 0)
	g, _ := guardAt(&now, 100000)
	ctx := context.Background()
	for i := 0; i < 5000; i++ {
		_, _ = g.Hit(ctx, fmt.Sprintf("k%d", i), 10, time.Hour)
	}
	// every entry shares one expiry: nothing is expired, so a call touches no entry but its own
	before := len(g.hits.order)
	_, _ = g.Hit(ctx, "k1", 10, time.Hour)
	if len(g.hits.order) != before {
		t.Fatalf("heap changed from %d to %d", before, len(g.hits.order))
	}
}

func TestMemoryProofGuardCountsPerWindow(t *testing.T) {
	now := time.Unix(1_700_000_000, 0)
	g, _ := guardAt(&now, maxMemoryHits)
	ctx := context.Background()
	for i := 0; i < 2; i++ {
		if ok, _ := g.Hit(ctx, "s", 2, time.Hour); !ok {
			t.Fatal("refused under the limit")
		}
	}
	if ok, _ := g.Hit(ctx, "s", 2, time.Hour); ok {
		t.Fatal("admitted over the limit")
	}
	now = now.Add(time.Hour)
	if ok, _ := g.Hit(ctx, "s", 2, time.Hour); !ok {
		t.Fatal("a new window did not reset the count")
	}
}

func TestMemoryProofGuardClaimOnceExpires(t *testing.T) {
	now := time.Unix(1_700_000_000, 0)
	g, _ := guardAt(&now, 10)
	ctx := context.Background()
	if ok, _ := g.ClaimOnce(ctx, "t", 10*time.Minute); !ok {
		t.Fatal("a first claim was refused")
	}
	now = now.Add(9 * time.Minute)
	if ok, _ := g.ClaimOnce(ctx, "t", 10*time.Minute); ok {
		t.Fatal("a claim inside its life was granted twice")
	}
	now = now.Add(2 * time.Minute)
	if ok, _ := g.ClaimOnce(ctx, "t", 10*time.Minute); !ok {
		t.Fatal("an expired claim was not forgotten")
	}
	if g.once.len() != 1 {
		t.Fatalf("%d claims held", g.once.len())
	}
}

func TestMemoryProofGuardClaimOnceFloodKeepsHeldClaimsAndAdmitsNewOnes(t *testing.T) {
	now := time.Unix(1_700_000_000, 0)
	g, logs := guardAt(&now, 5)
	ctx := context.Background()
	for i := 0; i < 5; i++ {
		if ok, _ := g.ClaimOnce(ctx, fmt.Sprintf("k%d", i), time.Hour); !ok {
			t.Fatalf("claim %d refused", i)
		}
	}
	if ok, _ := g.ClaimOnce(ctx, "new", time.Hour); !ok {
		t.Fatal("a new claim was locked out by a full table")
	}
	if ok, _ := g.ClaimOnce(ctx, "k0", time.Hour); ok {
		t.Fatal("a held claim was forgotten by the flood")
	}
	if g.once.len() != 5 || !strings.Contains(logs.String(), "table=once") {
		t.Fatalf("%d claims; log %q", g.once.len(), logs)
	}
}

func TestMemoryProofGuardRefusesACancelledCall(t *testing.T) {
	g := NewMemoryProofGuard()
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	if _, err := g.Hit(ctx, "k", 1, time.Hour); err == nil {
		t.Fatal("Hit ignored a cancelled context")
	}
	if _, err := g.ClaimOnce(ctx, "k", time.Hour); err == nil {
		t.Fatal("ClaimOnce ignored a cancelled context")
	}
}

func redisGuard(t *testing.T) (*redisProofGuard, *miniredis.Miniredis) {
	t.Helper()
	mr := miniredis.RunT(t)
	l := &Limiter{client: redis.NewClient(&redis.Options{Addr: mr.Addr()}), prefix: "apparule"}
	t.Cleanup(func() { _ = l.Close() })
	return NewProofGuard(l).(*redisProofGuard), mr
}

func TestNewProofGuardIsRedisBackedWhenALimiterExists(t *testing.T) {
	if _, ok := NewProofGuard(nil).(*MemoryProofGuard); !ok {
		t.Fatal("no limiter must give the in-process guard")
	}
	g, _ := redisGuard(t)
	if g.l == nil {
		t.Fatal("a limiter must give the Redis guard")
	}
}

func TestRedisProofGuardHitCountsAFixedWindowAndExpiresIt(t *testing.T) {
	g, mr := redisGuard(t)
	ctx := context.Background()
	for i := 1; i <= 3; i++ {
		if ok, err := g.Hit(ctx, "check:s", 3, time.Hour); err != nil || !ok {
			t.Fatalf("hit %d: ok=%v err=%v", i, ok, err)
		}
	}
	if ok, err := g.Hit(ctx, "check:s", 3, time.Hour); err != nil || ok {
		t.Fatalf("the fourth hit passed: ok=%v err=%v", ok, err)
	}
	if ok, _ := g.Hit(ctx, "check:other", 3, time.Hour); !ok {
		t.Fatal("another key shares the count")
	}
	keys := mr.Keys()
	if len(keys) != 2 || !strings.HasPrefix(keys[0], "apparule:auth:proof:hit:") {
		t.Fatalf("keys %v", keys)
	}
	if ttl := mr.TTL(keys[0]); ttl <= 0 || ttl > time.Hour {
		t.Fatalf("the window key has ttl %v", ttl)
	}
	mr.FastForward(time.Hour + time.Second)
	if len(mr.Keys()) != 0 {
		t.Fatalf("the window outlived its ttl: %v", mr.Keys())
	}
}

func TestRedisProofGuardHitDoesNotRestartTheWindowOnLaterHits(t *testing.T) {
	g, mr := redisGuard(t)
	ctx := context.Background()
	_, _ = g.Hit(ctx, "k", 10, time.Hour)
	key := mr.Keys()[0]
	mr.FastForward(30 * time.Minute)
	_, _ = g.Hit(ctx, "k", 10, time.Hour)
	if ttl := mr.TTL(key); ttl > 31*time.Minute {
		t.Fatalf("a later hit restarted the window: ttl %v", ttl)
	}
}

func TestRedisProofGuardClaimOnceIsOnceUntilItsTTL(t *testing.T) {
	g, mr := redisGuard(t)
	ctx := context.Background()
	if ok, err := g.ClaimOnce(ctx, "turnstile:abc", 15*time.Minute); err != nil || !ok {
		t.Fatalf("first claim: ok=%v err=%v", ok, err)
	}
	if ok, _ := g.ClaimOnce(ctx, "turnstile:abc", 15*time.Minute); ok {
		t.Fatal("a second claim was granted")
	}
	if ok, _ := g.ClaimOnce(ctx, "turnstile:other", 15*time.Minute); !ok {
		t.Fatal("another key shares the claim")
	}
	mr.FastForward(16 * time.Minute)
	if ok, _ := g.ClaimOnce(ctx, "turnstile:abc", 15*time.Minute); !ok {
		t.Fatal("a claim outlived its ttl")
	}
}

func TestRedisProofGuardFailsClosedWhenRedisIsDown(t *testing.T) {
	g, mr := redisGuard(t)
	mr.Close()
	ctx := context.Background()
	if ok, err := g.Hit(ctx, "k", 10, time.Hour); err == nil || ok {
		t.Fatalf("Hit: ok=%v err=%v", ok, err)
	}
	if ok, err := g.ClaimOnce(ctx, "k", time.Hour); err == nil || ok {
		t.Fatalf("ClaimOnce: ok=%v err=%v", ok, err)
	}
}

func TestRedisProofGuardKeysCarryTheLimitersPrefix(t *testing.T) {
	g, _ := redisGuard(t)
	if got := g.key("hit", "k"); got != "apparule:auth:proof:hit:k" {
		t.Fatal(got)
	}
	g.l.prefix = ""
	if got := g.key("once", "k"); got != "auth:proof:once:k" {
		t.Fatal(got)
	}
}
