// Command liveprovider is the local live channel provider: it answers
// live.requested with live.state for a MediaMTX server (LIVE_PROVIDER
// mediamtx) and serves MediaMTX's auth callback. Cloud runs the Google Live
// Stream API provider instead (C66). BUS_DRIVER picks the bus: on kafka (default)
// it consumes the requests lane itself; on pubsub a push subscription calls
// POST /internal/pubsub with each live.requested, and there is no consumer.
package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"strconv"
	"strings"
	"syscall"
	"time"

	"golang.org/x/sync/errgroup"

	"github.com/cuesoftinc/apparule/api/common/internal/bus"
	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/liveprovider"
	"github.com/cuesoftinc/apparule/api/common/internal/logging"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
	_ "github.com/cuesoftinc/apparule/api/common/internal/tracegate"
)

func main() {
	_, stop := logging.Setup(logging.ServiceLiveProvider)
	defer stop()
	if err := run(); err != nil {
		slog.Error("exiting", "error", err)
		stop()
		os.Exit(1)
	}
}

func envOr(name, fallback string) string {
	if v := os.Getenv(name); v != "" {
		return v
	}
	return fallback
}

func envInt(name string, fallback int) int {
	if n, err := strconv.Atoi(os.Getenv(name)); err == nil && n > 0 {
		return n
	}
	return fallback
}

func run() error {
	cfg, err := config.Load()
	if err != nil {
		return err
	}
	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()

	store, err := storage.Open(ctx, cfg.Storage)
	if err != nil {
		return err
	}
	contract, err := kafka.LoadContract()
	if err != nil {
		return err
	}
	producer, err := bus.NewProducer(ctx, cfg, contract, store)
	if err != nil {
		return err
	}
	defer producer.Close()
	internalAudience := strings.TrimRight(os.Getenv("INTERNAL_AUDIENCE"), "/")
	var pollers []*liveprovider.Provider
	var gateways []*liveprovider.Gateway

	mux := http.NewServeMux()
	var handle kafka.Handler
	switch mode := os.Getenv("LIVE_PROVIDER"); mode {
	case "cloudflare", "fake":
		fake := liveprovider.NewFake()
		fake.AutoConnect = true
		fake.ManifestURL = os.Getenv("FAKE_MANIFEST_URL") // staging only: a playable test stream for the frame sampler
		var be liveprovider.Backend = fake
		if os.Getenv("LIVE_PROVIDER") == "cloudflare" {
			cf := liveprovider.NewCloudflare(os.Getenv("CLOUDFLARE_ACCOUNT_ID"), os.Getenv("CLOUDFLARE_STREAM_TOKEN"), os.Getenv("CLOUDFLARE_CUSTOMER_CODE"))
			cf.SignedPlayback = os.Getenv("CLOUDFLARE_STREAM_SIGNING_KEY_ID") != "" && os.Getenv("CLOUDFLARE_STREAM_SIGNING_KEY_PEM") != ""
			be = cf
		}
		secrets := liveprovider.Secrets{
			Stream:       os.Getenv("CLOUDFLARE_WEBHOOK_SECRET"),
			Notification: os.Getenv("CLOUDFLARE_NOTIFICATION_SECRET"),
		}
		gcfg := liveprovider.GatewayConfig{RecordingsOnly: secrets.Any()}
		// api/media judges a frame of every live output (flows/trust-safety.md §5); unset (local runs) nothing is sampled.
		if mediaURL := strings.TrimRight(os.Getenv("MEDIA_URL"), "/"); mediaURL != "" {
			sm := liveprovider.MediaSampler{URL: mediaURL}
			if os.Getenv("K_SERVICE") != "" {
				sm.Token = liveprovider.MetadataToken
			}
			gcfg.Sampler = sm
			// Signed playback needs a token to read the output; the sampler is given one so an unreadable picture is
			// never mistaken for a clean one.
			if id, pem := os.Getenv("CLOUDFLARE_STREAM_SIGNING_KEY_ID"), os.Getenv("CLOUDFLARE_STREAM_SIGNING_KEY_PEM"); id != "" && pem != "" {
				signer, err := liveprovider.NewSigner(id, pem)
				if err != nil {
					return err
				}
				gcfg.ManifestSigner = func(manifest string, ttl time.Duration) string { return signer.SignManifest(manifest, time.Now(), ttl) }
			}
		}
		// On Cloud Run the provider sleeps between requests, so api/common drives the sampling once a minute (POST
		// /internal/live/sweep) and each window runs inside that request, where the instance has its CPU. The window is
		// longer than the minute between calls, so the next starts before the last ends.
		if os.Getenv("LIVE_SAMPLE_MODE") == "sweep" {
			gcfg.SweepOnly = true
			gcfg.SampleWindow, gcfg.SampleMargin = 75*time.Second, 15*time.Second
		}
		gw := liveprovider.NewGateway(gcfg, be, store, liveprovider.KafkaEmitter{Producer: producer})
		guard := handler.InternalGuard(handler.NewGoogleVerifier(), internalAudience, strings.Split(os.Getenv("INTERNAL_INVOKERS"), ","))
		if gcfg.Sampler != nil { // with no media service there is nothing to sweep
			mux.Handle("POST /internal/live/sweep", guard(sweepHandler(gw)))
		}
		handle = func(ctx context.Context, data json.RawMessage) error {
			return gw.OnRequest(ctx, kafka.RequestID(ctx), data)
		}
		// With a webhook or notification secret the service pushes the encoder's state and the poller only fetches
		// recordings that were not ready at the end; without one the route refuses everything and
		// the gateway polls the encoder as well.
		if secrets.Any() {
			mux.Handle("POST /webhook", liveprovider.WebhookHandler(gw, secrets, nil))
		} else {
			mux.Handle("POST /webhook", liveprovider.WebhookOff())
		}
		gateways = append(gateways, gw)
	case "mediamtx":
		mtx := os.Getenv("MEDIAMTX_API")
		if mtx == "" {
			return errors.New("LIVE_PROVIDER=mediamtx needs MEDIAMTX_API")
		}
		provider := liveprovider.New(liveprovider.Config{
			PublicHost: envOr("LIVE_PUBLIC_HOST", "localhost"),
			RTMPPort:   envInt("LIVE_RTMP_PORT", 1935),
			HLSPort:    envInt("LIVE_HLS_PORT", 8888),
			// MediaMTX writes each stream here; empty turns replays off.
			RecordingsDir: os.Getenv("LIVE_RECORDINGS_DIR"),
		}, store, liveprovider.NewMediaMTX(mtx), liveprovider.KafkaEmitter{Producer: producer})
		handle = func(ctx context.Context, data json.RawMessage) error {
			return provider.OnRequest(ctx, kafka.RequestID(ctx), data)
		}
		mux.Handle("POST /auth", liveprovider.AuthHandler(provider))
		pollers = append(pollers, provider)
	default:
		return fmt.Errorf("LIVE_PROVIDER %q is not cloudflare, fake or mediamtx", mode)
	}

	handlers := map[string]kafka.Handler{
		kafka.EventLiveRequested: func(ctx context.Context, data json.RawMessage) error {
			return handle(ctx, data)
		},
	}
	// consumer reads the requests lane on kafka; on pubsub the same routine is the push handler's.
	var consumer *kafka.Consumer
	switch cfg.BusDriver {
	case config.DriverKafka:
		consumer, err = kafka.NewConsumer(cfg.Kafka, "apparule-live-provider", kafka.TopicRequests, handlers, nil, contract, store)
		if err != nil {
			return err
		}
	case config.DriverPubSub:
		router := kafka.NewRouter(kafka.TopicRequests, handlers, nil, contract, store)
		mux.Handle("POST /internal/pubsub", pushHandler(handler.NewGoogleVerifier(), internalAudience, cfg.PushInvokers, router))
	}

	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		if consumer != nil && !consumer.Running() {
			http.Error(w, "consumer stopped", http.StatusServiceUnavailable)
			return
		}
		w.WriteHeader(http.StatusOK)
	})
	srv := &http.Server{Addr: ":" + envOr("LIVE_PROVIDER_PORT", "8090"), Handler: mux, ReadHeaderTimeout: 10 * time.Second}

	g, gctx := errgroup.WithContext(ctx)
	if consumer != nil {
		g.Go(func() error { return consumer.Run(gctx) })
	}
	g.Go(func() error {
		for _, gw := range gateways {
			go gw.Run(gctx, time.Duration(envInt("LIVE_POLL_SECONDS", 60))*time.Second, func(err error) { slog.WarnContext(gctx, "live provider poll failed", "error", err) })
		}
		for _, p := range pollers {
			go p.Run(gctx, time.Second, func(err error) { slog.WarnContext(gctx, "live poll failed", "error", err) })
		}
		return nil
	})
	g.Go(func() error {
		slog.Info("live provider listening", "addr", srv.Addr)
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
	return g.Wait()
}

// sweepHandler runs one sampling sweep. It keeps going if the caller gives up (a scheduler that timed out must not leave
// streams half-sampled), bounded to the longest a window and its margin can take.
func sweepHandler(gw *liveprovider.Gateway) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ctx, cancel := context.WithTimeout(context.WithoutCancel(r.Context()), 3*time.Minute)
		defer cancel()
		res, err := gw.Sweep(ctx)
		if err != nil {
			slog.WarnContext(ctx, "live sweep had errors", "error", err)
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(res)
	})
}

// pushHandler serves the live.requested push subscription (ordered by stream id): the same routine the Kafka
// consumer runs, behind a guard that passes only the push service account.
func pushHandler(v handler.Verifier, audience string, invokers []string, router *kafka.Consumer) http.Handler {
	return handler.InternalGuard(v, audience, invokers)(&bus.Push{Topic: kafka.TopicRequests, Processor: router})
}
