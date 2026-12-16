// Package sessionmint makes a signed-in test session without the sign-in
// flow: it finds or creates an account in the local compose stack's database
// and signs the same session token a sign-in would. It backs cmd/mintsession,
// which is excluded from every image, and refuses anything but the local stack.
package sessionmint

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/localseed"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// ConfirmValue is what MINT_SESSION_CONFIRM must say: a command that signs
// sessions without a sign-in never runs by accident.
const ConfirmValue = "local-test"

// Config is what Mint needs, read from the environment by FromEnv.
type Config struct {
	DatabaseURL string
	JWTSecret   string
	TTL         time.Duration
}

// FromEnv fails closed: the confirmation must be typed, the environment must
// not look deployed, and the database must be the local compose stack's.
func FromEnv(getenv func(string) string) (*Config, error) {
	if getenv("MINT_SESSION_CONFIRM") != ConfirmValue {
		return nil, fmt.Errorf("MINT_SESSION_CONFIRM must be %q", ConfirmValue)
	}
	for _, v := range []string{"K_SERVICE", "K_REVISION", "KUBERNETES_SERVICE_HOST"} {
		if getenv(v) != "" {
			return nil, fmt.Errorf("%s is set: this looks like a deployed environment", v)
		}
	}
	cfg := &Config{DatabaseURL: getenv("DATABASE_URL"), JWTSecret: getenv("JWT_SECRET"), TTL: time.Hour}
	if cfg.DatabaseURL == "" || cfg.JWTSecret == "" {
		return nil, errors.New("DATABASE_URL and JWT_SECRET are required")
	}
	if raw := strings.TrimSpace(getenv("JWT_ACCESS_TTL")); raw != "" {
		d, err := time.ParseDuration(raw)
		if err != nil || d <= 0 {
			return nil, errors.New("JWT_ACCESS_TTL must be a positive duration")
		}
		cfg.TTL = d
	}
	// The storage and media arguments are not used: only the database is local-checked here.
	if err := localseed.RequireLocal(cfg.DatabaseURL, "localhost", ""); err != nil {
		return nil, err
	}
	return cfg, nil
}

// Account is who to sign in as. An account that does not exist is created as a
// grown-up who accepted the terms, so a session needs no further steps; a
// Designer also has verified payout details, which requests need, and lives in
// Country (default NG, paid through Paystack in naira): the country decides the
// currency of the designer's prices and orders and the provider that charges them.
type Account struct {
	Email    string
	Username string
	Designer bool
	Country  string
}

// Minted is a session: the token a client sends as a bearer, or as the
// session cookie's value.
type Minted struct {
	AccountID string `json:"account_id"`
	Username  string `json:"username"`
	Token     string `json:"access_token"`
	Created   bool   `json:"created"`
}

// Mint returns a session for the account. An existing account is left as it is.
func Mint(ctx context.Context, db *repository.DB, cfg *Config, a Account, now time.Time) (*Minted, error) {
	email := strings.ToLower(strings.TrimSpace(a.Email))
	if email == "" || !strings.Contains(email, "@") {
		return nil, errors.New("an email address is required")
	}
	out := &Minted{}
	var epoch int64
	err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		id, err := repository.FindAccountByEmail(ctx, tx, email)
		switch {
		case errors.Is(err, repository.ErrNotFound):
			if id, err = create(ctx, tx, email, a); err != nil {
				return err
			}
			out.Created = true
		case err != nil:
			return err
		}
		state, err := repository.GetSessionState(ctx, tx, id)
		if err != nil {
			return err
		}
		if state.Suspended {
			return errors.New("the account is suspended, or is a seeded one: no session is issued for it")
		}
		p, err := repository.LoadPrincipal(ctx, tx, id)
		if err != nil {
			return err
		}
		out.AccountID, out.Username, epoch = id, p.Username, state.Epoch
		return nil
	})
	if err != nil {
		return nil, err
	}
	if out.Token, err = auth.IssueToken(cfg.JWTSecret, cfg.TTL, out.AccountID, email, epoch, now); err != nil {
		return nil, err
	}
	return out, nil
}

func create(ctx context.Context, tx pgx.Tx, email string, a Account) (string, error) {
	username := strings.ToLower(strings.TrimSpace(a.Username))
	if username == "" {
		username = defaultUsername(email)
	}
	id, err := repository.CreateAccount(ctx, tx, repository.NewAccount{Email: email, Username: username, DisplayName: username})
	if err != nil {
		return "", err
	}
	if _, err := tx.Exec(ctx, `UPDATE account SET age_band = $2 WHERE id = $1`, id, repository.AgeBand18Plus); err != nil {
		return "", err
	}
	for _, doc := range []string{"tos", "privacy"} {
		if _, err := repository.RecordConsent(ctx, tx, id, doc, "1", true); err != nil {
			return "", err
		}
	}
	if !a.Designer {
		return id, nil
	}
	designer, err := repository.EnableDesigner(ctx, tx, id, username, "")
	if err != nil {
		return "", err
	}
	attempt := uuid.NewString()
	recipient, name, bank, last4 := "RCP_mint_"+username, username, "Test Bank", "0000"
	if err := repository.StartPayoutAttempt(ctx, tx, designer, attempt, "000", bank, last4); err != nil {
		return "", err
	}
	if _, err := repository.FinishPayoutAttempt(ctx, tx, designer, attempt, true, &recipient, &name, &bank, &last4, nil); err != nil {
		return "", err
	}
	if _, err = tx.Exec(ctx, `UPDATE designer_profile SET verified = true WHERE id = $1`, designer); err != nil {
		return "", err
	}
	country := strings.ToUpper(strings.TrimSpace(a.Country))
	if country == "" {
		country = "NG"
	}
	_, err = tx.Exec(ctx, `UPDATE account SET profile_location = jsonb_build_object('city', '', 'state', '', 'country', $2::text) WHERE id = $1`, id, country)
	return id, err
}

// defaultUsername is the address before the @, in the characters a username allows, 30 at most.
func defaultUsername(email string) string {
	local, _, _ := strings.Cut(email, "@")
	local = strings.Map(func(r rune) rune {
		if r >= 'a' && r <= 'z' || r >= '0' && r <= '9' || r == '.' || r == '_' {
			return r
		}
		return '.'
	}, strings.ToLower(local))
	if len(local) > 30 {
		local = local[:30]
	}
	return local
}
