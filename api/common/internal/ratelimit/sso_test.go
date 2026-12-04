package ratelimit

import (
	"context"
	"errors"
	"fmt"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

func testLimits() SSOStartLimits {
	return SSOStartLimits{
		RateWindow:    time.Minute,
		StateTTL:      10 * time.Minute,
		SourceRate:    2,
		GlobalRate:    10,
		SourcePending: 3,
		GlobalPending: 3,
	}
}

func TestMemorySSOStartLimitsSourceAndGlobalCapacity(t *testing.T) {
	store := NewMemorySSOStore()
	ctx := context.Background()
	now := time.Unix(1_700_000_000, 0)
	limits := testLimits()

	for i, id := range []string{"a", "b"} {
		ok, err := store.AllowSSOStart(ctx, "source-a", id, now, limits)
		if err != nil || !ok {
			t.Fatalf("request %d allowed = %v, error = %v", i+1, ok, err)
		}
	}
	if ok, err := store.AllowSSOStart(ctx, "source-a", "over-rate", now, limits); err != nil || ok {
		t.Fatalf("per-source rate limit: allowed = %v, error = %v", ok, err)
	}
	if ok, err := store.AllowSSOStart(ctx, "source-b", "third", now, limits); err != nil || !ok {
		t.Fatalf("third global reservation allowed = %v, error = %v", ok, err)
	}
	if ok, err := store.AllowSSOStart(ctx, "source-c", "over-pending", now, limits); err != nil || ok {
		t.Fatalf("global pending limit: allowed = %v, error = %v", ok, err)
	}
	if err := store.ReleaseSSOStart(ctx, "source-a", "a"); err != nil {
		t.Fatal(err)
	}
	if ok, err := store.AllowSSOStart(ctx, "source-c", "after-release", now, limits); err != nil || !ok {
		t.Fatalf("reservation after release allowed = %v, error = %v", ok, err)
	}
	later := now.Add(limits.StateTTL + time.Nanosecond)
	if ok, err := store.AllowSSOStart(ctx, "source-c", "after-expiry", later, limits); err != nil || !ok {
		t.Fatalf("reservation after expiry allowed = %v, error = %v", ok, err)
	}
}

func TestMemorySSOStartUnattributedSourcesShareOneBucket(t *testing.T) {
	store := NewMemorySSOStore()
	ctx := context.Background()
	now := time.Unix(1_700_000_000, 0)
	limits := testLimits()

	for _, id := range []string{"a", "b"} {
		if ok, err := store.AllowSSOStart(ctx, "", id, now, limits); err != nil || !ok {
			t.Fatalf("allowed = %v, error = %v", ok, err)
		}
	}
	if ok, err := store.AllowSSOStart(ctx, UnattributedSource, "c", now, limits); err != nil || ok {
		t.Fatalf("unattributed bucket not shared: allowed = %v, error = %v", ok, err)
	}
}

func TestMemorySSOStartRejectsInvalidLimits(t *testing.T) {
	store := NewMemorySSOStore()
	if _, err := store.AllowSSOStart(context.Background(), "s", "id", time.Now(), SSOStartLimits{}); err == nil {
		t.Fatal("expected error for zero limits")
	}
}

func TestMemorySSOStoreTakeIsSingleUse(t *testing.T) {
	store := NewMemorySSOStore()
	ctx := context.Background()
	type rec struct{ V string }

	if err := store.Set(ctx, "k", rec{V: "x"}, time.Minute); err != nil {
		t.Fatal(err)
	}
	var got rec
	if err := store.Take(ctx, "k", &got); err != nil || got.V != "x" {
		t.Fatalf("take = %+v, error = %v", got, err)
	}
	if err := store.Take(ctx, "k", &got); !errors.Is(err, ErrStateMiss) {
		t.Fatalf("second take error = %v, want ErrStateMiss", err)
	}
}

func TestMemorySSOStoreTakeRejectsExpired(t *testing.T) {
	store := NewMemorySSOStore()
	clock := time.Unix(1_700_000_000, 0)
	store.now = func() time.Time { return clock }
	ctx := context.Background()

	if err := store.Set(ctx, "k", map[string]string{"a": "b"}, time.Minute); err != nil {
		t.Fatal(err)
	}
	clock = clock.Add(2 * time.Minute)
	var got map[string]string
	if err := store.Take(ctx, "k", &got); !errors.Is(err, ErrStateMiss) {
		t.Fatalf("expired take error = %v, want ErrStateMiss", err)
	}
}

func TestNewSSOStoreFallsBackToMemory(t *testing.T) {
	if _, ok := NewSSOStore(nil).(*MemorySSOStore); !ok {
		t.Fatal("expected in-memory store when no limiter is configured")
	}
}

func verifyLimits() VerifyLimits { return VerifyLimits{Window: time.Hour, SourceMax: 3, GlobalMax: 5} }

// A source is refused once it has SourceMax admitted calls that did not redeem
// a code: each call is counted when it is admitted, a right code gives its
// count back, and another source is never affected.
func TestMemoryAllowVerifySourceIsRefusedOnWrongCodesOnly(t *testing.T) {
	store := NewMemorySSOStore()
	ctx := context.Background()
	now := time.Unix(1_700_000_000, 0)
	l := verifyLimits()
	l.GlobalMax = 100
	for i := 0; i < 6; i++ { // right codes: admitted, then refunded, so they cost the source nothing
		if ok, err := store.AllowVerify(ctx, "a", now, l); err != nil || !ok {
			t.Fatalf("right call %d allowed = %v, error = %v", i, ok, err)
		}
		if err := store.RefundVerify(ctx, "a", now, l); err != nil {
			t.Fatal(err)
		}
	}
	for i := 0; i < 3; i++ { // wrong codes keep their count
		if ok, err := store.AllowVerify(ctx, "a", now, l); err != nil || !ok {
			t.Fatalf("wrong call %d allowed = %v, error = %v", i, ok, err)
		}
	}
	if ok, err := store.AllowVerify(ctx, "a", now, l); err != nil || ok {
		t.Fatalf("a source with %d unredeemed calls allowed = %v, error = %v", l.SourceMax, ok, err)
	}
	if ok, err := store.AllowVerify(ctx, "b", now, l); err != nil || !ok {
		t.Fatalf("another source allowed = %v, error = %v", ok, err)
	}
}

// Calls in flight together are counted when admitted, so a burst of parallel
// calls from one source gets through at most SourceMax times.
func TestMemoryAllowVerifyBindsAConcurrentBurst(t *testing.T) {
	store := NewMemorySSOStore()
	ctx := context.Background()
	now := time.Unix(1_700_000_000, 0)
	l := VerifyLimits{Window: time.Hour, SourceMax: 60, GlobalMax: 100_000}
	var admitted atomic.Int64
	var wg sync.WaitGroup
	start := make(chan struct{})
	for i := 0; i < 400; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			<-start
			if ok, err := store.AllowVerify(ctx, "one-source", now, l); err == nil && ok {
				admitted.Add(1)
			}
		}()
	}
	close(start)
	wg.Wait()
	if got := admitted.Load(); got != 60 {
		t.Fatalf("400 parallel calls from one source admitted %d, want 60", got)
	}
}

// A refund gives back one count, never below zero, and only in the window the
// call was admitted in.
func TestMemoryRefundVerifyOnlyReturnsAnAdmittedCallInItsWindow(t *testing.T) {
	store := NewMemorySSOStore()
	ctx := context.Background()
	now := time.Unix(1_700_000_000, 0)
	l := verifyLimits()
	if err := store.RefundVerify(ctx, "a", now, l); err != nil { // nothing to give back
		t.Fatal(err)
	}
	for i := 0; i < 3; i++ {
		if ok, _ := store.AllowVerify(ctx, "a", now, l); !ok {
			t.Fatalf("call %d refused", i)
		}
	}
	if err := store.RefundVerify(ctx, "a", now.Add(l.Window), l); err != nil { // another window's refund
		t.Fatal(err)
	}
	if ok, _ := store.AllowVerify(ctx, "a", now, l); ok {
		t.Fatal("a refund for another window gave a count back")
	}
	if err := store.RefundVerify(ctx, "a", now, l); err != nil {
		t.Fatal(err)
	}
	if ok, _ := store.AllowVerify(ctx, "a", now, l); !ok {
		t.Fatal("a refund in the call's window did not give its count back")
	}
	if ok, _ := store.AllowVerify(ctx, "a", now, l); ok {
		t.Fatal("one refund gave back more than one count")
	}
}

// Every admitted call counts toward the overall breaker, right or wrong.
func TestMemoryAllowVerifyOverallBreakerCountsEveryAdmittedCall(t *testing.T) {
	store := NewMemorySSOStore()
	ctx := context.Background()
	now := time.Unix(1_700_000_000, 0)
	l := verifyLimits()
	for i := 0; i < 5; i++ {
		if ok, err := store.AllowVerify(ctx, fmt.Sprint("s", i), now, l); err != nil || !ok {
			t.Fatalf("call %d allowed = %v, error = %v", i, ok, err)
		}
	}
	if ok, err := store.AllowVerify(ctx, "fresh", now, l); err != nil || ok {
		t.Fatalf("6th call overall allowed = %v, error = %v", ok, err)
	}
}

func TestMemoryAllowVerifyRefusedCallsCostNothingAndWindowsRoll(t *testing.T) {
	store := NewMemorySSOStore()
	ctx := context.Background()
	now := time.Unix(1_700_000_000, 0)
	l := verifyLimits()
	for i := 0; i < 3; i++ {
		_, _ = store.AllowVerify(ctx, "a", now, l)
	}
	for i := 0; i < 20; i++ { // a refused flood must not eat the others' overall share
		_, _ = store.AllowVerify(ctx, "a", now, l)
	}
	for _, s := range []string{"b", "c"} {
		if ok, err := store.AllowVerify(ctx, s, now, l); err != nil || !ok {
			t.Fatalf("source %s allowed = %v, error = %v after a refused flood", s, ok, err)
		}
	}
	later := now.Add(l.Window)
	if ok, err := store.AllowVerify(ctx, "a", later, l); err != nil || !ok {
		t.Fatalf("next window allowed = %v, error = %v", ok, err)
	}
}

func TestMemoryAllowVerifyUnattributedSourcesShareOneBucketAndBadLimitsFailClosed(t *testing.T) {
	store := NewMemorySSOStore()
	ctx := context.Background()
	now := time.Unix(1_700_000_000, 0)
	l := verifyLimits()
	for i := 0; i < 3; i++ {
		src := "" // an empty source is the unattributed one
		if i == 1 {
			src = UnattributedSource
		}
		if ok, err := store.AllowVerify(ctx, src, now, l); err != nil || !ok {
			t.Fatalf("call %d allowed = %v, error = %v", i, ok, err)
		}
	}
	if ok, _ := store.AllowVerify(ctx, UnattributedSource, now, l); ok {
		t.Fatal("unattributed callers did not share one bucket")
	}
	for _, bad := range []VerifyLimits{{}, {Window: time.Hour, SourceMax: 1}, {Window: time.Hour, GlobalMax: 1}, {SourceMax: 1, GlobalMax: 1}} {
		if ok, err := store.AllowVerify(ctx, "s", now, bad); err == nil || ok {
			t.Fatalf("limits %+v: allowed = %v, error = %v, want a refusal", bad, ok, err)
		}
		if err := store.RefundVerify(ctx, "s", now, bad); err == nil {
			t.Fatalf("limits %+v: a refund was made under invalid limits", bad)
		}
	}
}
