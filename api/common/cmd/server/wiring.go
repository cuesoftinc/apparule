package main

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"slices"
	"sync/atomic"
	"time"

	"golang.org/x/sync/errgroup"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/outbox"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/router"
	"github.com/cuesoftinc/apparule/api/common/internal/wake"
)

// publishInterval is how often a publisher that loops (CPU always allocated) flushes.
const publishInterval = time.Second

// lane is a Kafka consumer as the server runs it: kafka.Consumer.
type lane interface {
	Drain(ctx context.Context, budget time.Duration) (bool, error)
	Running() bool
	Run(ctx context.Context) error
	Topic() string
}

// publisher is the outbox publisher as the server runs it: outbox.Publisher.
type publisher interface {
	Flush(ctx context.Context) (int, error)
	Run(ctx context.Context)
}

// jobSource builds the scheduler's jobs: app.App.
type jobSource interface {
	Jobs(withMigrate bool, settle func(context.Context)) map[string]func(context.Context) error
}

// pinger answers whether the database is reachable: repository.DB.
type pinger interface {
	Ping(ctx context.Context) error
}

// settleWiring is what run builds around the settle: the publisher that wakes the consumers of what it
// publishes, the dispatcher behind it, the settle itself, the two HTTP entry points that run it, and the
// readiness, flush and loops that depend on where the server runs.
type settleWiring struct {
	// onRequest is true where CPU is allocated only while a request runs: nothing runs between requests, so
	// the publisher and the consumers work inside a request or a settle.
	onRequest  bool
	publisher  publisher
	lanes      []lane
	db         pinger
	dispatcher *wake.Dispatcher
	settle     settler
	jobs       *handler.Jobs
	settles    *handler.Settle
	// warming is non-nil while the server holds readiness back until its connections are open.
	warming *atomic.Bool
}

// settleParts are the things the settle is wired from; newSettleWiring fills them with the app's own.
type settleParts struct {
	cfg       *config.Config
	publisher publisher
	// setWake gives the publisher the hook that wakes the consumers of what it publishes.
	setWake  func(func(ctx context.Context, events []string))
	ledger   wake.Ledger
	verifier handler.Verifier
	lanes    []lane
	app      jobSource
	db       pinger
}

// newSettleWiring wires the settle from the config and the app's own parts.
func newSettleWiring(cfg *config.Config, db *repository.DB, producer outbox.Sender, lanes []lane, app jobSource) *settleWiring {
	p := &outbox.Publisher{DB: db, Producer: producer, Interval: publishInterval}
	return assembleSettle(settleParts{
		cfg: cfg, publisher: p, setWake: func(f func(context.Context, []string)) { p.Wake = f },
		ledger: outbox.Ledger{DB: db}, verifier: handler.NewGoogleVerifier(), lanes: lanes, app: app, db: db,
	})
}

func assembleSettle(in settleParts) *settleWiring {
	cfg := in.cfg
	wakeFor := func(event string) string {
		switch event {
		case kafka.EventCaptureReady, kafka.EventBodyMeshRequested:
			return cfg.Wake.Segmentation
		case kafka.EventTryOnRenderRequested, kafka.EventTryOnGarmentRequested:
			return cfg.Wake.TryOn
		case kafka.EventMediaTranscodeRequested:
			return cfg.Wake.Media
		case kafka.EventSocialPostTagRequested:
			return "" // common's own consumer drains it in the same settle
		}
		return cfg.Wake.Commerce // every other request goes to commerce
	}
	w := &settleWiring{onRequest: cfg.OnCloudRun, publisher: in.publisher, lanes: in.lanes, db: in.db}
	if cfg.BusDriver == config.DriverPubSub {
		// Pub/Sub pushes what is waiting: there are no consumers to drain and none to wake, so a settle only
		// publishes the outbox (a row is marked settled at publish, since no wake will confirm it).
		w.settle = flushOnlySettler(in.publisher.Flush)
	} else {
		w.dispatcher = &wake.Dispatcher{Waker: wake.New(), Ledger: in.ledger, BaseFor: wakeFor, SendOnly: sendOnlyEvent}
		w.settle = wireSettle(w.onRequest, in.setWake, w.dispatcher, drainAll(in.lanes), in.publisher.Flush)
	}
	w.jobs = &handler.Jobs{
		Run: in.app.Jobs(false, func(ctx context.Context) {
			if !w.settle.run(ctx) {
				slog.WarnContext(ctx, "settle did not catch up; the next pass continues", "step", "settle")
			}
		}),
		Verifier: in.verifier, Audience: cfg.SchedulerAudience, Invoker: cfg.SchedulerInvokerEmail,
		Deadline: jobDeadline,
		// live_sample waits for a window of frame checks (75 s, a margin and a start), so it has longer than the rest.
		Deadlines: map[string]time.Duration{"live_sample": 110 * time.Second},
	}
	w.settles = &handler.Settle{
		Run: w.settle.run, Verifier: in.verifier, Audience: cfg.SchedulerAudience,
		Invokers: append([]string{cfg.SchedulerInvokerEmail}, cfg.SettleInvokerEmails...),
	}
	return w
}

// sendOnlyEvent says the work of an event outlasts any answer a request could wait for: a body build, and a Try On
// picture (the worker cold-starts in about 30 s and the render takes minutes), whose request would otherwise hold the
// shopper's POST past the app's 20 s timeout.
func sendOnlyEvent(event string) bool {
	return event == kafka.EventBodyMeshRequested || event == kafka.EventTryOnRenderRequested
}

// drainAll drains every lane in parallel, each for the whole budget, and answers whether all caught up.
func drainAll(lanes []lane) func(context.Context, time.Duration) bool {
	return func(ctx context.Context, budget time.Duration) bool {
		caughtUp := make([]bool, len(lanes))
		var dg errgroup.Group
		for i, c := range lanes {
			dg.Go(func() error {
				ok, err := c.Drain(ctx, budget)
				if err != nil {
					slog.WarnContext(ctx, "consumer not caught up; the next pass continues", "step", "settle", "error", err)
				}
				caughtUp[i] = ok
				return nil
			})
		}
		_ = dg.Wait()
		return !slices.Contains(caughtUp, false)
	}
}

// ready is the readiness check: the connections are warm, the database answers and, where the consumers run between requests, they run.
func (w *settleWiring) ready(ctx context.Context) error {
	if w.warming != nil && w.warming.Load() {
		return errors.New("warming up")
	}
	if err := w.db.Ping(ctx); err != nil {
		return err
	}
	if w.onRequest {
		return nil // consumers run inside a settle, not between requests
	}
	for _, c := range w.lanes {
		if !c.Running() {
			return errors.New("consumer stopped")
		}
	}
	return nil
}

// flushOutbox publishes the outbox, for a request that is about to answer.
func (w *settleWiring) flushOutbox(ctx context.Context) {
	if _, err := w.publisher.Flush(ctx); err != nil {
		slog.WarnContext(ctx, "outbox flush failed; the next pass retries", "step", "outbox", "error", err)
	}
}

// handler is the HTTP API: the router with the jobs, the settle and the readiness behind it, and, where CPU
// is allocated only during a request, the outbox published before every response.
func (w *settleWiring) handler(h *handler.Handlers, sso *handler.AuthHandler, auth func(http.Handler) http.Handler, corsOrigins []string, internal ...router.Internal) http.Handler {
	api := router.New(h, sso, auth, corsOrigins, w.ready, w.jobs, w.settles, internal...)
	if w.onRequest {
		api = flushBeforeResponse(api, w.flushOutbox)
		api = flushTracesBeforeResponse(api, flushTracer)
	}
	return api
}

// start runs, where CPU is always allocated, the publisher loop and every consumer; elsewhere nothing runs
// between requests.
func (w *settleWiring) start(ctx context.Context, g *errgroup.Group) {
	if w.onRequest {
		return
	}
	g.Go(func() error { w.publisher.Run(ctx); return nil })
	for _, c := range w.lanes {
		g.Go(func() error { return c.Run(ctx) })
	}
}

// warmer is a part that can open its connections ahead of the first request: kafka.Consumer and kafka.Producer.
type warmer interface {
	Warm(ctx context.Context) error
}

const (
	warmAttemptTimeout = 20 * time.Second
	warmRetryEvery     = 2 * time.Second
	warmDBConns        = 4
)

// holdUntilWarm keeps /ready at 503 until every step has succeeded once, retrying a failed round: the startup probe
// then passes only when the database pool and the Kafka connections are open, so a new revision takes no traffic
// while they are still dialling. Call it before the server listens.
func (w *settleWiring) holdUntilWarm(ctx context.Context, steps map[string]func(context.Context) error) {
	w.warming = &atomic.Bool{}
	w.warming.Store(true)
	go func() {
		started := time.Now()
		for {
			actx, cancel := context.WithTimeout(ctx, warmAttemptTimeout)
			var g errgroup.Group
			for name, step := range steps {
				g.Go(func() error {
					if err := step(actx); err != nil {
						slog.Warn("warm step failed; retrying", "step", "warm", "part", name, "error", err)
						return err
					}
					return nil
				})
			}
			err := g.Wait()
			cancel()
			if err == nil {
				w.warming.Store(false)
				slog.Info("connections warm; ready", "step", "warm", "ms", time.Since(started).Milliseconds())
				return
			}
			select {
			case <-ctx.Done():
				return
			case <-time.After(warmRetryEvery):
			}
		}
	}()
}

// warmSteps names what to open: the pool, the producer where it has connections to open (Kafka; Pub/Sub dials on
// its first publish) and every consumer that can.
func warmSteps(db interface {
	Warm(context.Context, int) error
}, producer any, lanes []lane) map[string]func(context.Context) error {
	steps := map[string]func(context.Context) error{
		"database": func(ctx context.Context) error { return db.Warm(ctx, warmDBConns) },
	}
	if wp, ok := producer.(warmer); ok {
		steps["producer"] = wp.Warm
	}
	for _, l := range lanes {
		if wl, ok := l.(warmer); ok {
			steps["consumer "+l.Topic()] = wl.Warm
		}
	}
	return steps
}
