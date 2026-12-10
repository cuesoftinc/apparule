package service_test

import (
	"context"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/sweep"
)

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
	kiki := e.signIn(t, "uid-kiki", "kiki@example.com")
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
	kiki := e.signIn(t, "uid-kiki", "kiki@example.com")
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

	lola := e.signIn(t, "uid-lola", "lola@example.com")
	other := pendingSave(t, e.env, lola)
	if _, err := e.s.SaveSession(ctx, lola, other); err != nil {
		t.Fatal(err)
	}
	if n := e.objectsUnder("/training/"); n != 0 {
		t.Fatalf("%d training copies of a person who never consented", n)
	}
}
