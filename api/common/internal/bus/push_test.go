package bus

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/contract"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
)

func example(t *testing.T, name string) []byte {
	t.Helper()
	raw, err := contract.Schemas.ReadFile("examples/" + name + ".json")
	if err != nil {
		t.Fatal(err)
	}
	return raw
}

// pushOf wraps envelope bytes in the Pub/Sub push body.
func pushOf(data []byte) string {
	return `{"message":{"data":"` + base64.StdEncoding.EncodeToString(data) +
		`","attributes":{"type":"apparule.capture.measured"},"messageId":"m1"},"subscription":"projects/p/subscriptions/s","deliveryAttempt":1}`
}

type pushRig struct {
	push    *Push
	handled int
	failed  int
	dead    int
	flushes int
	handle  func(context.Context, json.RawMessage) error
}

// newPushRig runs the real routine of the results lane behind the push handler.
func newPushRig(t *testing.T) *pushRig {
	t.Helper()
	c, err := kafka.LoadContract()
	if err != nil {
		t.Fatal(err)
	}
	rig := &pushRig{}
	handlers := map[string]kafka.Handler{kafka.EventCaptureMeasured: func(ctx context.Context, data json.RawMessage) error {
		rig.handled++
		if rig.handle != nil {
			return rig.handle(ctx, data)
		}
		return nil
	}}
	failures := map[string]kafka.Failure{kafka.EventCaptureMeasured: func(context.Context, json.RawMessage, error) error { rig.failed++; return nil }}
	router := kafka.NewRouter(kafka.TopicResults, handlers, failures, c, nil)
	router.SetBackoff(time.Millisecond)
	router.SetDeadLetter(func(context.Context, kafka.DeadMessage) error { rig.dead++; return nil })
	rig.push = &Push{Topic: kafka.TopicResults, Processor: router, Slots: NewSlots(2), Flush: func(context.Context) { rig.flushes++ }}
	return rig
}

func (rig *pushRig) serve(ctx context.Context, body string) int {
	req := httptest.NewRequest(http.MethodPost, "/internal/pubsub/results", strings.NewReader(body)).WithContext(ctx)
	rec := httptest.NewRecorder()
	rig.push.ServeHTTP(rec, req)
	return rec.Code
}

func TestPushAcksWhereKafkaWouldCommit(t *testing.T) {
	cases := []struct {
		name                                  string
		body                                  func(*testing.T) string
		handle                                func(context.Context, json.RawMessage) error
		handled, failed, dead, flushes, calls int
	}{
		{name: "handled", body: func(t *testing.T) string { return pushOf(example(t, "capture.measured")) }, handled: 1, flushes: 1},
		{name: "failed three times and recorded",
			body:    func(t *testing.T) string { return pushOf(example(t, "capture.measured")) },
			handle:  func(context.Context, json.RawMessage) error { return errors.New("database down") },
			handled: 3, failed: 1, dead: 1, flushes: 1},
		{name: "invalid envelope kept as a dead message",
			body: func(*testing.T) string {
				return pushOf([]byte(`{"type":"apparule.capture.measured","version":"1.0","id":"x","produced_at":"x"}`))
			}, dead: 1, flushes: 1},
		{name: "another product's event", body: func(*testing.T) string { return pushOf([]byte(`{"type":"expendit.import.ready"}`)) }, flushes: 1},
		{name: "an event this lane does not handle", body: func(*testing.T) string {
			return pushOf([]byte(`{"type":"apparule.capture.ready","version":"1.0","id":"x","produced_at":"x"}`))
		}, flushes: 1},
		{name: "not JSON", body: func(*testing.T) string { return `<html>` }},
		{name: "no message data", body: func(*testing.T) string { return `{"message":{"messageId":"m1"}}` }},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			rig := newPushRig(t)
			rig.handle = tc.handle
			if code := rig.serve(context.Background(), tc.body(t)); code != http.StatusNoContent {
				t.Fatalf("status %d, want 204 (Kafka would commit)", code)
			}
			if rig.handled != tc.handled || rig.failed != tc.failed || rig.dead != tc.dead || rig.flushes != tc.flushes {
				t.Fatalf("handled %d failed %d dead %d flushes %d; want %d %d %d %d",
					rig.handled, rig.failed, rig.dead, rig.flushes, tc.handled, tc.failed, tc.dead, tc.flushes)
			}
		})
	}
}

func TestPushAnswers5xxOnlyWhenKafkaWouldNotCommit(t *testing.T) {
	rig := newPushRig(t)
	ctx, cancel := context.WithCancel(context.Background())
	rig.handle = func(context.Context, json.RawMessage) error {
		cancel() // the instance is shutting down mid-work
		return errors.New("interrupted")
	}
	if code := rig.serve(ctx, pushOf(example(t, "capture.measured"))); code != http.StatusServiceUnavailable {
		t.Fatalf("status %d, want 503 so Pub/Sub redelivers", code)
	}
	if rig.failed != 0 || rig.dead != 0 || rig.flushes != 0 {
		t.Fatalf("an interrupted message is neither recorded (%d, %d) nor flushed (%d)", rig.failed, rig.dead, rig.flushes)
	}
}

func TestPushFlushesAfterTheHandlerAndBeforeItAnswers(t *testing.T) {
	rig := newPushRig(t)
	flushedAtHandle := -1
	rig.handle = func(context.Context, json.RawMessage) error { flushedAtHandle = rig.flushes; return nil }
	rig.serve(context.Background(), pushOf(example(t, "capture.measured")))
	if flushedAtHandle != 0 || rig.flushes != 1 {
		t.Fatalf("outbox rows the handler queued are published after it, once: at handle %d, after %d", flushedAtHandle, rig.flushes)
	}
}

func TestPushHandlersRunAtMostSlotsAtOnce(t *testing.T) {
	rig := newPushRig(t)
	rig.push.Slots = NewSlots(2)
	var running, peak atomic.Int32
	release := make(chan struct{})
	started := make(chan struct{}, 8)
	var handled atomic.Int32
	c, _ := kafka.LoadContract()
	router := kafka.NewRouter(kafka.TopicResults, map[string]kafka.Handler{kafka.EventCaptureMeasured: func(context.Context, json.RawMessage) error {
		n := running.Add(1)
		for {
			p := peak.Load()
			if n <= p || peak.CompareAndSwap(p, n) {
				break
			}
		}
		started <- struct{}{}
		<-release
		running.Add(-1)
		handled.Add(1)
		return nil
	}}, nil, c, nil)
	rig.push.Processor = router
	done := make(chan int, 4)
	for range 4 {
		go func() { done <- rig.serve(context.Background(), pushOf(example(t, "capture.measured"))) }()
	}
	<-started
	<-started
	select {
	case <-started:
		t.Fatal("a third handler started while two held the slots")
	case <-time.After(100 * time.Millisecond):
	}
	close(release)
	for range 4 {
		if code := <-done; code != http.StatusNoContent {
			t.Fatalf("status %d", code)
		}
	}
	if peak.Load() != 2 || handled.Load() != 4 {
		t.Fatalf("peak %d handled %d; want 2 at once and all 4 handled", peak.Load(), handled.Load())
	}
}

func TestPushWaitsForASlotNoLongerThanItsRequest(t *testing.T) {
	rig := newPushRig(t)
	rig.push.Slots = NewSlots(1)
	rig.push.Slots <- struct{}{} // taken
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Millisecond)
	defer cancel()
	if code := rig.serve(ctx, pushOf(example(t, "capture.measured"))); code != http.StatusServiceUnavailable || rig.handled != 0 {
		t.Fatalf("status %d handled %d; want 503 and nothing handled", code, rig.handled)
	}
}
