// Package app wires config into dependencies once, for cmd/server and
// cmd/jobs alike, and builds the one job map both run.
package app

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/ads"
	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/bus"
	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/hls"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/liveprovider"
	"github.com/cuesoftinc/apparule/api/common/internal/mail"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/readcache"
	"github.com/cuesoftinc/apparule/api/common/internal/realtime"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/shipping"
	"github.com/cuesoftinc/apparule/api/common/internal/sms"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
	"github.com/cuesoftinc/apparule/api/common/internal/sweep"
	"github.com/cuesoftinc/apparule/api/common/internal/tagging"
	"github.com/cuesoftinc/apparule/api/common/internal/ticket"
	"github.com/cuesoftinc/apparule/api/common/internal/tryon"
	"github.com/cuesoftinc/apparule/api/common/internal/wake"
	"github.com/cuesoftinc/apparule/api/common/migrations"
)

type App struct {
	Config   *config.Config
	DB       *repository.DB
	Store    storage.Store
	Limiter  *ratelimit.Limiter
	Contract *kafka.Contract
	Services *service.Services
	// Apple is the Sign in with Apple client; nil where Apple is off.
	Apple *auth.Apple
	// Rooms is the Redis live presence; nil where Redis is off.
	Rooms *ratelimit.Presence
}

func New(ctx context.Context, cfg *config.Config) (*App, error) {
	db, err := repository.Open(ctx, cfg.DatabaseURL)
	if err != nil {
		return nil, err
	}
	store, err := storage.Open(ctx, cfg.Storage)
	if err != nil {
		return nil, err
	}
	contract, err := kafka.LoadContract()
	if err != nil {
		return nil, err
	}
	limiter := ratelimit.New(cfg.Redis)
	signer := ticket.NewSigner(cfg.Ticket.KeyID, cfg.Ticket.PrivateKey, cfg.Ticket.TTL)
	var appleClient *auth.Apple
	report := cfg.CapabilityReport()
	services := &service.Services{DB: db, Store: store, Tickets: signer, Limiter: limiter, Config: cfg, Now: time.Now, Mailer: mailer(cfg), SMS: smsSender(cfg), Capabilities: &report}
	if pb := cfg.Playback; pb.APIURL != "" && len(cfg.Auth.JWTSecret) >= 16 {
		services.HLS = &hls.Gateway{Store: store, APIURL: pb.APIURL, Secret: []byte(cfg.Auth.JWTSecret), TTL: 15 * time.Minute,
			CDN: storage.CDN{Host: pb.CDNHost, KeyName: pb.CDNKeyName, Key: pb.CDNKey}}
	}
	if pb := cfg.Playback; pb.CDNImages {
		services.ImageCDN = storage.CDN{Host: pb.CDNHost, KeyName: pb.CDNKeyName, Key: pb.CDNKey}
	}
	if pings := realtime.New(cfg.Redis); pings != nil {
		services.Pings = pings
	}
	// Live rooms count in Redis where it is configured, else in process.
	var rooms *ratelimit.Presence
	if rooms = ratelimit.NewPresence(cfg.Redis, service.PresenceWindow); rooms != nil {
		services.Presence = rooms
	}
	shipCfg := cfg.Shipping.Adapters()
	carrier, err := shipping.Open(shipCfg)
	if err != nil {
		return nil, err
	}
	services.Shipping = carrier
	if u, ok := carrier.(*shipping.Router); ok && u.Unverified() {
		slog.Warn("a shipping carrier adapter has not been run against the live carrier", "step", "startup", "carriers", cfg.Shipping.Carrier, "unverified", u.UnverifiedNames())
	}
	if cfg.LiveSigning.KeyID != "" || cfg.LiveSigning.PEM != "" {
		signer, err := liveprovider.NewSigner(cfg.LiveSigning.KeyID, cfg.LiveSigning.PEM)
		if err != nil {
			return nil, err
		}
		services.LiveSigner = signer
	}
	if cfg.Tagging.Enabled() {
		services.Tagger = &tagging.Tagger{Model: tagging.NewClaude(cfg.Tagging.APIKey, cfg.Tagging.Model, "", nil)}
	}
	if cfg.TryOn.URL != "" {
		services.TryOnFitter = tryon.NewAuthenticated(cfg.TryOn.URL)
	}
	if tryOn := cfg.Wake.TryOn; tryOn != "" {
		waker := wake.New()
		services.TryOnCredits = func(ctx context.Context) error {
			answer, err := waker.Forward(ctx, tryOn, "/internal/credits", nil, nil, tryOnCreditsWait)
			if err != nil {
				return err
			}
			if answer.Status != http.StatusOK {
				return fmt.Errorf("the try on worker answered %d to the credit check", answer.Status)
			}
			return nil
		}
	}
	if cfg.Wake.Live != "" {
		live, waker := cfg.Wake.Live, wake.New()
		services.LiveWebhook = func(ctx context.Context, body []byte, auth http.Header) (*wake.Answer, error) {
			header := auth.Clone()
			header.Set("Content-Type", "application/json")
			return waker.Forward(ctx, live, "/webhook", body, header, 20*time.Second)
		}
		services.LiveSweep = func(ctx context.Context) error {
			answer, err := waker.Forward(ctx, live, "/internal/live/sweep", nil, nil, liveSweepWait)
			if err != nil {
				return err
			}
			if answer.Status != http.StatusOK {
				return fmt.Errorf("live provider answered %d to a sampling sweep", answer.Status)
			}
			return nil
		}
	}
	// The read cache shares the limiter's Valkey client: no second pool.
	if client, prefix := limiter.Client(); client != nil {
		services.ReadCache = readcache.New(client, prefix)
		repository.SetAuthHook(services.ReadCache.BumpAuth)
	}
	services.Ads = adsDeps(cfg, limiter)
	services.Slotter = service.NewAdsSlotter(services)
	services.ServeCampaign = services.ServeCampaignOf
	// The server signs in with Apple and the retention job revokes Apple on
	// purge, so both get the client.
	if cfg.Auth.AppleEnabled() {
		apple, err := auth.NewApple(auth.AppleConfig{
			ClientID: cfg.Auth.AppleClientID, TeamID: cfg.Auth.AppleTeamID, KeyID: cfg.Auth.AppleKeyID,
			PrivateKey: cfg.Auth.ApplePrivateKey, RedirectURI: cfg.Auth.AppleRedirectURI,
			BaseURL: cfg.Auth.AppleAuthBaseURL, Audiences: cfg.Auth.AppleAudiences,
		})
		if err != nil {
			return nil, err
		}
		services.Apple, appleClient = apple, apple
	}
	return &App{Config: cfg, DB: db, Store: store, Limiter: limiter, Contract: contract, Services: services, Apple: appleClient, Rooms: rooms}, nil
}

// adsDeps wires the ads domain's outside parts. Without Redis nothing is
// counted or served (fails closed); without a moderation URL nothing is submitted.
func adsDeps(cfg *config.Config, limiter *ratelimit.Limiter) service.AdsDeps {
	var deps service.AdsDeps
	if client, prefix := limiter.Client(); client != nil {
		deps.Counters = ads.NewRedis(client, prefix)
	}
	deps.Serve = ads.NewSigner(cfg.Ticket.PrivateKey)
	if cfg.Ads.ModerationURL != "" {
		deps.Policy = service.NewAdPolicyHTTP(cfg.Ads.ModerationURL)
	}
	return deps
}

// mailer is Brevo when its key is set, the logging stub only when a local run
// asks for it with MAIL_LOG_ONLY, and nothing otherwise: a deployment never
// logs a sign-in code, and without a sender email sign-in answers that it is
// unavailable.
func mailer(cfg *config.Config) mail.Sender {
	switch {
	case cfg.Mail.BrevoAPIKey != "":
		return mail.NewBrevo(cfg.Mail.BrevoAPIKey, cfg.Mail.BrevoFromEmail, cfg.Mail.BrevoFromName, cfg.Mail.BrevoURL)
	case cfg.Mail.LogOnly && !cfg.OnCloudRun:
		return mail.Log{}
	}
	return nil
}

// smsSender is Brevo's transactional SMS when the Brevo key is set, and nothing
// otherwise: phone sign-in then answers that it is unavailable and
// /auth/providers does not report phone.
func smsSender(cfg *config.Config) sms.Sender {
	if cfg.Mail.BrevoAPIKey == "" {
		return nil
	}
	return sms.NewBrevo(cfg.Mail.BrevoAPIKey, cfg.Mail.BrevoSMSSender, cfg.Mail.BrevoSMSURL)
}

// Jobs is the job map for cmd/jobs (withMigrate) and POST /internal/jobs/{name}.
// settle is what the captures job runs after its sweep to publish the outbox
// and drain the consumers; nil where a running server does that itself.
func (a *App) Jobs(withMigrate bool, settle func(context.Context)) map[string]func(context.Context) error {
	// A scheduled job answers inside 50 s, so retention stops starting accounts
	// at 40 s and resumes next run; the manual runner has no deadline.
	budget := 40 * time.Second
	if withMigrate {
		budget = 0
	}
	sweeper := &sweep.Sweeper{DB: a.DB, Store: a.Store, Services: a.Services, Now: time.Now, Settle: settle, Limits: a.Config.Limits, Budget: budget}
	jobs := sweeper.Jobs()
	// A job (retention purge, expiries, sweeps) can hide or remove what readers see; the read cache drops with it.
	for name, run := range jobs {
		jobs[name] = dropCacheAfterJob(a.Services.ReadCache, run)
	}
	if withMigrate {
		jobs["migrate"] = func(ctx context.Context) error { return migrations.Apply(ctx, a.DB.Pool) }
	}
	if a.Config.BusDriver == config.DriverPubSub {
		jobs["hold"] = a.holdSweep
	}
	return jobs
}

// holdSweep copies the data of every message held without a copy (bus.SecureHeld),
// then removes held money events whose outcome is applied (bus.ResolveApplied):
// a payment refused on a wrong route waits on the dead-letter hold until the
// payments sweep has commerce decide it again, then this removes the spent copy.
// Money is never replayed; anything else on the hold waits for a person.
func (a *App) holdSweep(ctx context.Context) error {
	hold, err := bus.NewPubSubHold(ctx, a.Config.PubSub.Project, a.Config.PubSub.TopicPrefix)
	if err != nil {
		return err
	}
	defer hold.Close()
	// First keep the data of anything held without a copy (by another service, or by Pub/Sub itself):
	// a claim check lasts a day, the hold 7.
	copied, pointer, missing, serr := bus.SecureHeld(ctx, hold, hold.Rehold, a.Store, a.Contract.Validate)
	resolved, left, err := bus.ResolveApplied(ctx, hold, func(ctx context.Context, m bus.Held) (bool, error) {
		return a.Services.HeldMoneyApplied(ctx, m.Data)
	})
	slog.InfoContext(ctx, "hold swept", "step", "hold", "copied", copied, "pointer", pointer, "missing", missing, "resolved", resolved, "left", left)
	return errors.Join(serr, err)
}

func (a *App) Close() {
	a.DB.Close()
	_ = a.Limiter.Close()
	if a.Rooms != nil {
		_ = a.Rooms.Close()
	}
}

// liveSweepWait is how long a sampling sweep may take: a window (75 s) and its margin (15 s) and a moment to start.
const liveSweepWait = 100 * time.Second

// tryOnCreditsWait is how long the daily credit check waits for the try on worker: a cold start and one call to the provider.
const tryOnCreditsWait = 20 * time.Second
