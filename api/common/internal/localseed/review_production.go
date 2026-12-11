package localseed

import (
	"context"
	"errors"
	"fmt"
	"regexp"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// The production review account (flows/auth.md "Store review sign-in"): App
// Review signs in against production, so production needs the one marked
// account, and it needs nothing else from the seed. This path writes that
// account and its designer profile and nothing more: no seed designer, post,
// order, follow, chat, measurement or photograph, and no object-store write.
// It reuses the seed's own review code (reviewBase, reviewDesigner), whose
// looks the empty post set leaves out.
const (
	ProductionProject = "apparule-website"
	ProductionDBName  = "apparule"
	ProductionDBUser  = "apparule"
	// ProductionConfirm is what REVIEW_CONFIRM must say, typed, for a write.
	ProductionConfirm = "write-production-apparule-website"

	productionDopplerProject = "apparule"
	productionDopplerConfig  = "prd"
)

// The production database is the Aiven service of the production project.
var productionDBHost = regexp.MustCompile(`^apparule-db-apparule-website\.[a-z0-9-]+\.aivencloud\.com$`)

// ProductionConfig is what the production path needs, read by ProductionFromEnv.
type ProductionConfig struct {
	DatabaseURL string
	// ReviewEmail is REVIEW_SIGNIN_EMAIL, normalized; never empty.
	ReviewEmail string
	Mode        string
}

// ProductionFromEnv is closed by default: the typed project, the Doppler
// apparule/prd config, and the production database must each match exactly,
// the run may not be inside a deployed service or CI, and a write needs the
// typed REVIEW_CONFIRM. Without REVIEW_MODE=write it only plans.
func ProductionFromEnv(getenv func(string) string) (*ProductionConfig, error) {
	if p := getenv("REVIEW_GCP_PROJECT"); p != ProductionProject {
		return nil, fmt.Errorf("REVIEW_GCP_PROJECT must be %q, not %q", ProductionProject, p)
	}
	if getenv("DOPPLER_PROJECT") != productionDopplerProject || getenv("DOPPLER_CONFIG") != productionDopplerConfig {
		return nil, fmt.Errorf("the settings must come from Doppler %s/%s", productionDopplerProject, productionDopplerConfig)
	}
	for _, v := range []string{"GOOGLE_CLOUD_PROJECT", "GCLOUD_PROJECT", "CLOUDSDK_CORE_PROJECT"} {
		if p := getenv(v); p != "" && p != ProductionProject {
			return nil, fmt.Errorf("%s is %q: this runs against %s only", v, p, ProductionProject)
		}
	}
	for _, v := range []string{"K_SERVICE", "K_REVISION", "KUBERNETES_SERVICE_HOST", "CI", "GITHUB_ACTIONS"} {
		if getenv(v) != "" {
			return nil, fmt.Errorf("%s is set: this runs from a workstation, never inside a service or CI", v)
		}
	}
	cfg := &ProductionConfig{DatabaseURL: getenv("DATABASE_URL"), Mode: getenv("REVIEW_MODE")}
	switch cfg.Mode {
	case "":
		cfg.Mode = ModeDryRun
	case ModeDryRun:
	case ModeWrite:
		if getenv("REVIEW_CONFIRM") != ProductionConfirm {
			return nil, fmt.Errorf("REVIEW_MODE=write needs REVIEW_CONFIRM=%s, typed", ProductionConfirm)
		}
	default:
		return nil, fmt.Errorf("REVIEW_MODE must be %q or %q", ModeDryRun, ModeWrite)
	}
	if err := RequireProduction(cfg.DatabaseURL); err != nil {
		return nil, err
	}
	var err error
	if cfg.ReviewEmail, err = reviewAddress(getenv("REVIEW_SIGNIN_EMAIL")); err != nil {
		return nil, err
	}
	if cfg.ReviewEmail == "" {
		return nil, errors.New("REVIEW_SIGNIN_EMAIL is required")
	}
	return cfg, nil
}

// RequireProduction refuses anything but the production database.
func RequireProduction(databaseURL string) error {
	u, err := parsePostgresURL(databaseURL)
	if err != nil {
		return err
	}
	if !productionDBHost.MatchString(strings.ToLower(u.Hostname())) {
		return errors.New("database host is not the production database")
	}
	if u.User == nil || u.User.Username() != ProductionDBUser {
		return fmt.Errorf("database user must be %s", ProductionDBUser)
	}
	if strings.TrimPrefix(u.Path, "/") != ProductionDBName {
		return fmt.Errorf("database name must be %s", ProductionDBName)
	}
	q := u.Query()
	if strings.TrimSpace(q.Get("host")) != "" || strings.TrimSpace(q.Get("hostaddr")) != "" {
		return errors.New("DATABASE_URL must not override the host")
	}
	switch q.Get("sslmode") {
	case "require", "verify-ca", "verify-full":
	default:
		return errors.New("DATABASE_URL must set sslmode=require (or verify-ca, verify-full)")
	}
	return nil
}

// ProductionResult is what a production run wrote, with the row counts of the
// tables a seed fills before and after, which must not change but for the one
// account.
type ProductionResult struct {
	Review         *ReviewSeed `json:"review_account"`
	AccountsBefore int         `json:"accounts_before"`
	AccountsAfter  int         `json:"accounts_after"`
	PostsBefore    int         `json:"posts_before"`
	PostsAfter     int         `json:"posts_after"`
	OrdersBefore   int         `json:"orders_before"`
	OrdersAfter    int         `json:"orders_after"`
}

// RunReviewProduction makes the review account at email, an adult designer
// with no payout details and no content, in one transaction. It is idempotent
// and refuses, writing nothing, when another account holds the address or the
// username or the review account has another address.
func RunReviewProduction(ctx context.Context, db *repository.DB, email string, now func() time.Time) (*ProductionResult, error) {
	if email == "" {
		return nil, errors.New("the review address is required")
	}
	if now == nil {
		now = time.Now
	}
	r := &run{ctx: ctx, o: Options{ReviewEmail: email, Logf: func(string, ...any) {}}, now: now(), res: &Result{},
		posts: map[string]*postState{}, account: map[string]string{}, design: map[string]string{}}
	out := &ProductionResult{}
	err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		var err error
		if out.AccountsBefore, out.PostsBefore, out.OrdersBefore, err = productionCounts(ctx, tx); err != nil {
			return err
		}
		id, review, err := r.reviewBase(tx)
		if err != nil {
			return err
		}
		if err := r.reviewDesigner(tx, id, review); err != nil {
			return err
		}
		out.Review = review
		out.AccountsAfter, out.PostsAfter, out.OrdersAfter, err = productionCounts(ctx, tx)
		return err
	})
	if err != nil {
		return nil, err
	}
	return out, nil
}

func productionCounts(ctx context.Context, tx pgx.Tx) (accounts, posts, orders int, err error) {
	err = tx.QueryRow(ctx, `SELECT (SELECT count(*) FROM account), (SELECT count(*) FROM post), (SELECT count(*) FROM request)`).
		Scan(&accounts, &posts, &orders)
	return
}

// ProductionReadBack is the review account read the way the sign-in and the
// apps read it.
type ProductionReadBack struct {
	Username       string   `json:"username"`
	Marked         bool     `json:"review_account"`
	Designer       bool     `json:"designer"`
	Adult          bool     `json:"adult"`
	PayoutDetails  bool     `json:"payout_details"`
	ReviewAccounts int      `json:"review_accounts"`
	Problems       []string `json:"problems,omitempty"`
}

// CheckReviewProduction reads the account at email back through the principal
// loader the API uses and names every way it differs from the wanted one.
func CheckReviewProduction(ctx context.Context, db *repository.DB, email string) (*ProductionReadBack, error) {
	rb := &ProductionReadBack{}
	err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		id, reason, err := repository.ReviewAccountAt(ctx, tx, email)
		if err != nil {
			return err
		}
		if reason != "" {
			rb.Problems = append(rb.Problems, "the fixed code is refused for the address: "+reason)
			return nil
		}
		p, err := repository.LoadPrincipal(ctx, tx, id)
		if err != nil {
			return err
		}
		rb.Username, rb.Marked, rb.Designer, rb.Adult = p.Username, p.ReviewAccount, p.DesignerID != nil, !p.Minor()
		if err := tx.QueryRow(ctx, `SELECT count(*) FROM account WHERE review_account`).Scan(&rb.ReviewAccounts); err != nil {
			return err
		}
		return tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM designer_profile d WHERE d.account_id = $1
			AND (d.kyc_state <> 'none' OR d.recipient_code IS NOT NULL OR d.payout_attempt_id IS NOT NULL))`, id).Scan(&rb.PayoutDetails)
	})
	if err != nil {
		return nil, err
	}
	if len(rb.Problems) == 0 && (rb.Username != ReviewUsername || !rb.Marked || !rb.Designer || !rb.Adult || rb.PayoutDetails || rb.ReviewAccounts != 1) {
		rb.Problems = append(rb.Problems, "the review account is not the marked adult designer with no payout details")
	}
	return rb, nil
}
