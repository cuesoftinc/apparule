package service_test

import (
	"context"
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
	"github.com/cuesoftinc/apparule/api/common/internal/sweep"
)

// adult answers the age question with 18 and over: only they can grant model training.
func adult(t *testing.T, e *env, p *service.Principal) *service.Principal {
	t.Helper()
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET age_band = '18_plus' WHERE id = $1`, p.AccountID)
		return err
	})
	return e.refresh(t, p)
}

func setTraining(t *testing.T, e *env, p *service.Principal, on bool) {
	t.Helper()
	if _, err := e.s.UpdateMe(context.Background(), p, service.MePatch{PrivacyPrefs: &map[string]bool{"model_training": on}}); err != nil {
		t.Fatal(err)
	}
}

func trainingOf(t *testing.T, e *env, p *service.Principal) bool {
	t.Helper()
	a, err := e.s.Me(context.Background(), p)
	if err != nil {
		t.Fatal(err)
	}
	return a.PrivacyPrefs.ModelTraining
}

// Model training is off until granted; each change is a new record and the
// latest decision wins.
func TestModelTrainingConsentIsOffByDefaultAndTheLatestRecordWins(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	kiki := adult(t, e.env, e.signIn(t, "uid-kiki", "kiki@example.com"))
	if trainingOf(t, e.env, kiki) {
		t.Fatal("model training must be off before any record")
	}
	setTraining(t, e.env, kiki, true)
	if !trainingOf(t, e.env, kiki) {
		t.Fatal("a grant must turn it on")
	}
	setTraining(t, e.env, kiki, true) // the same answer adds no record
	setTraining(t, e.env, kiki, false)
	if trainingOf(t, e.env, kiki) {
		t.Fatal("a withdrawal must turn it off")
	}
	if n := e.one(t, `SELECT count(*) FROM consent_record WHERE account_id = $1 AND document = 'model_training'`, kiki.AccountID); n != 2 {
		t.Fatalf("%d model_training records, want a grant and a withdrawal", n)
	}
	// The document is also set through POST /consent, and only it can be withdrawn.
	if _, err := e.s.RecordConsentDecision(ctx, kiki, "model_training", "1", true); err != nil {
		t.Fatal(err)
	}
	if !trainingOf(t, e.env, kiki) {
		t.Fatal("a grant through /consent must turn it on")
	}
	if _, err := e.s.RecordConsentDecision(ctx, kiki, "tos", "1", false); code(err) != "validation_failed" {
		t.Fatalf("withdrawing the terms: %v", err)
	}
}

// A capture saved by a consenting person is copied to the training set past
// the 30-day deletion; a withdrawal removes it within the next daily run, and
// a person who never consented has no copy.
func TestTrainingSetKeepsConsentedCapturesUntilWithdrawn(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	kiki := adult(t, e.env, e.signIn(t, "uid-kiki", "kiki@example.com"))
	setTraining(t, e.env, kiki, true)
	id := pendingSave(t, e.env, kiki)
	if _, err := e.s.SaveSession(ctx, kiki, id); err != nil {
		t.Fatal(err)
	}
	if n := e.objectsUnder("/training/"); n != 2 {
		t.Fatalf("%d training copies, want front and side", n)
	}
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE capture_asset SET retention_until = now() - interval '1 day'`)
		return err
	})
	sw := &sweep.Sweeper{DB: e.db, Store: e.store, Services: e.s, Now: time.Now}
	if err := sw.Retention(ctx); err != nil {
		t.Fatal(err)
	}
	if n := e.objectsUnder("/captures/"); n != 0 {
		t.Fatalf("%d capture images past 30 days", n)
	}
	if n := e.objectsUnder("/training/"); n != 2 {
		t.Fatalf("%d training copies after the 30-day deletion, want them kept", n)
	}
	setTraining(t, e.env, kiki, false)
	if err := sw.Retention(ctx); err != nil {
		t.Fatal(err)
	}
	if n := e.objectsUnder("/training/"); n != 0 {
		t.Fatalf("%d training copies after the withdrawal run", n)
	}
	if n := e.one(t, `SELECT count(*) FROM training_item`); n != 0 {
		t.Fatalf("%d training rows after the withdrawal run", n)
	}

	lola := adult(t, e.env, e.signIn(t, "uid-lola", "lola@example.com"))
	other := pendingSave(t, e.env, lola)
	if _, err := e.s.SaveSession(ctx, lola, other); err != nil {
		t.Fatal(err)
	}
	if n := e.objectsUnder("/training/"); n != 0 {
		t.Fatalf("%d training copies of a person who never consented", n)
	}
}

// shareSession points a saved-capture session at a client entry of the tailor's
// book: a shared entry names the client's account, a manual one names no one.
func shareSession(t *testing.T, e *env, tailor *service.Principal, sessionID string, clientAccount *string) string {
	t.Helper()
	var client string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		origin := "manual"
		if clientAccount != nil {
			origin = "shared"
		}
		if err := tx.QueryRow(ctx, `INSERT INTO customer (workspace_id, kind, display_name, origin, source_account_id)
			VALUES ($1, 'client', 'Client', $2, $3)
			ON CONFLICT (workspace_id, source_account_id) WHERE source_account_id IS NOT NULL DO UPDATE SET updated_at = now()
			RETURNING id`, tailor.WorkspaceID, origin, clientAccount).Scan(&client); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, `UPDATE measurement_session SET customer_id = $2 WHERE id = $1`, sessionID, client)
		return err
	})
	return client
}

// A tailor's consent does not cover a client's photos: the copy follows the
// person in them, so a client with no consenting account is never copied and a
// consenting client's copy is filed under the client.
func TestTrainingCopyFollowsTheSessionSubjectNotTheCaller(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	tailor := adult(t, e.env, e.signIn(t, "uid-tailor", "tailor@example.com"))
	setTraining(t, e.env, tailor, true)
	client := adult(t, e.env, e.signIn(t, "uid-client", "client@example.com"))

	manual := pendingSave(t, e.env, tailor)
	shareSession(t, e.env, tailor, manual, nil)
	if _, err := e.s.SaveSession(ctx, tailor, manual); err != nil {
		t.Fatal(err)
	}
	if n := e.objectsUnder("/training/"); n != 0 {
		t.Fatalf("%d training copies of a client with no account, on the tailor's consent", n)
	}

	unconsenting := pendingSave(t, e.env, tailor)
	shareSession(t, e.env, tailor, unconsenting, &client.AccountID)
	if _, err := e.s.SaveSession(ctx, tailor, unconsenting); err != nil {
		t.Fatal(err)
	}
	if n := e.objectsUnder("/training/"); n != 0 {
		t.Fatalf("%d training copies of a client who never consented, on the tailor's consent", n)
	}

	setTraining(t, e.env, client, true)
	consenting := pendingSave(t, e.env, tailor)
	shareSession(t, e.env, tailor, consenting, &client.AccountID)
	if _, err := e.s.SaveSession(ctx, tailor, consenting); err != nil {
		t.Fatal(err)
	}
	if n := e.one(t, `SELECT count(*) FROM training_item WHERE account_id = $1`, client.AccountID); n != 2 {
		t.Fatalf("%d training rows under the client, want 2", n)
	}
	if n := e.one(t, `SELECT count(*) FROM training_item WHERE account_id = $1`, tailor.AccountID); n != 0 {
		t.Fatalf("%d training rows under the tailor", n)
	}
	// The client's withdrawal reaches the copy made on their account.
	setTraining(t, e.env, client, false)
	sw := &sweep.Sweeper{DB: e.db, Store: e.store, Services: e.s, Now: time.Now}
	if err := sw.Retention(ctx); err != nil {
		t.Fatal(err)
	}
	if n := e.objectsUnder("/training/"); n != 0 {
		t.Fatalf("%d training copies after the client withdrew", n)
	}
}

// Deleting a session or a client entry removes its copies from the set.
func TestDeletingASessionOrAClientRemovesItsTrainingCopies(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	kiki := adult(t, e.env, e.signIn(t, "uid-kiki", "kiki@example.com"))
	setTraining(t, e.env, kiki, true)
	id := pendingSave(t, e.env, kiki)
	if _, err := e.s.SaveSession(ctx, kiki, id); err != nil {
		t.Fatal(err)
	}
	if n := e.objectsUnder("/training/"); n != 2 {
		t.Fatalf("%d training copies, want 2", n)
	}
	if err := e.s.DeleteSession(ctx, kiki, id); err != nil {
		t.Fatal(err)
	}
	if n := e.objectsUnder("/training/"); n != 0 {
		t.Fatalf("%d training objects left after the session was deleted", n)
	}
	if n := e.one(t, `SELECT count(*) FROM training_item`); n != 0 {
		t.Fatalf("%d training rows left after the session was deleted", n)
	}

	// A client entry of the account's own book, deleted with its sessions.
	tailor := adult(t, e.env, e.signIn(t, "uid-tailor", "tailor@example.com"))
	if _, err := enableAdultDesigner(e.s, ctx, tailor, "Tailor", ""); err != nil {
		t.Fatal(err)
	}
	client := adult(t, e.env, e.signIn(t, "uid-client", "client@example.com"))
	setTraining(t, e.env, client, true)
	sid := pendingSave(t, e.env, tailor)
	entry := shareSession(t, e.env, tailor, sid, &client.AccountID)
	if _, err := e.s.SaveSession(ctx, tailor, sid); err != nil {
		t.Fatal(err)
	}
	if n := e.objectsUnder("/training/"); n != 2 {
		t.Fatalf("%d training copies of the client, want 2", n)
	}
	tailor = e.refresh(t, tailor)
	if err := e.s.DeleteClient(ctx, tailor, entry); err != nil {
		t.Fatal(err)
	}
	if n := e.objectsUnder("/training/"); n != 0 {
		t.Fatalf("%d training objects left after the client was deleted", n)
	}
	if n := e.one(t, `SELECT count(*) FROM training_item`); n != 0 {
		t.Fatalf("%d training rows left after the client was deleted", n)
	}
}

// A minor, or an account that has not answered, cannot grant it, and a grant
// recorded before the age band was settled never puts a copy in the set.
func TestMinorsAreNeverInTheTrainingSet(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	teen := e.signIn(t, "uid-teen", "teen@example.com")
	for _, band := range []string{"", "13_17"} {
		if band != "" {
			e.system(t, func(ctx context.Context, tx pgx.Tx) error {
				_, err := tx.Exec(ctx, `UPDATE account SET age_band = $2 WHERE id = $1`, teen.AccountID, band)
				return err
			})
			teen = e.refresh(t, teen)
		}
		_, err := e.s.UpdateMe(ctx, teen, service.MePatch{PrivacyPrefs: &map[string]bool{"model_training": true}})
		if code(err) != "forbidden" || reasonOf(err) != "minor_not_eligible" {
			t.Fatalf("band %q grant through the account: %v", band, err)
		}
		if _, err := e.s.RecordConsentDecision(ctx, teen, "model_training", "1", true); code(err) != "forbidden" || reasonOf(err) != "minor_not_eligible" {
			t.Fatalf("band %q grant through /consent: %v", band, err)
		}
	}
	// A minor can still withdraw, and an old grant counts for nothing.
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO consent_record (account_id, document, version, granted) VALUES ($1, 'model_training', '1', true)`, teen.AccountID)
		return err
	})
	id := pendingSave(t, e.env, teen)
	if _, err := e.s.SaveSession(ctx, teen, id); err != nil {
		t.Fatal(err)
	}
	if n := e.objectsUnder("/training/"); n != 0 {
		t.Fatalf("%d training copies of a minor", n)
	}
}

// copyHook runs a function as a training copy starts, to land a withdrawal mid-copy.
type copyHook struct {
	storage.Store
	onTraining func()
}

func (h copyHook) Copy(ctx context.Context, src, dst string) error {
	if strings.Contains(dst, "/training/") && h.onTraining != nil {
		h.onTraining()
	}
	return h.Store.Copy(ctx, src, dst)
}

// A withdrawal that lands while the training copy runs leaves no object behind.
func TestWithdrawalDuringTheTrainingCopyLeavesNothing(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	kiki := adult(t, e.env, e.signIn(t, "uid-kiki", "kiki@example.com"))
	setTraining(t, e.env, kiki, true)
	id := pendingSave(t, e.env, kiki)
	e.s.Store = copyHook{Store: e.store, onTraining: func() { setTraining(t, e.env, kiki, false) }}
	if _, err := e.s.SaveSession(ctx, kiki, id); err != nil {
		t.Fatal(err)
	}
	if n := e.objectsUnder("/training/"); n != 0 {
		t.Fatalf("%d training objects after a withdrawal during the copy", n)
	}
	if n := e.one(t, `SELECT count(*) FROM training_item`); n != 0 {
		t.Fatalf("%d training rows after a withdrawal during the copy", n)
	}
}

// reasonOf is the details.reason a forbidden error carries.
func reasonOf(err error) string {
	var se *service.Error
	if !errors.As(err, &se) {
		return ""
	}
	r, _ := se.Details["reason"].(string)
	return r
}

// Each grant and each withdrawal is a new record in the order made, and the
// consent history shows the latest.
func TestEachTrainingChoiceIsANewRecordInOrder(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	kiki := adult(t, e.env, e.signIn(t, "uid-kiki", "kiki@example.com"))
	if n := e.one(t, `SELECT count(*) FROM consent_record WHERE account_id = $1 AND document = 'model_training'`, kiki.AccountID); n != 0 {
		t.Fatalf("%d model_training records before any choice", n)
	}
	for _, on := range []bool{true, false, true, false} {
		setTraining(t, e.env, kiki, on)
	}
	if got := e.text(t, `SELECT string_agg(granted::text, ',' ORDER BY seq) FROM consent_record WHERE account_id = $1 AND document = 'model_training'`, kiki.AccountID); got != "true,false,true,false" {
		t.Fatalf("records in order: %s", got)
	}
	a, err := e.s.Me(ctx, kiki)
	if err != nil {
		t.Fatal(err)
	}
	for _, c := range a.Consent {
		if c.Document == "model_training" && c.Granted {
			t.Fatalf("the history shows a grant after a withdrawal: %+v", c)
		}
	}
}

// Only a person whose latest model_training record is a grant stays in the
// training set: the retention run drops every other row, whatever put it there.
func TestTrainingSetKeepsOnlyRowsOfAccountsWithAGrant(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	granted := adult(t, e.env, e.signIn(t, "uid-granted", "granted@example.com"))
	withdrawn := adult(t, e.env, e.signIn(t, "uid-withdrawn", "withdrawn@example.com"))
	never := adult(t, e.env, e.signIn(t, "uid-never", "never@example.com"))
	teen := e.signIn(t, "uid-teen", "teen@example.com")
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET age_band = '13_17' WHERE id = $1`, teen.AccountID)
		return err
	})
	setTraining(t, e.env, granted, true)
	setTraining(t, e.env, withdrawn, true)
	setTraining(t, e.env, withdrawn, false)
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO consent_record (account_id, document, version, granted) VALUES ($1, 'model_training', '1', true)`, teen.AccountID)
		return err
	})
	for i, p := range []*service.Principal{granted, withdrawn, never, teen} {
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			_, err := tx.Exec(ctx, `INSERT INTO training_item (account_id, session_id, pose, object_key) VALUES ($1, gen_random_uuid(), 'front', $2)`,
				p.AccountID, "apparule/test/training/row-"+string(rune('a'+i))+".jpg")
			return err
		})
	}
	sw := &sweep.Sweeper{DB: e.db, Store: e.store, Services: e.s, Now: time.Now}
	if err := sw.Retention(ctx); err != nil {
		t.Fatal(err)
	}
	if n := e.one(t, `SELECT count(*) FROM training_item`); n != 1 {
		t.Fatalf("%d training rows after the run, want only the consenting adult's", n)
	}
	if n := e.one(t, `SELECT count(*) FROM training_item WHERE account_id = $1`, granted.AccountID); n != 1 {
		t.Fatal("the consenting adult's row was dropped")
	}
}
