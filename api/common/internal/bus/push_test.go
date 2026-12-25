package bus

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"log/slog"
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

// typedRig counts handled messages per envelope type on a results lane that
// handles both capture.measured and payments.outcome.
func typedRig(t *testing.T) (*Push, map[string]int) {
	t.Helper()
	c, err := kafka.LoadContract()
	if err != nil {
		t.Fatal(err)
	}
	handled := map[string]int{}
	count := func(event string) kafka.Handler {
		return func(context.Context, json.RawMessage) error { handled[event]++; return nil }
	}
	router := kafka.NewRouter(kafka.TopicResults, map[string]kafka.Handler{
		kafka.EventCaptureMeasured: count(kafka.EventCaptureMeasured),
		kafka.EventPaymentsOutcome: count(kafka.EventPaymentsOutcome),
	}, nil, c, nil)
	router.SetBackoff(time.Millisecond)
	return &Push{Topic: kafka.TopicResults, Processor: router}, handled
}

// captureLogs sends slog's default logger to a buffer for the test.
func captureLogs(t *testing.T) *strings.Builder {
	t.Helper()
	var buf strings.Builder
	prev := slog.Default()
	slog.SetDefault(slog.New(slog.NewJSONHandler(&buf, nil)))
	t.Cleanup(func() { slog.SetDefault(prev) })
	return &buf
}

func servePush(p *Push, path, body string) int {
	req := httptest.NewRequest(http.MethodPost, path, strings.NewReader(body))
	rec := httptest.NewRecorder()
	p.ServeHTTP(rec, req)
	return rec.Code
}

func TestPushRefusesListedTypesAndStillHandlesTheRest(t *testing.T) {
	push, handled := typedRig(t)
	push.Refuse, push.Refusal = []string{kafka.EventPaymentsOutcome}, "commerce money event refused on a shared route"
	logs := captureLogs(t)
	if code := servePush(push, "/internal/pubsub/results", pushOf(example(t, "payments.outcome"))); code != http.StatusNoContent {
		t.Fatalf("refused message status %d; want 204 so it is not redelivered", code)
	}
	if handled[kafka.EventPaymentsOutcome] != 0 {
		t.Fatal("a refused payment outcome reached its handler")
	}
	lines := strings.Split(strings.TrimSpace(logs.String()), "\n")
	if len(lines) != 1 {
		t.Fatalf("want one log line, got %q", logs.String())
	}
	var line map[string]any
	if err := json.Unmarshal([]byte(lines[0]), &line); err != nil {
		t.Fatal(err)
	}
	if line["level"] != "ERROR" || line["msg"] != "commerce money event refused on a shared route" || line["message_id"] != "m1" ||
		line["type"] != kafka.EventPaymentsOutcome || line["route"] != "/internal/pubsub/results" {
		t.Fatalf("log line %v", line)
	}
	if strings.Contains(logs.String(), "apr_") || strings.Contains(logs.String(), "4500000") {
		t.Fatal("the refusal logged the payload")
	}
	if code := servePush(push, "/internal/pubsub/results", pushOf(example(t, "capture.measured"))); code != http.StatusNoContent || handled[kafka.EventCaptureMeasured] != 1 {
		t.Fatalf("another results event: status %d handled %d; want 204 and handled once", code, handled[kafka.EventCaptureMeasured])
	}
}

func TestPushWithOnlyHandsOnThatTypeAlone(t *testing.T) {
	push, handled := typedRig(t)
	push.Only, push.Refusal = []string{kafka.EventPaymentsOutcome}, "event refused on the commerce money route"
	logs := captureLogs(t)
	if code := servePush(push, "/internal/pubsub/payments", pushOf(example(t, "payments.outcome"))); code != http.StatusNoContent || handled[kafka.EventPaymentsOutcome] != 1 {
		t.Fatalf("payment outcome: status %d handled %d; want 204 and handled once", code, handled[kafka.EventPaymentsOutcome])
	}
	logs.Reset()
	for _, body := range []string{pushOf(example(t, "capture.measured")), pushOf([]byte(`not an envelope`))} {
		if code := servePush(push, "/internal/pubsub/payments", body); code != http.StatusNoContent {
			t.Fatalf("status %d; want 204", code)
		}
	}
	if handled[kafka.EventCaptureMeasured] != 0 {
		t.Fatal("the payments route handed on another type")
	}
	if n := strings.Count(logs.String(), `"msg":"event refused on the commerce money route"`); n != 2 {
		t.Fatalf("want two refusal lines, got %q", logs.String())
	}
}

func TestPushWatchHandsOnTheTypeAndWarnsOnce(t *testing.T) {
	push, handled := typedRig(t)
	push.Watch, push.Warning = []string{kafka.EventPaymentsOutcome}, "commerce money event on the shared results route"
	logs := captureLogs(t)
	if code := servePush(push, "/internal/pubsub/results", pushOf(example(t, "payments.outcome"))); code != http.StatusNoContent || handled[kafka.EventPaymentsOutcome] != 1 {
		t.Fatalf("watched payment outcome: status %d handled %d; want 204 and handled once", code, handled[kafka.EventPaymentsOutcome])
	}
	var warnings []map[string]any
	for _, l := range strings.Split(strings.TrimSpace(logs.String()), "\n") {
		var line map[string]any
		if json.Unmarshal([]byte(l), &line) == nil && line["msg"] == "commerce money event on the shared results route" {
			warnings = append(warnings, line)
		}
	}
	if len(warnings) != 1 {
		t.Fatalf("want one warning line, got %q", logs.String())
	}
	w := warnings[0]
	if w["level"] != "WARN" || w["message_id"] != "m1" || w["type"] != kafka.EventPaymentsOutcome ||
		w["route"] != "/internal/pubsub/results" || w["subscription"] != "projects/p/subscriptions/s" {
		t.Fatalf("warning line %v", w)
	}
	if strings.Contains(logs.String(), "apr_") || strings.Contains(logs.String(), "4500000") {
		t.Fatal("the warning logged the payload")
	}
	logs.Reset()
	if code := servePush(push, "/internal/pubsub/results", pushOf(example(t, "capture.measured"))); code != http.StatusNoContent ||
		handled[kafka.EventCaptureMeasured] != 1 || strings.Contains(logs.String(), "shared results route") {
		t.Fatalf("another results event: status %d handled %d logs %q; want handled with no warning", code, handled[kafka.EventCaptureMeasured], logs.String())
	}
}
