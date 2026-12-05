// Command server is api/common: the HTTP API, the Kafka consumers and the
// outbox publisher in one process (system-design.md §4). In cloud it scales
// to zero on request-based CPU (S-14): it publishes the outbox before a
// response, settles segmentation and commerce in turn (shared-messaging.md),
// and drains its own consumers inside POST /internal/settle, which Cloud
// Scheduler's captures job and uploads call. Cloud Scheduler calls
// POST /internal/jobs/{name} on it.
package main

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"slices"
	"syscall"
	"time"

	"golang.org/x/sync/errgroup"

	"github.com/cuesoftinc/apparule/api/common/internal/app"
	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/logging"
	"github.com/cuesoftinc/apparule/api/common/internal/middleware"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/router"
	"github.com/cuesoftinc/apparule/api/common/migrations"
)

func main() {
	slog.SetDefault(logging.New(os.Stdout, os.Getenv("LOG_LEVEL")))
	if err := run(); err != nil {
		slog.Error("exiting", "error", err)
		os.Exit(1)
	}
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
	a, err := app.New(ctx, cfg)
	if err != nil {
		return err
	}
	defer a.Close()

	if err := migrations.Apply(ctx, a.DB.Pool); err != nil {
		return err
	}

	producer, err := kafka.NewProducer(cfg.Kafka, a.Contract, a.Store)
	if err != nil {
		return err
	}
	defer producer.Close()
	s := a.Services
	consumers := map[string]map[string]kafka.Handler{
		kafka.TopicUploads: {
			kafka.EventCaptureUploaded: s.OnCaptureUploaded,
			kafka.EventMediaUploaded:   s.OnMediaUploaded,
		},
		kafka.TopicResults: {
			kafka.EventCaptureMeasured: s.OnCaptureMeasured,
			kafka.EventPaymentsOutcome: s.OnPaymentOutcome,
		},
	}
	failures := map[string]kafka.Failure{
		kafka.EventCaptureUploaded: s.OnCaptureUploadedFailed,
		kafka.EventCaptureMeasured: s.OnCaptureMeasuredFailed,
		kafka.EventPaymentsOutcome: s.OnPaymentOutcomeFailed,
	}
	var running []*kafka.Consumer
	for topic, handlers := range consumers {
		c, err := kafka.NewConsumer(cfg.Kafka, "apparule-common", topic, handlers, failures, a.Contract, a.Store)
		if err != nil {
			return err
		}
		running = append(running, c)
	}

	ssoStore := ratelimit.NewSSOStore(a.Limiter)
	sso, err := newAuthHandler(cfg, s, ssoStore, auth.NewGoogleSSO(cfg.Auth.GoogleClientID, cfg.Auth.GoogleClientSecret), a.DB, a.Limiter)
	if err != nil {
		return err
	}
	if a.Apple != nil {
		sso.WithApple(a.Apple)
	}
	parts := newSettleWiring(cfg, a.DB, producer, handler.NewGoogleVerifier(),
		func(ctx context.Context, budget time.Duration) bool {
			caughtUp := make([]bool, len(running))
			var dg errgroup.Group
			for i, c := range running {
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
		},
		func(settle func(context.Context)) map[string]func(context.Context) error {
			return a.Jobs(false, settle)
		})
	settleOnRequest, publisher := parts.onRequest, parts.publisher
	ready := func(ctx context.Context) error {
		if err := a.DB.Ping(ctx); err != nil {
			return err
		}
		if settleOnRequest {
			return nil // consumers run inside a settle, not between requests
		}
		for _, c := range running {
			if !c.Running() {
				return errors.New("consumer stopped")
			}
		}
		return nil
	}
	var api http.Handler = router.New(&handler.Handlers{S: s}, sso, middleware.Authenticate(cfg, s), cfg.CORSOrigins, ready, parts.jobs, parts.settles)
	if settleOnRequest {
		api = flushBeforeResponse(api, func(ctx context.Context) {
			if _, err := publisher.Flush(ctx); err != nil {
				slog.WarnContext(ctx, "outbox flush failed; the next pass retries", "step", "outbox", "error", err)
			}
		})
	}
	srv := &http.Server{Addr: ":" + cfg.Port, Handler: api, ReadHeaderTimeout: 10 * time.Second}

	g, gctx := errgroup.WithContext(ctx)
	if !settleOnRequest {
		g.Go(func() error { publisher.Run(gctx); return nil })
		for _, c := range running {
			g.Go(func() error { return c.Run(gctx) })
		}
	}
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
	// Consumers return only when gctx ends: a failing message is retried,
	// recorded and committed, never a reason to take the HTTP API down.
	return g.Wait()
}
