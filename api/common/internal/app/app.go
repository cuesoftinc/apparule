// Package app wires config into dependencies once, for cmd/server and
// cmd/jobs alike, and builds the one job map both run.
package app

import (
	"context"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/mail"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
	"github.com/cuesoftinc/apparule/api/common/internal/sweep"
	"github.com/cuesoftinc/apparule/api/common/internal/ticket"
	"github.com/cuesoftinc/apparule/api/common/migrations"
)

type App struct {
	Config   *config.Config
	DB       *repository.DB
	Store    storage.Store
	Limiter  *ratelimit.Limiter
	Contract *kafka.Contract
	Services *service.Services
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
	return &App{
		Config: cfg, DB: db, Store: store, Limiter: limiter, Contract: contract,
		Services: &service.Services{DB: db, Store: store, Tickets: signer, Limiter: limiter, Config: cfg, Now: time.Now, Mailer: mailer(cfg)},
	}, nil
}

// mailer is Brevo when its key is set, the logging stub off Cloud Run, and
// nothing on Cloud Run without a key: a deployment never logs a sign-in code.
func mailer(cfg *config.Config) mail.Sender {
	switch {
	case cfg.Mail.BrevoAPIKey != "":
		return mail.NewBrevo(cfg.Mail.BrevoAPIKey, cfg.Mail.BrevoFromEmail, cfg.Mail.BrevoFromName, cfg.Mail.BrevoURL)
	case !cfg.OnCloudRun:
		return mail.Log{}
	}
	return nil
}

// Jobs is the job map for cmd/jobs (withMigrate) and POST /internal/jobs/{name}.
// settle is what the captures job runs after its sweep to publish the outbox
// and drain the consumers; nil where a running server does that itself.
func (a *App) Jobs(withMigrate bool, settle func(context.Context)) map[string]func(context.Context) error {
	sweeper := &sweep.Sweeper{DB: a.DB, Store: a.Store, Services: a.Services, Now: time.Now, Settle: settle, Limits: a.Config.Limits}
	jobs := sweeper.Jobs()
	if withMigrate {
		jobs["migrate"] = func(ctx context.Context) error { return migrations.Apply(ctx, a.DB.Pool) }
	}
	return jobs
}

func (a *App) Close() {
	a.DB.Close()
	_ = a.Limiter.Close()
}
