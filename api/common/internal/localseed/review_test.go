package localseed

import (
	"bytes"
	"context"
	"image"
	"image/jpeg"
	"os"
	"path/filepath"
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

// withReviewLooks writes the photographs of the review account's looks (worn-it
// posts, which writeImages leaves out) into an images folder.
func withReviewLooks(t *testing.T, dir string) string {
	t.Helper()
	for _, l := range reviewLooks {
		img := image.NewRGBA(image.Rect(0, 0, 30, 40))
		var buf bytes.Buffer
		if err := jpeg.Encode(&buf, img, nil); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(dir, postFile(l.Photo)), buf.Bytes(), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	return dir
}

func reviewRow(t *testing.T, db *repository.DB) (id string, seedSet *string, staff, linked, payouts bool, band *string) {
	t.Helper()
	err := db.AsSystem(context.Background(), func(tx pgx.Tx) error {
		return tx.QueryRow(context.Background(), `SELECT a.id::text, a.seed_set, a.is_staff, a.google_sub IS NOT NULL OR a.apple_sub IS NOT NULL,
			EXISTS (SELECT 1 FROM designer_profile d WHERE d.account_id = a.id
				AND (d.kyc_state <> 'none' OR d.recipient_code IS NOT NULL OR d.payout_attempt_id IS NOT NULL)), a.age_band
			FROM account a WHERE a.review_account AND a.email = $1`, testReviewEmail).Scan(&id, &seedSet, &staff, &linked, &payouts, &band)
	})
	if err != nil {
		t.Fatal(err)
	}
	return
}

// A sandbox load with the review address makes exactly one review account, an
// adult designer that can sign in, with a world on both sides that every review
// screen reads back; it holds no payout details and was never paid. A rerun
// writes nothing new, every order is finished so the account can be deleted,
// and a removal for that address takes it, its photographs and its looks.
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
	o := sandboxOptions(withReviewLooks(t, writeImages(t, spec)))
	o.ReviewEmail = testReviewEmail
	first, err := Run(ctx, db, store, o)
	if err != nil {
		t.Fatal(err)
	}
	if first.Review == nil || !first.Review.Created || first.Review.Looks != 2 || first.Review.Orders != 2 ||
		first.Review.DesignerOrders != 2 || first.Review.Chats != 2 {
		t.Fatalf("review seed = %+v", first.Review)
	}
	if n := count(t, db, `SELECT count(*) FROM account WHERE review_account`); n != 1 {
		t.Fatalf("%d review accounts", n)
	}
	id, seedSet, staff, linked, payouts, band := reviewRow(t, db)
	if seedSet != nil || staff || linked || payouts || band == nil || *band != "18_plus" {
		t.Fatalf("review account: seed_set=%v staff=%v linked=%v payouts=%v band=%v", seedSet, staff, linked, payouts, band)
	}
	if n := count(t, db, `SELECT count(*) FROM payout p JOIN designer_profile d ON d.id = p.designer_id WHERE d.account_id = $1`, id); n != 0 {
		t.Fatalf("the review account was paid out %d times", n)
	}
	if n := count(t, db, `SELECT count(*) FROM request WHERE designer_account_id = $1 AND status IN ('declined', 'cancelled')`, id); n != 2 {
		t.Fatalf("%d finished requests to the review account", n)
	}
	if n := count(t, db, `SELECT count(*) FROM payment WHERE request_id IN (SELECT id FROM request WHERE designer_account_id = $1)`, id); n != 0 {
		t.Fatalf("money moved on %d requests to the review account", n)
	}
	captured := count(t, db, `SELECT count(*) FROM capture_asset a JOIN measurement_session s ON s.id = a.session_id
		JOIN customer c ON c.id = s.customer_id WHERE c.account_id = $1 AND a.stage = 'confirmed' AND a.accepted
		AND a.retention_until > now() AND s.status = 'complete' AND s.saved_at IS NOT NULL AND s.method = $2`, id, reviewCaptureMethod)
	if captured != 2 {
		t.Fatalf("%d saved capture photographs", captured)
	}
	for pose, data := range reviewCapturePhotos {
		if got := store.objects["apparule/test/media/seed/review/capture-"+pose+".jpg"]; !bytes.Equal(got, data) {
			t.Fatalf("the %s capture photograph is not stored", pose)
		}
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
		rb.Sessions != 2 || rb.Captures != 1 || rb.Orders != 2 || rb.ThreadMessages != 3 || rb.Inbox != len(reviewChats)+2+2 ||
		rb.Looks != len(reviewLooks) || rb.DesignerOrders != 2 || rb.DesignerThreadMessages != 2 {
		t.Fatalf("read back = %+v", rb)
	}
	if plan, err := PlanReview(ctx, db, testReviewEmail); err != nil || plan.State != "present" {
		t.Fatalf("plan after = %+v, %v", plan, err)
	}

	second, err := Run(ctx, db, store, o)
	if err != nil {
		t.Fatal(err)
	}
	if second.Review.Created || second.Created.Orders != 0 || second.Created.Conversations != 0 || second.Created.ChatMessages != 0 ||
		second.Created.Posts != 0 || second.Created.Sessions != 0 || second.Created.Designers != 0 {
		t.Fatalf("a rerun wrote again: review %+v, created %+v", second.Review, second.Created)
	}
	if n := count(t, db, `SELECT count(*) FROM request WHERE customer_account_id = $1 OR designer_account_id = $1`, id); n != 4 {
		t.Fatalf("%d review orders after a rerun", n)
	}

	removed, err := Remove(ctx, db, store, RemoveOptions{ReviewEmail: testReviewEmail})
	if err != nil {
		t.Fatal(err)
	}
	if n := count(t, db, `SELECT count(*) FROM account WHERE review_account OR email = $1`, testReviewEmail); n != 0 || removed.Accounts != len(spec.Accounts)+2 {
		t.Fatalf("after removal: %d review accounts, %d accounts removed", n, removed.Accounts)
	}
	for k := range store.objects {
		if strings.Contains(k, "/media/seed/review/") || strings.Contains(k, seedID("post", reviewLooks[0].Key)) {
			t.Fatalf("%s is left after the removal", k)
		}
	}
}

// A removal takes the review account only at the address it was made for: a
// marked account at another address stays, with its photographs, and so does
// the seed it has orders with, since those cannot go without it.
func TestRemoveTakesTheReviewAccountOnlyAtItsAddress(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	store := newStore()
	spec, _ := Load()
	o := sandboxOptions(withReviewLooks(t, writeImages(t, spec)))
	o.ReviewEmail = testReviewEmail
	if _, err := Run(ctx, db, store, o); err != nil {
		t.Fatal(err)
	}
	for _, other := range []string{"", "someone.else@cuesoft.io"} {
		_, err := Remove(ctx, db, store, RemoveOptions{ReviewEmail: other})
		if err == nil || !strings.Contains(err.Error(), "nothing was deleted") {
			t.Fatalf("removal for %q = %v, want it refused", other, err)
		}
		if n := count(t, db, `SELECT count(*) FROM account WHERE review_account AND email = $1`, testReviewEmail); n != 1 {
			t.Fatalf("removal for %q took the review account", other)
		}
		if _, ok := store.objects["apparule/test/media/seed/review/capture-front.jpg"]; !ok {
			t.Fatalf("removal for %q deleted the review account's photographs", other)
		}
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
	o := options(withReviewLooks(t, writeImages(t, spec)), true)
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

// A removal that leaves a review account in place (marked, at another address)
// leaves its photographs too, and the account; the seed itself goes.
func TestRemoveLeavesAReviewAccountItDoesNotTake(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	store := newStore()
	spec, _ := Load()
	if _, err := Run(ctx, db, store, sandboxOptions(writeImages(t, spec))); err != nil {
		t.Fatal(err)
	}
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		id, err := repository.CreateAccount(ctx, tx, repository.NewAccount{Email: "elsewhere@cuesoft.io", Username: "elsewhere", DisplayName: "Elsewhere"})
		if err != nil {
			return err
		}
		return repository.MarkReviewAccount(ctx, tx, id)
	}); err != nil {
		t.Fatal(err)
	}
	r := &run{prefix: store.Prefix()}
	key := r.reviewCaptureObject("front")
	store.objects[key] = []byte("kept")
	if _, err := Remove(ctx, db, store, RemoveOptions{ReviewEmail: testReviewEmail}); err != nil {
		t.Fatal(err)
	}
	if n := count(t, db, `SELECT count(*) FROM account WHERE review_account AND email = 'elsewhere@cuesoft.io'`); n != 1 {
		t.Fatal("the removal took a review account at another address")
	}
	if n := count(t, db, `SELECT count(*) FROM account WHERE seed_set IS NOT NULL`); n != 0 {
		t.Fatalf("%d seed accounts left", n)
	}
	if string(store.objects[key]) != "kept" {
		t.Fatal("the removal deleted the photographs of a review account it left")
	}
}

// The read-back names a review account that is not a designer, and every
// screen of both sides that would show empty.
func TestReviewReadBackNamesAnEmptyOrShopperOnlyAccount(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		id, err := repository.CreateAccount(ctx, tx, repository.NewAccount{Email: testReviewEmail, Username: ReviewUsername, DisplayName: reviewDisplay})
		if err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE account SET age_band = '18_plus' WHERE id = $1`, id); err != nil {
			return err
		}
		return repository.MarkReviewAccount(ctx, tx, id)
	}); err != nil {
		t.Fatal(err)
	}
	rb, err := CheckReviewReadBack(ctx, db, newStore(), testReviewEmail)
	if err != nil {
		t.Fatal(err)
	}
	all := strings.Join(rb.Problems, "; ")
	for _, want := range []string{"designer=false", "no saved photo capture", "its own looks is empty", "requests to it as a designer is empty", "orders is empty"} {
		if !strings.Contains(all, want) {
			t.Errorf("read-back problems %q do not name %q", all, want)
		}
	}
}

// The read-back names the one thing wrong with the account at the review
// address: unmarked (which the fixed code cannot open) or under 18, and names
// nothing for the marked adult designer.
func TestReviewReadBackNamesAnUnmarkedOrUnderageAccount(t *testing.T) {
	for _, c := range []struct {
		name   string
		mark   bool
		band   string
		want   string
		wantOK bool
	}{
		{"unmarked", false, repository.AgeBand18Plus, "review=false designer=true minor=false", false},
		{"under 18", true, repository.AgeBand13to17, "review=true designer=true minor=true", false},
		{"marked adult designer", true, repository.AgeBand18Plus, "", true},
	} {
		t.Run(c.name, func(t *testing.T) {
			db := testDB(t)
			ctx := context.Background()
			if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
				id, err := repository.CreateAccount(ctx, tx, repository.NewAccount{Email: testReviewEmail, Username: ReviewUsername, DisplayName: reviewDisplay})
				if err != nil {
					return err
				}
				if _, err := tx.Exec(ctx, `UPDATE account SET age_band = $2 WHERE id = $1`, id, c.band); err != nil {
					return err
				}
				if _, err := repository.EnableDesigner(ctx, tx, id, reviewDisplay, reviewBio); err != nil {
					return err
				}
				if c.mark {
					return repository.MarkReviewAccount(ctx, tx, id)
				}
				return nil
			}); err != nil {
				t.Fatal(err)
			}
			rb, err := CheckReviewReadBack(ctx, db, newStore(), testReviewEmail)
			if err != nil {
				t.Fatal(err)
			}
			all := strings.Join(rb.Problems, "; ")
			named := strings.Contains(all, "the review account reads as")
			if c.wantOK && named {
				t.Fatalf("a marked adult designer is named: %q", all)
			}
			if !c.wantOK && !strings.Contains(all, "reads as "+c.want+";") {
				t.Fatalf("read-back problems %q do not name %q", all, c.want)
			}
		})
	}
}
