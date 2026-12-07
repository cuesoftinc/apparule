package localseed

import (
	"context"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

const testReviewEmail = "appreview@cuesoft.io"

// REVIEW_SIGNIN_EMAIL reaches the seed normalized, and an address the API would
// refuse, or one on the seed's own domain, stops it.
func TestFromEnvReadsTheReviewAddress(t *testing.T) {
	for name, env := range map[string]map[string]string{"local": localEnv(), "sandbox": sandboxEnv()} {
		env["REVIEW_SIGNIN_EMAIL"] = "  AppReview@Cuesoft.IO "
		cfg, err := fromEnv(env)
		if err != nil || cfg.ReviewEmail != testReviewEmail {
			t.Fatalf("%s: %+v, %v", name, cfg, err)
		}
		delete(env, "REVIEW_SIGNIN_EMAIL")
		if cfg, err := fromEnv(env); err != nil || cfg.ReviewEmail != "" {
			t.Fatalf("%s without the setting: %+v, %v", name, cfg, err)
		}
		for _, bad := range []string{"appreview", "Review <appreview@cuesoft.io>", "review@apparule.test"} {
			env["REVIEW_SIGNIN_EMAIL"] = bad
			if _, err := fromEnv(env); err == nil {
				t.Errorf("%s: %q accepted", name, bad)
			}
		}
	}
}

func reviewRow(t *testing.T, db *repository.DB) (id string, seedSet *string, staff, linked, designer bool, band *string) {
	t.Helper()
	err := db.AsSystem(context.Background(), func(tx pgx.Tx) error {
		return tx.QueryRow(context.Background(), `SELECT a.id::text, a.seed_set, a.is_staff, a.google_sub IS NOT NULL OR a.apple_sub IS NOT NULL,
			EXISTS (SELECT 1 FROM designer_profile d WHERE d.account_id = a.id), a.age_band
			FROM account a WHERE a.review_account AND a.email = $1`, testReviewEmail).Scan(&id, &seedSet, &staff, &linked, &designer, &band)
	})
	if err != nil {
		t.Fatal(err)
	}
	return
}

// A sandbox load with the review address makes exactly one review account, a
// plain adult shopper that can sign in, with a world every review screen reads
// back; a rerun writes nothing new, every order is finished so the account can
// be deleted, and a removal takes it with the seed.
func TestSandboxLoadMakesOneReviewAccountWithAWorkingWorld(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	store := newStore()
	spec, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	if plan, err := PlanReview(ctx, db, testReviewEmail); err != nil || plan.State != "create" {
		t.Fatalf("plan before = %+v, %v", plan, err)
	}
	o := sandboxOptions(writeImages(t, spec))
	o.ReviewEmail = testReviewEmail
	first, err := Run(ctx, db, store, o)
	if err != nil {
		t.Fatal(err)
	}
	if first.Review == nil || !first.Review.Created || first.Review.Orders != 2 || first.Review.Chats != 2 {
		t.Fatalf("review seed = %+v", first.Review)
	}
	if n := count(t, db, `SELECT count(*) FROM account WHERE review_account`); n != 1 {
		t.Fatalf("%d review accounts", n)
	}
	id, seedSet, staff, linked, designer, band := reviewRow(t, db)
	if seedSet != nil || staff || linked || designer || band == nil || *band != "18_plus" {
		t.Fatalf("review account: seed_set=%v staff=%v linked=%v designer=%v band=%v", seedSet, staff, linked, designer, band)
	}
	var state repository.SessionState
	var busy bool
	if err := db.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		if state, err = repository.GetSessionState(ctx, tx, id); err != nil {
			return err
		}
		busy, err = repository.ActiveMoney(ctx, tx, id)
		return err
	}); err != nil {
		t.Fatal(err)
	}
	if state.Suspended || busy {
		t.Fatalf("review account suspended=%v, orders in flight=%v", state.Suspended, busy)
	}
	rb, err := CheckReviewReadBack(ctx, db, store, testReviewEmail)
	if err != nil {
		t.Fatal(err)
	}
	if len(rb.Problems) > 0 || rb.Following != len(walkerFollows) || rb.Saved != len(walkerSaves) || rb.Reposts != len(reviewReposts) ||
		rb.Sessions != 1 || rb.Orders != 2 || rb.ThreadMessages != 3 || rb.Inbox != len(reviewChats)+2 {
		t.Fatalf("read back = %+v", rb)
	}
	if plan, err := PlanReview(ctx, db, testReviewEmail); err != nil || plan.State != "present" {
		t.Fatalf("plan after = %+v, %v", plan, err)
	}

	second, err := Run(ctx, db, store, o)
	if err != nil {
		t.Fatal(err)
	}
	if second.Review.Created || second.Created.Orders != 0 || second.Created.Conversations != 0 || second.Created.ChatMessages != 0 {
		t.Fatalf("a rerun wrote again: review %+v, created %+v", second.Review, second.Created)
	}
	if n := count(t, db, `SELECT count(*) FROM request WHERE customer_account_id = $1`, id); n != 2 {
		t.Fatalf("%d review orders after a rerun", n)
	}

	removed, err := Remove(ctx, db, store, RemoveOptions{})
	if err != nil {
		t.Fatal(err)
	}
	if n := count(t, db, `SELECT count(*) FROM account WHERE review_account OR email = $1`, testReviewEmail); n != 0 || removed.Accounts != len(spec.Accounts)+2 {
		t.Fatalf("after removal: %d review accounts, %d accounts removed", n, removed.Accounts)
	}
}

// An address an account the seed did not make already holds is never taken
// over: the load stops, writes nothing, and the plan names it.
func TestReviewSeedNeverTakesOverAnAccount(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	spec, _ := Load()
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		_, err := repository.CreateAccount(ctx, tx, repository.NewAccount{GoogleSub: "g-owner", Email: testReviewEmail, Username: "someone", DisplayName: "Someone"})
		return err
	}); err != nil {
		t.Fatal(err)
	}
	o := sandboxOptions(writeImages(t, spec))
	o.ReviewEmail = testReviewEmail
	if _, err := Run(ctx, db, newStore(), o); err == nil || !strings.Contains(err.Error(), "did not make") {
		t.Fatalf("load = %v, want it stopped", err)
	}
	if n := count(t, db, `SELECT count(*) FROM account WHERE seed_set IS NOT NULL OR review_account`); n != 0 {
		t.Fatalf("the stopped load wrote %d accounts", n)
	}
	if plan, err := PlanReview(ctx, db, testReviewEmail); err != nil || plan.State != "blocked" || len(plan.Blockers) != 1 {
		t.Fatalf("plan = %+v, %v", plan, err)
	}
}

// On the local stack the review account keeps its own world: a rerun that
// detects the accounts a phone signed in with never makes it a walker.
func TestLocalLoadKeepsTheReviewAccountOutOfTheWalkers(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	spec, _ := Load()
	o := options(writeImages(t, spec), true)
	o.ReviewEmail = testReviewEmail
	for i := 0; i < 2; i++ {
		res, err := Run(ctx, db, newStore(), o)
		if err != nil {
			t.Fatal(err)
		}
		for _, w := range res.Walkers {
			if w == ReviewUsername {
				t.Fatalf("run %d made the review account a walker", i+1)
			}
		}
	}
	id, _, _, _, _, _ := reviewRow(t, db)
	if n := count(t, db, `SELECT count(*) FROM request WHERE customer_account_id = $1`, id); n != 2 {
		t.Fatalf("%d review orders, want its own 2", n)
	}
}
