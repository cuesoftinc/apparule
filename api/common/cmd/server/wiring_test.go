package main

import (
	"context"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/outbox"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

type noVerify struct{}

func (noVerify) Verify(context.Context, string, string) (handler.Claims, error) {
	return handler.Claims{}, nil
}

type noSender struct{ outbox.Sender }

// logBuffer is slog output, safe for the settle's parallel calls.
type logBuffer struct {
	mu sync.Mutex
	sb strings.Builder
}

func (l *logBuffer) Write(p []byte) (int, error) {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.sb.Write(p)
}

func (l *logBuffer) String() string {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.sb.String()
}

func logs(t *testing.T) *logBuffer {
	t.Helper()
	l := &logBuffer{}
	previous := slog.Default()
	slog.SetDefault(slog.New(slog.NewTextHandler(l, nil)))
	t.Cleanup(func() { slog.SetDefault(previous) })
	return l
}

// built is newSettleWiring with its inputs recorded.
type built struct {
	*settleWiring
	db      *repository.DB
	sender  outbox.Sender
	order   []string
	caught  bool
	hook    func(context.Context)
	ledger  *countingLedger
	segment *httptest.Server
	hits    atomic.Int32
}

func build(t *testing.T, onCloudRun bool) *built {
	t.Helper()
	t.Setenv("K_SERVICE", "")
	t.Setenv("CLOUD_RUN_JOB", "")
	b := &built{db: &repository.DB{}, sender: &noSender{}, caught: true, ledger: &countingLedger{}}
	b.segment = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		b.hits.Add(1)
		_, _ = w.Write([]byte(`{"caught_up":true}`))
	}))
	t.Cleanup(b.segment.Close)
	cfg := &config.Config{
		OnCloudRun:            onCloudRun,
		Wake:                  config.Wake{Segmentation: b.segment.URL, Commerce: "http://commerce.invalid"},
		SchedulerAudience:     "https://common.example",
		SchedulerInvokerEmail: "scheduler@example",
		SettleInvokerEmails:   []string{"uploads@example"},
	}
	b.settleWiring = newSettleWiring(cfg, b.db, b.sender, noVerify{},
		func(context.Context, time.Duration) bool { b.order = append(b.order, "drain"); return b.caught },
		func(hook func(context.Context)) map[string]func(context.Context) error {
			b.hook = hook
			return map[string]func(context.Context) error{}
		})
	b.flush = func(context.Context) (int, error) { b.order = append(b.order, "flush"); return 0, nil }
	return b
}

func TestTheSettleIsWiredFromTheConfig(t *testing.T) {
	for _, onCloudRun := range []bool{true, false} {
		b := build(t, onCloudRun)
		if b.onRequest != onCloudRun {
			t.Fatalf("OnCloudRun=%v: onRequest = %v", onCloudRun, b.onRequest)
		}
		if woken := b.publisher.Wake != nil; woken != onCloudRun {
			t.Fatalf("OnCloudRun=%v: the publisher wakes consumers = %v", onCloudRun, woken)
		}
		if b.publisher.Producer != b.sender {
			t.Fatalf("publisher producer = %v; want the app's producer", b.publisher.Producer)
		}
		if b.publisher.DB != b.db || b.publisher.Interval != time.Second {
			t.Fatalf("publisher = DB %p interval %s; want the app's DB and 1 s", b.publisher.DB, b.publisher.Interval)
		}
		if b.settle.budget != settleBudget {
			t.Fatalf("settle budget = %s; want %s", b.settle.budget, settleBudget)
		}
	}
}

func TestTheDispatcherReadsTheAppsOutboxAndRoutesEventsToTheirConsumers(t *testing.T) {
	b := build(t, true)
	ledger, ok := b.dispatcher.Ledger.(outbox.Ledger)
	if !ok || ledger.DB != b.db {
		t.Fatalf("dispatcher ledger = %#v; want the outbox ledger of the app's DB", b.dispatcher.Ledger)
	}
	for event, want := range map[string]string{
		kafka.EventCaptureReady:      b.segment.URL,
		kafka.EventCaptureMeasured:   "http://commerce.invalid",
		kafka.EventPaymentsOutcome:   "http://commerce.invalid",
		"apparule.notification.test": "http://commerce.invalid",
	} {
		if got := b.dispatcher.BaseFor(event); got != want {
			t.Errorf("BaseFor(%q) = %q; want %q", event, got, want)
		}
	}
}

func TestTheDispatcherWakesThroughAWorkingWaker(t *testing.T) {
	b := build(t, true)
	b.dispatcher.Ledger = b.ledger
	b.dispatcher.Wake(context.Background(), []string{kafka.EventCaptureReady})
	if b.hits.Load() != 1 || b.ledger.records != 1 {
		t.Fatalf("segmentation hit %d times, %d settles recorded; want one call and one record", b.hits.Load(), b.ledger.records)
	}
}

func TestTheSettleEndpointRunsTheSettle(t *testing.T) {
	for _, caught := range []bool{true, false} {
		b := build(t, true)
		b.dispatcher.Ledger = b.ledger
		b.caught = caught
		if got := b.settles.Run(context.Background()); got != caught {
			t.Fatalf("caught up = %v; want the drain's answer %v", got, caught)
		}
		want := []string{"drain", "flush"} // one round when caught up, settleRounds when not
		if !caught {
			want = slices.Repeat(want, settleRounds)
		}
		if !slices.Equal(b.order, want) || b.ledger.reads == 0 {
			t.Fatalf("ran %v, recheck read the ledger %d times; want %v, then the recheck", b.order, b.ledger.reads, want)
		}
	}
}

func TestTheSettleEndpointAndTheJobsAcceptTheirInvokersOnly(t *testing.T) {
	b := build(t, true)
	if b.settles.Audience != "https://common.example" || b.jobs.Audience != "https://common.example" {
		t.Fatalf("audiences = %q, %q", b.settles.Audience, b.jobs.Audience)
	}
	if !slices.Equal(b.settles.Invokers, []string{"scheduler@example", "uploads@example"}) || b.jobs.Invoker != "scheduler@example" {
		t.Fatalf("settle invokers = %v, jobs invoker = %q; want the scheduler and uploads, and the scheduler", b.settles.Invokers, b.jobs.Invoker)
	}
	if b.settles.Verifier == nil || b.jobs.Verifier == nil {
		t.Fatal("an endpoint without a verifier")
	}
}

func TestTheCapturesSweepEndsWithTheSettle(t *testing.T) {
	out := logs(t)
	b := build(t, true)
	b.dispatcher.Ledger = b.ledger
	if b.hook == nil {
		t.Fatal("the jobs were built without the sweep's settle hook")
	}
	b.hook(context.Background())
	if !slices.Equal(b.order, []string{"drain", "flush"}) || strings.Contains(out.String(), "settle did not catch up") {
		t.Fatalf("ran %v, log %q; want the drain and no warning", b.order, out.String())
	}
	b.caught = false
	b.hook(context.Background())
	if len(b.order) != 2+2*settleRounds || !strings.Contains(out.String(), "settle did not catch up") {
		t.Fatalf("ran %v, log %q; want the drain again and a warning", b.order, out.String())
	}
}
