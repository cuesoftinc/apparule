package main

import (
	"context"
	"log/slog"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/outbox"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/wake"
)

// publishInterval is how often a publisher that loops (CPU always allocated) flushes.
const publishInterval = time.Second

// settleWiring is what run builds around the settle: the publisher that wakes the consumers of what it
// publishes, the dispatcher behind it, the settle itself and the two HTTP entry points that run it.
type settleWiring struct {
	// onRequest is true where CPU is allocated only while a request runs: nothing runs between requests, so
	// the publisher and the consumers work inside a request or a settle.
	onRequest  bool
	publisher  *outbox.Publisher
	dispatcher *wake.Dispatcher
	settle     settler
	// flush publishes the outbox: the publisher's, which the settle calls through this field.
	flush   func(context.Context) (int, error)
	jobs    *handler.Jobs
	settles *handler.Settle
}

// newSettleWiring builds the settle from the config. drain handles what is waiting in common's consumers and
// jobsFor builds the scheduler's jobs around the hook their captures sweep ends with.
func newSettleWiring(
	cfg *config.Config,
	db *repository.DB,
	producer outbox.Sender,
	verifier handler.Verifier,
	drain func(context.Context, time.Duration) bool,
	jobsFor func(settle func(context.Context)) map[string]func(context.Context) error,
) *settleWiring {
	wakeFor := func(event string) string {
		if event == kafka.EventCaptureReady {
			return cfg.Wake.Segmentation
		}
		return cfg.Wake.Commerce // every other request goes to commerce
	}
	w := &settleWiring{onRequest: cfg.OnCloudRun}
	w.publisher = &outbox.Publisher{DB: db, Producer: producer, Interval: publishInterval}
	w.dispatcher = &wake.Dispatcher{Waker: wake.New(), Ledger: outbox.Ledger{DB: db}, BaseFor: wakeFor}
	w.flush = w.publisher.Flush
	w.settle = wireSettle(w.onRequest, w.publisher, w.dispatcher, drain,
		func(ctx context.Context) (int, error) { return w.flush(ctx) })
	w.jobs = &handler.Jobs{
		Run: jobsFor(func(ctx context.Context) {
			if !w.settle.run(ctx) {
				slog.WarnContext(ctx, "settle did not catch up; the next pass continues", "step", "settle")
			}
		}),
		Verifier: verifier, Audience: cfg.SchedulerAudience, Invoker: cfg.SchedulerInvokerEmail,
	}
	w.settles = &handler.Settle{
		Run: w.settle.run, Verifier: verifier, Audience: cfg.SchedulerAudience,
		Invokers: append([]string{cfg.SchedulerInvokerEmail}, cfg.SettleInvokerEmails...),
	}
	return w
}
