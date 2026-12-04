package service_test

import (
	"context"
	"errors"
	"sync"
	"sync/atomic"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/proof"
)

func TestAppAttestKeysAreStoredOnceAndTheirCounterOnlyRises(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	keys := proof.PostgresKeys{DB: e.db}

	if _, err := keys.Get(ctx, "nobody"); !errors.Is(err, proof.ErrKeyUnknown) {
		t.Fatalf("an unknown key: %v", err)
	}
	if ok, err := keys.AdvanceCounter(ctx, "nobody", 1); ok || err != nil {
		t.Fatalf("advancing an unknown key: %v %v", ok, err)
	}
	k := proof.Key{ID: "key-1", PublicKey: []byte{1, 2, 3}, Environment: "production"}
	if err := keys.Register(ctx, k); err != nil {
		t.Fatal(err)
	}
	if err := keys.Register(ctx, k); !errors.Is(err, proof.ErrKeyExists) {
		t.Fatalf("a key registered twice: %v", err)
	}
	got, err := keys.Get(ctx, "key-1")
	if err != nil || got.Counter != 0 || string(got.PublicKey) != "\x01\x02\x03" || got.Environment != "production" {
		t.Fatalf("%+v %v", got, err)
	}
	for _, tc := range []struct {
		counter uint32
		want    bool
	}{{3, true}, {3, false}, {2, false}, {4, true}, {0, false}, {4294967295, true}, {4294967295, false}} {
		if ok, err := keys.AdvanceCounter(ctx, "key-1", tc.counter); ok != tc.want || err != nil {
			t.Fatalf("counter %d: %v %v, want %v", tc.counter, ok, err, tc.want)
		}
	}
}

func TestOneCounterValueWinsOnceUnderParallelCalls(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	keys := proof.PostgresKeys{DB: e.db}
	if err := keys.Register(ctx, proof.Key{ID: "key-2", PublicKey: []byte{1}, Environment: "production"}); err != nil {
		t.Fatal(err)
	}
	var wins atomic.Int32
	var wg sync.WaitGroup
	for range 12 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			if ok, err := keys.AdvanceCounter(ctx, "key-2", 7); err == nil && ok {
				wins.Add(1)
			}
		}()
	}
	wg.Wait()
	if wins.Load() != 1 {
		t.Fatalf("%d parallel assertions with counter 7 passed, want exactly 1", wins.Load())
	}
}
