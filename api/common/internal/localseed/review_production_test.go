package localseed

import (
	"context"
	"fmt"
	"reflect"
	"sort"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

func productionEnv() map[string]string {
	return map[string]string{
		"REVIEW_GCP_PROJECT": ProductionProject, "DOPPLER_PROJECT": "apparule", "DOPPLER_CONFIG": "prd",
		"DATABASE_URL":        "postgres://apparule:x@apparule-db-apparule-website.d.aivencloud.com:27633/apparule?sslmode=require&pool_max_conns=4",
		"REVIEW_SIGNIN_EMAIL": testReviewEmail,
	}
}

func productionFromEnv(m map[string]string) (*ProductionConfig, error) {
	return ProductionFromEnv(func(k string) string { return m[k] })
}

// The guard accepts the production database from Doppler apparule/prd and
// nothing else, plans by default, and a write needs the typed confirmation.
func TestProductionGuardAcceptsOnlyProduction(t *testing.T) {
	cfg, err := productionFromEnv(productionEnv())
	if err != nil || cfg.Mode != ModeDryRun || cfg.ReviewEmail != testReviewEmail {
		t.Fatalf("plan: %+v, %v", cfg, err)
	}
	write := productionEnv()
	write["REVIEW_MODE"], write["REVIEW_CONFIRM"] = ModeWrite, ProductionConfirm
	if cfg, err := productionFromEnv(write); err != nil || cfg.Mode != ModeWrite {
		t.Fatalf("write: %+v, %v", cfg, err)
	}
	db := func(u string) func(map[string]string) { return func(m map[string]string) { m["DATABASE_URL"] = u } }
	set := func(k, v string) func(map[string]string) { return func(m map[string]string) { m[k] = v } }
	cases := map[string]func(map[string]string){
		"no project":               set("REVIEW_GCP_PROJECT", ""),
		"sandbox project":          set("REVIEW_GCP_PROJECT", SandboxProject),
		"stg config":               set("DOPPLER_CONFIG", "stg"),
		"not run by doppler":       set("DOPPLER_CONFIG", ""),
		"other doppler project":    set("DOPPLER_PROJECT", "cueprise"),
		"gcloud on the sandbox":    set("GOOGLE_CLOUD_PROJECT", SandboxProject),
		"inside a service":         set("K_SERVICE", "apparule-api-common"),
		"inside CI":                set("CI", "true"),
		"write without confirm":    set("REVIEW_MODE", ModeWrite),
		"write with a wrong typed": func(m map[string]string) { m["REVIEW_MODE"], m["REVIEW_CONFIRM"] = ModeWrite, "production" },
		"write with the sandbox's": func(m map[string]string) { m["REVIEW_MODE"], m["REVIEW_CONFIRM"] = ModeWrite, SandboxConfirm },
		"unknown mode":             set("REVIEW_MODE", "yes"),
		"no address":               set("REVIEW_SIGNIN_EMAIL", ""),
		"bad address":              set("REVIEW_SIGNIN_EMAIL", "appreview"),
		"seed domain address":      set("REVIEW_SIGNIN_EMAIL", "review@apparule.test"),
		"sandbox database":         db("postgres://cuesoft:x@sandbox-db-sandbox-e306a.a.aivencloud.com:12345/apparule?sslmode=require"),
		"local database":           db("postgres://apparule_app:x@localhost:5432/apparule?sslmode=disable"),
		"look-alike host":          db("postgres://apparule:x@apparule-db-apparule-website.d.aivencloud.com.evil.example:1/apparule?sslmode=require"),
		"prefixed look-alike host": db("postgres://apparule:x@evil-apparule-db-apparule-website.d.aivencloud.com:1/apparule?sslmode=require"),
		"another aiven project":    db("postgres://apparule:x@apparule-db-other.d.aivencloud.com:1/apparule?sslmode=require"),
		"another role":             db("postgres://cuesoft:x@apparule-db-apparule-website.d.aivencloud.com:1/apparule?sslmode=require"),
		"another database":         db("postgres://apparule:x@apparule-db-apparule-website.d.aivencloud.com:1/cuesoft?sslmode=require"),
		"no tls":                   db("postgres://apparule:x@apparule-db-apparule-website.d.aivencloud.com:1/apparule?sslmode=disable"),
		"host override":            db("postgres://apparule:x@apparule-db-apparule-website.d.aivencloud.com:1/apparule?sslmode=require&host=10.1.2.3"),
		"hostaddr override":        db("postgres://apparule:x@apparule-db-apparule-website.d.aivencloud.com:1/apparule?sslmode=require&hostaddr=10.1.2.3"),
		"not a postgres url":       db("mysql://apparule:x@apparule-db-apparule-website.d.aivencloud.com/apparule"),
		"no database url":          db(""),
	}
	for name, mutate := range cases {
		env := productionEnv()
		mutate(env)
		_, err := productionFromEnv(env)
		if err == nil {
			t.Errorf("%s: accepted", name)
			continue
		}
		for _, secret := range []string{testReviewEmail, "apparule:x@", "x@"} {
			if strings.Contains(err.Error(), secret) {
				t.Errorf("%s: the refusal prints %q: %v", name, secret, err)
			}
		}
	}
}

// The sandbox and local guards still refuse production, so the production
// path is the only way in.
func TestSandboxGuardStillRefusesProduction(t *testing.T) {
	env := sandboxEnv()
	env["DATABASE_URL"] = productionEnv()["DATABASE_URL"]
	if _, err := fromEnv(env); err == nil {
		t.Fatal("the sandbox seed accepted the production database")
	}
}

// rowsByTable counts every public table, so a write anywhere shows.
func rowsByTable(t *testing.T, db *repository.DB) map[string]int {
	t.Helper()
	got := map[string]int{}
	err := db.AsSystem(context.Background(), func(tx pgx.Tx) error {
		rows, err := tx.Query(context.Background(), `SELECT tablename FROM pg_tables WHERE schemaname = 'public'`)
		if err != nil {
			return err
		}
		var names []string
		for rows.Next() {
			var n string
			if err := rows.Scan(&n); err != nil {
				return err
			}
			names = append(names, n)
		}
		rows.Close()
		for _, n := range names {
			var c int
			if err := tx.QueryRow(context.Background(), fmt.Sprintf(`SELECT count(*) FROM %q`, n)).Scan(&c); err != nil {
				return err
			}
			got[n] = c
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	return got
}

func nonEmpty(m map[string]int) []string {
	var out []string
	for k, v := range m {
		if v > 0 {
			out = append(out, k)
		}
	}
	sort.Strings(out)
	return out
}

// The production path writes the review account and its designer profile and
// nothing else: no other account, post, order, follow, chat, measurement,
// photograph or look. The account is the marked adult designer with no payout
// details, and it reads back as such.
func TestProductionPathWritesOnlyTheReviewAccount(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	before := rowsByTable(t, db)
	if plan, err := PlanReview(ctx, db, testReviewEmail); err != nil || plan.State != "create" {
		t.Fatalf("plan = %+v, %v", plan, err)
	}
	res, err := RunReviewProduction(ctx, db, testReviewEmail, nil)
	if err != nil {
		t.Fatal(err)
	}
	if res.Review == nil || !res.Review.Created || res.Review.Username != ReviewUsername || res.Review.Looks != 0 ||
		res.Review.Orders != 0 || res.Review.DesignerOrders != 0 || res.Review.Chats != 0 {
		t.Fatalf("review = %+v", res.Review)
	}
	if res.AccountsAfter != res.AccountsBefore+1 || res.PostsAfter != res.PostsBefore || res.OrdersAfter != res.OrdersBefore {
		t.Fatalf("counts = %+v", res)
	}
	after := rowsByTable(t, db)
	var changed []string
	for k, v := range after {
		if v != before[k] {
			changed = append(changed, fmt.Sprintf("%s %d->%d", k, before[k], v))
		}
	}
	sort.Strings(changed)
	want := []string{"account 0->1", "customer 0->1", "designer_profile 0->1", "workspace 0->1", "workspace_member 0->1"}
	if !reflect.DeepEqual(changed, want) {
		t.Fatalf("tables written = %v, want %v", changed, want)
	}
	id, seedSet, staff, linked, payouts, band := reviewRow(t, db)
	if id == "" || seedSet != nil || staff || linked || payouts || band == nil || *band != "18_plus" {
		t.Fatalf("review account: seed_set=%v staff=%v linked=%v payouts=%v band=%v", seedSet, staff, linked, payouts, band)
	}
	rb, err := CheckReviewProduction(ctx, db, testReviewEmail)
	if err != nil || len(rb.Problems) > 0 || rb.Username != ReviewUsername || !rb.Marked || !rb.Designer || !rb.Adult || rb.PayoutDetails || rb.ReviewAccounts != 1 {
		t.Fatalf("read back = %+v, %v", rb, err)
	}
	if plan, err := PlanReview(ctx, db, testReviewEmail); err != nil || plan.State != "present" {
		t.Fatalf("plan after = %+v, %v", plan, err)
	}
}

// A rerun writes nothing: the same account, the same rows in every table.
func TestProductionPathIsIdempotent(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	first, err := RunReviewProduction(ctx, db, testReviewEmail, nil)
	if err != nil || !first.Review.Created {
		t.Fatalf("first = %+v, %v", first, err)
	}
	idFirst, _, _, _, _, _ := reviewRow(t, db)
	rows := rowsByTable(t, db)
	second, err := RunReviewProduction(ctx, db, testReviewEmail, nil)
	if err != nil {
		t.Fatal(err)
	}
	if second.Review.Created || second.AccountsAfter != second.AccountsBefore {
		t.Fatalf("second = %+v", second)
	}
	if idSecond, _, _, _, _, _ := reviewRow(t, db); idSecond != idFirst {
		t.Fatalf("account id changed: %s -> %s", idFirst, idSecond)
	}
	if again := rowsByTable(t, db); !reflect.DeepEqual(again, rows) {
		t.Fatalf("rerun changed the rows: %v -> %v", rows, again)
	}
}

// The safety checks of the seed hold: an account that is not the review
// account holding the address or the username, or a review account at another
// address, stops the run with nothing written, and no refusal prints the address.
func TestProductionPathRefusesWhatItDidNotMake(t *testing.T) {
	ctx := context.Background()
	for name, setup := range map[string]func(*testing.T, *repository.DB){
		"another account holds the address": func(t *testing.T, db *repository.DB) {
			insertAccount(t, db, testReviewEmail, "someone.else")
		},
		"another account holds the username": func(t *testing.T, db *repository.DB) {
			insertAccount(t, db, "someone@cuesoft.io", ReviewUsername)
		},
		"the review account has another address": func(t *testing.T, db *repository.DB) {
			if _, err := RunReviewProduction(ctx, db, "other-review@cuesoft.io", nil); err != nil {
				t.Fatal(err)
			}
		},
	} {
		t.Run(name, func(t *testing.T) {
			db := testDB(t)
			setup(t, db)
			rows := rowsByTable(t, db)
			plan, err := PlanReview(ctx, db, testReviewEmail)
			if err != nil || plan.State != "blocked" || len(plan.Blockers) == 0 {
				t.Fatalf("plan = %+v, %v", plan, err)
			}
			_, err = RunReviewProduction(ctx, db, testReviewEmail, nil)
			if err == nil {
				t.Fatal("the run went on")
			}
			for _, secret := range []string{testReviewEmail, "other-review@cuesoft.io", "someone@cuesoft.io"} {
				if strings.Contains(err.Error(), secret) || strings.Contains(strings.Join(plan.Blockers, " "), secret) {
					t.Fatalf("a refusal prints an address: %v %v", err, plan.Blockers)
				}
			}
			if after := rowsByTable(t, db); !reflect.DeepEqual(after, rows) {
				t.Fatalf("the refused run wrote: %v -> %v", rows, after)
			}
			if n := count(t, db, `SELECT count(*) FROM account WHERE lower(email) = lower($1) AND review_account`, testReviewEmail); n != 0 {
				t.Fatalf("%d marked accounts at the address", n)
			}
		})
	}
}

func insertAccount(t *testing.T, db *repository.DB, email, username string) {
	t.Helper()
	err := db.AsSystem(context.Background(), func(tx pgx.Tx) error {
		_, err := repository.CreateAccount(context.Background(), tx, repository.NewAccount{Email: email, Username: username, DisplayName: "Someone"})
		return err
	})
	if err != nil {
		t.Fatal(err)
	}
}
