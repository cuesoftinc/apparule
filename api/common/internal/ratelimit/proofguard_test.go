package ratelimit

import (
	"context"
	"fmt"
	"testing"
	"time"
)

func TestMemoryProofGuardFloodOfOtherKeysKeepsTargetCount(t *testing.T) {
	g := NewMemoryProofGuard()
	g.max = 50
	now := time.Unix(1_700_000_000, 0)
	g.now = func() time.Time { return now }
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

func TestMemoryProofGuardRefusesNewKeyWhenFullOfLiveCounters(t *testing.T) {
	g := NewMemoryProofGuard()
	g.max = 5
	g.now = func() time.Time { return time.Unix(1_700_000_000, 0) }
	ctx := context.Background()
	for i := 0; i < 5; i++ {
		if ok, _ := g.Hit(ctx, fmt.Sprintf("k%d", i), 10, time.Hour); !ok {
			t.Fatalf("key %d refused before the guard was full", i)
		}
	}
	if ok, _ := g.Hit(ctx, "new", 10, time.Hour); ok {
		t.Fatal("a new key was admitted past the bound")
	}
	if ok, _ := g.Hit(ctx, "k0", 10, time.Hour); !ok {
		t.Fatal("a counted key was refused under the limit")
	}
}

func TestMemoryProofGuardEvictsExpiredSlotsWhenFull(t *testing.T) {
	g := NewMemoryProofGuard()
	g.max = 5
	now := time.Unix(1_700_000_000, 0)
	g.now = func() time.Time { return now }
	ctx := context.Background()
	for i := 0; i < 5; i++ {
		_, _ = g.Hit(ctx, fmt.Sprintf("k%d", i), 10, time.Hour)
	}
	now = now.Add(2 * time.Hour)
	if ok, _ := g.Hit(ctx, "new", 10, time.Hour); !ok {
		t.Fatal("expired counters were not evicted to make room")
	}
	if len(g.hits) != 1 {
		t.Fatalf("expected the expired slots gone, have %d counters", len(g.hits))
	}
}

func TestMemoryProofGuardCountsPerWindow(t *testing.T) {
	g := NewMemoryProofGuard()
	now := time.Unix(1_700_000_000, 0)
	g.now = func() time.Time { return now }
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
