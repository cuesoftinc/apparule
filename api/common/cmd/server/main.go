// Command server is api/common: the HTTP API, the message consumers and the
// outbox publisher in one process (system-design.md §4). BUS_DRIVER picks the
// bus. On kafka (default) it scales to zero on request-based CPU (S-14): it
// publishes the outbox before a response, settles segmentation and commerce
// in turn (shared-messaging.md), and drains its own consumers inside
// POST /internal/settle, which Cloud Scheduler's captures job and uploads
// call. On pubsub there are no consumer loops, drains or wakes: Pub/Sub pushes
// each message to POST /internal/pubsub/{uploads|results|requests}, the
// handler publishes the outbox rows it queued before it answers, and
// /internal/settle only publishes the outbox. Cloud Scheduler calls
// POST /internal/jobs/{name} on it.
package main

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"strings"
	"syscall"
	"time"

	"github.com/DataDog/dd-trace-go/v2/ddtrace/tracer"
	"github.com/cuesoftinc/observability/go/ddlog"
	"github.com/cuesoftinc/observability/go/obs"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"golang.org/x/sync/errgroup"

	"github.com/cuesoftinc/apparule/api/common/internal/app"
	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/bus"
	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/logging"
	"github.com/cuesoftinc/apparule/api/common/internal/metrics"
	"github.com/cuesoftinc/apparule/api/common/internal/middleware"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/router"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	_ "github.com/cuesoftinc/apparule/api/common/internal/tracerlog"
	"github.com/cuesoftinc/apparule/api/common/migrations"
)

func main() {
	// Contract records on stdout, tracer messages included, or Datadog files them as debug.
	log := logging.New(os.Stdout, os.Getenv("LOG_LEVEL"), logging.ServiceCommon)
	slog.SetDefault(log)
	tracer.UseLogger(ddlog.New(log))
	if err := obs.Init(obs.Options{Service: logging.ServiceCommon, Env: logging.Env(), Version: logging.Version()}); err != nil {
		log.Warn("datadog tracer init failed", "event", "dd.tracer_init_failed", "error", err)
	}
	defer obs.Stop()
	stopMetrics, err := metrics.Setup(logging.ServiceCommon, logging.Env(), logging.Version())
	if err != nil {
		log.Warn("dogstatsd client init failed; no metrics are sent", "event", "dd.metrics_init_failed", "error", err)
	}
	defer stopMetrics()
	if err := run(); err != nil {
		slog.Error("exiting", "error", err)
		stopMetrics()
		obs.Stop()
		os.Exit(1)
	}
}

// prepareStore readies the database before the server takes traffic: it waits
// for the database to answer (a full or slow shared database is retried inside
// the startup window), applies the migrations, then refuses a review address another account holds.
func prepareStore(ctx context.Context, db *repository.DB, a config.Auth) error {
	if err := db.WaitReachable(ctx, repository.StartupConnect); err != nil {
		return err
	}
	if err := migrations.Apply(ctx, db.Pool); err != nil {
		return err
	}
	return service.CheckReviewAddress(ctx, db, a)
}

func run() error {
	cfg, err := config.Load()
	if err != nil {
		return err
	}
	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()

	if err := cfg.RequireAuth(); err != nil {
		return err
	}
	for _, w := range cfg.AuthWarnings() {
		slog.Warn(w)
	}
	if cfg.Auth.ReviewSignInEnabled() {
		slog.Info("review sign-in enabled: one address signs in with a fixed code", "event", "auth.review_signin.enabled")
	}
	slog.Info("capabilities", "report", cfg.CapabilityReport())
	a, err := app.New(ctx, cfg)
	if err != nil {
		return err
	}
	defer a.Close()

	if err := prepareStore(ctx, a.DB, cfg.Auth); err != nil {
		return err
	}

	producer, err := bus.NewProducer(ctx, cfg, a.Contract, a.Store)
	if err != nil {
		return err
	}
	defer producer.Close()
	s := a.Services
	consumers, failures := a.Consumers()
	var running []lane
	routers := map[string]*kafka.Consumer{} // pubsub: the same routine without a broker client
	for topic, handlers := range consumers {
		switch cfg.BusDriver {
		case config.DriverKafka:
			c, err := kafka.NewConsumer(cfg.Kafka, "apparule-common", topic, handlers, failures, a.Contract, a.Store)
			if err != nil {
				return err
			}
			c.SetDeadLetter(keepDeadMessage(a.DB))
			running = append(running, c)
		case config.DriverPubSub:
			r := kafka.NewRouter(topic, handlers, failures, a.Contract, a.Store)
			r.SetDeadLetter(keepDeadMessage(a.DB))
			routers[topic] = r
		}
	}

	ssoStore := ratelimit.NewSSOStore(a.Limiter)
	sso, err := newAuthHandler(cfg, s, ssoStore, auth.NewGoogleSSO(cfg.Auth.GoogleClientID, cfg.Auth.GoogleClientSecret), a.DB, a.Limiter)
	if err != nil {
		return err
	}
	if a.Apple != nil {
		sso.WithApple(a.Apple)
	}
	parts := newSettleWiring(cfg, a.DB, producer, running, a)
	if cfg.OnCloudRun && cfg.BusDriver == config.DriverKafka {
		s.SettleLive = liveSettle(running) // on pubsub the live provider's answers are pushed
	}
	if cfg.OnCloudRun {
		steps := warmSteps(a.DB, producer, running)
		steps["cache"] = a.Limiter.Warm
		parts.holdUntilWarm(ctx, steps)
	}
	var internal []router.Internal
	if cfg.BusDriver == config.DriverPubSub {
		internal = pushRoutes(handler.NewGoogleVerifier(), cfg.SchedulerAudience, cfg.PushInvokers, routers, bus.NewSlots(cfg.PushConcurrency), parts.flushOutbox, holdOf(producer),
			func(ctx context.Context, raw []byte) ([]byte, string, error) {
				return bus.KeepData(ctx, a.Store, a.Contract.Validate, raw)
			})
	}
	srv := &http.Server{Addr: ":" + cfg.Port, Handler: parts.handler(&handler.Handlers{S: s, RealtimeGuard: handler.InternalGuard(handler.NewGoogleVerifier(), cfg.SchedulerAudience, []string{cfg.RealtimeInvokerEmail})}, sso, middleware.Authenticate(cfg, s), cfg.CORSOrigins, internal...), ReadHeaderTimeout: 10 * time.Second}

	g, gctx := errgroup.WithContext(ctx)
	parts.start(gctx, g)
	g.Go(func() error {
		slog.Info("listening", "addr", srv.Addr)
		if err := srv.ListenAndServe(); !errors.Is(err, http.ErrServerClosed) {
			return err
		}
		return nil
	})
	g.Go(func() error {
		<-gctx.Done()
		shutdown, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		return srv.Shutdown(shutdown)
	})
	// Consumers (kafka) return only when gctx ends: a failing message is retried,
	// recorded and committed, never a reason to take the HTTP API down.
	return g.Wait()
}

// keepDeadMessage stores what identifies a message a consumer gave up on, so
// it can be found and replayed from its source instead of lost. A value the
// database refuses (invalid input or a constraint, SQLSTATE class 22 or 23)
// is reported as kafka.ErrUnstorable so the consumer stops retrying it.
func keepDeadMessage(db *repository.DB) kafka.DeadLetter {
	return func(ctx context.Context, m kafka.DeadMessage) error {
		cause := ""
		if m.Cause != nil {
			cause = m.Cause.Error()
		}
		err := db.AsSystem(ctx, func(tx pgx.Tx) error {
			return repository.SaveDeadMessage(ctx, tx, repository.DeadMessage{
				Topic: m.Topic, Event: m.Event, RequestID: m.RequestID, Envelope: m.Envelope, Cause: cause, Attempts: m.Attempts,
			})
		})
		var pg *pgconn.PgError
		if errors.As(err, &pg) && (strings.HasPrefix(pg.Code, "22") || strings.HasPrefix(pg.Code, "23")) {
			return fmt.Errorf("%w: %v", kafka.ErrUnstorable, err)
		}
		return err
	}
}

// holdOf is the producer's dead-letter hold on Pub/Sub; nil on Kafka, whose
// consumers take no pushes.
func holdOf(p bus.Producer) bus.Hold {
	if ps, ok := p.(*bus.PubSubProducer); ok {
		return ps.Hold
	}
	return nil
}
