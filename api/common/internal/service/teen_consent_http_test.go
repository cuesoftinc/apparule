package service_test

import (
	"bytes"
	"context"
	"log/slog"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// A person under 13 is refused with one code and nothing is stored: no band,
// no parent request, no consent record, no email.
func TestUnder13IsRefusedAndNothingIsStored(t *testing.T) {
	g := glueSetup(t)
	p := g.signIn(t, "uid-small", "small@example.com")
	rows := func() [5]int {
		return [5]int{
			g.count(t, `SELECT count(*) FROM parent_consent_request`),
			g.count(t, `SELECT count(*) FROM consent_record`),
			g.count(t, `SELECT count(*) FROM account WHERE age_band IS NOT NULL OR parent_consent_state IS NOT NULL`),
			g.count(t, `SELECT count(*) FROM notification`),
			g.mail.count(),
		}
	}
	before := rows()
	for _, body := range []map[string]any{
		{"band": "under_13"},
		{"band": "under_13", "parent_consent": true, "parent_email": "small-mum@example.com", "parent_name": "Small Mum"},
	} {
		st, out := g.call(t, p, "PUT", "/me/age-band", body)
		if st != 422 || glueErrCode(out) != "under_13" {
			t.Fatalf("under 13: %d %v", st, out)
		}
		if msg, _ := out["error"].(map[string]any)["message"].(string); msg != "Apparule is for people 13 and over" {
			t.Fatalf("message: %q", msg)
		}
	}
	if after := rows(); after != before {
		t.Fatalf("rows before %v, after %v: a refused answer stored something", before, after)
	}
	// An account already answered keeps its answer.
	adult := g.person(t, "grown")
	if st, out := g.call(t, adult, "PUT", "/me/age-band", map[string]any{"band": "under_13"}); st != 422 || glueErrCode(out) != "under_13" {
		t.Fatalf("under 13 after an answer: %d %v", st, out)
	}
	if band := g.text(t, `SELECT age_band FROM account WHERE id = $1`, adult.AccountID); band != "18_plus" {
		t.Fatalf("the band became %q", band)
	}
}

// The parent's name is required for a 13 to 17 answer, stored with the
// request, returned in me.parent_consent, greeted in the email and never logged.
func TestParentNameIsRequiredStoredReturnedAndGreeted(t *testing.T) {
	g := glueSetup(t)
	p := g.signIn(t, "uid-ngozi", "ngozi@example.com")
	answer := func(name any) (int, map[string]any) {
		body := map[string]any{"band": "13_17", "parent_consent": true, "parent_email": "ngozi-mum@example.com"}
		if name != nil {
			body["parent_name"] = name
		}
		return g.call(t, p, "PUT", "/me/age-band", body)
	}
	for label, name := range map[string]any{
		"missing": nil, "blank": "   ", "one letter": "A", "81 letters": strings.Repeat("a", 81),
		"an address": "mum@example.com", "a web address": "evil-site.example", "a digit": "Mum 2", "a newline": "Mum\nBcc",
	} {
		if st, out := answer(name); st != 422 || glueErrCode(out) != "validation_failed" {
			t.Fatalf("%s: %d %v", label, st, out)
		}
	}
	if n := g.count(t, `SELECT count(*) FROM parent_consent_request`) + g.mail.count(); n != 0 {
		t.Fatalf("a refused name left %d rows or emails", n)
	}

	prev := slog.Default()
	t.Cleanup(func() { slog.SetDefault(prev) })
	var logged bytes.Buffer
	slog.SetDefault(slog.New(slog.NewJSONHandler(&logged, nil)))
	st, me := answer("  Ngozi O'Brien-Smith  ")
	slog.SetDefault(prev)
	if st != 200 {
		t.Fatalf("age band: %d %v", st, me)
	}
	if pc := consentOf(t, me); pc["parent_name"] != "Ngozi O'Brien-Smith" || pc["parent_email"] != "ngozi-mum@example.com" {
		t.Fatalf("parent_consent: %v", pc)
	}
	if got := g.text(t, `SELECT parent_name FROM parent_consent_request WHERE account_id = $1`, p.AccountID); got != "Ngozi O'Brien-Smith" {
		t.Fatalf("stored name %q", got)
	}
	g.mail.mu.Lock()
	sent := g.mail.sent[len(g.mail.sent)-1]
	g.mail.mu.Unlock()
	if !strings.Contains(sent.Text, "Hello Ngozi O'Brien-Smith,") || !strings.Contains(sent.Text, "Approve or Decline") {
		t.Fatalf("the email does not greet the parent by name and keep its text: %q", sent.Text)
	}
	if strings.Contains(logged.String(), "Ngozi") || strings.Contains(logged.String(), "ngozi-mum") {
		t.Fatalf("the parent's name or address reached the log: %s", logged.String())
	}

	// The resend carries the name too, and a corrected name replaces it.
	g.clock.advance(11 * time.Minute)
	if st, out := g.call(t, p, "POST", "/me/parent-consent", map[string]any{"parent_email": "ngozi-mum@example.com"}); st != 422 || glueErrCode(out) != "validation_failed" {
		t.Fatalf("a resend without a name: %d %v", st, out)
	}
	st, me = g.call(t, p, "POST", "/me/parent-consent", map[string]any{"parent_email": "ngozi-mum@example.com", "parent_name": "Mrs. Ngozi Obi"})
	if st != 200 || consentOf(t, me)["parent_name"] != "Mrs. Ngozi Obi" {
		t.Fatalf("resend: %d %v", st, me)
	}
	if got := g.mailsTo("ngozi-mum@example.com"); got != 2 {
		t.Fatalf("%d emails to the parent", got)
	}

	// 18 and over needs no parent, and a name sent anyway is not kept.
	adult := g.signIn(t, "uid-adult", "adult@example.com")
	if st, out := g.call(t, adult, "PUT", "/me/age-band", map[string]any{"band": "18_plus", "parent_name": "Nobody"}); st != 200 {
		t.Fatalf("18_plus: %d %v", st, out)
	}
	if n := g.count(t, `SELECT count(*) FROM parent_consent_request WHERE account_id = $1`, adult.AccountID); n != 0 {
		t.Fatalf("an adult left %d parent requests", n)
	}
}

// The name is forgotten with the address once a link was replaced or ran out,
// and kept with the approving address.
func TestParentNameIsForgottenWithTheAddress(t *testing.T) {
	g := glueSetup(t)
	ctx := context.Background()
	gone := g.teen(t, "chidi", "chidi-mum@example.com")
	kept := g.teen(t, "uzo", "uzo-mum@example.com")
	if st, out := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": g.consentLink(t, "uzo-mum@example.com"), "decision": "approve"}); st != 200 {
		t.Fatalf("approve: %d %v", st, out)
	}
	named := func(id string) int {
		return g.count(t, `SELECT count(*) FROM parent_consent_request WHERE account_id = $1 AND parent_name IS NOT NULL`, id)
	}
	if named(gone.AccountID) != 1 || named(kept.AccountID) != 1 {
		t.Fatal("the names were not stored")
	}
	g.clock.advance(service.ParentConsentTTL + time.Hour)
	if err := g.s.ParentConsentSweep(ctx); err != nil {
		t.Fatal(err)
	}
	if named(gone.AccountID) != 1 {
		t.Fatal("a name was forgotten before 30 days")
	}
	g.clock.advance(service.ParentConsentForget + time.Hour)
	if err := g.s.ParentConsentSweep(ctx); err != nil {
		t.Fatal(err)
	}
	if n := named(gone.AccountID); n != 0 {
		t.Fatalf("%d names kept after the address was forgotten", n)
	}
	if n := g.count(t, `SELECT count(*) FROM parent_consent_request WHERE account_id = $1 AND parent_email <> ''`, gone.AccountID); n != 0 {
		t.Fatalf("%d addresses kept", n)
	}
	if named(kept.AccountID) != 1 {
		t.Fatal("the approving parent's name was forgotten")
	}
	_, me := g.call(t, gone, "GET", "/me", nil)
	if pc := consentOf(t, me); pc["parent_name"] != nil || pc["parent_email"] != nil {
		t.Fatalf("a forgotten parent shows on Parent Approval: %v", pc)
	}
}

// A held 13 to 17 account is refused every capture route with
// parent_consent_pending; the same calls work once the parent approves, and
// the approval keeps the document versions in force when it was given.
func TestCaptureIsRefusedUntilTheParentAgrees(t *testing.T) {
	g := glueSetup(t)
	ctx := context.Background()
	teen := g.teen(t, "kunle", "kunle-mum@example.com")
	for _, d := range []string{"tos", "privacy"} {
		if _, err := g.s.RecordConsent(ctx, teen, d, "2026-12"); err != nil {
			t.Fatal(err)
		}
	}
	tmpl := "men"
	if _, err := g.s.UpdateMe(ctx, teen, service.MePatch{MeasurementTemplate: &tmpl, TemplateSet: true}); err != nil {
		t.Fatal(err)
	}
	manual := map[string]any{"method": "manual", "measurements": []map[string]any{{"name": "chest", "value_cm": 98}}}
	camera := map[string]any{"input_height_cm": 175}
	retake := "/sessions/" + uuid.NewString() + "/poses/front/ticket"
	calls := []struct {
		method, path, label string
		body                any
	}{
		{"POST", "/me/sessions", "camera session", camera},
		{"POST", "/me/sessions", "manual session", manual},
		{"POST", retake, "photo upload start", nil},
	}
	for _, c := range calls {
		if st, out := g.call(t, teen, c.method, c.path, c.body); st != 403 || glueReason(out) != "parent_consent_pending" {
			t.Fatalf("%s while held: %d %v", c.label, st, out)
		}
	}
	if n := g.count(t, `SELECT count(*) FROM measurement_session`); n != 0 {
		t.Fatalf("a held account left %d sessions", n)
	}

	token := g.consentLink(t, "kunle-mum@example.com")
	if st, out := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": token, "decision": "approve"}); st != 200 {
		t.Fatalf("approve: %d %v", st, out)
	}
	teen = g.refresh(t, teen)
	if st, out := g.call(t, teen, "POST", "/me/sessions", camera); st != 201 || out["upload"] == nil {
		t.Fatalf("camera session after approval: %d %v", st, out)
	}
	if st, out := g.call(t, teen, "POST", "/me/sessions", manual); st != 201 {
		t.Fatalf("manual session after approval: %d %v", st, out)
	}
	if st, out := g.call(t, teen, "POST", retake, nil); st == 403 {
		t.Fatalf("the upload start is still refused after approval: %d %v", st, out)
	}

	// The agreement is the versions at the time of the decision.
	if _, err := g.s.RecordConsent(ctx, teen, "privacy", "2027-01"); err != nil {
		t.Fatal(err)
	}
	_, me := g.call(t, teen, "GET", "/me", nil)
	versions, _ := consentOf(t, me)["agreed_versions"].(map[string]any)
	if len(versions) != 2 || versions["tos"] != "2026-12" || versions["privacy"] != "2026-12" {
		t.Fatalf("agreed_versions = %v, want tos and privacy 2026-12 as at the decision", versions)
	}
}

// A 13 to 17 account is private from the answer and never hosts live, before
// or after its parent approves; it cannot switch model training on either.
func TestAnApprovedTeenStaysPrivateCannotGoLiveAndCannotGrantTraining(t *testing.T) {
	g := glueSetup(t)
	teen, _ := g.approvedTeen(t, "femi")
	if !isPrivate(t, g, teen) {
		t.Fatal("an approved 13 to 17 account is not private")
	}
	if st, out := g.call(t, teen, "POST", "/live", map[string]any{"title": "Fittings"}); st != 403 || glueErrCode(out) != "forbidden" || glueReason(out) != "age_band" {
		t.Fatalf("POST /live by an approved teen: %d %v", st, out)
	}
	if n := g.count(t, `SELECT count(*) FROM live_stream`); n != 0 {
		t.Fatalf("a teen left %d streams", n)
	}

	st, out := g.call(t, teen, "PATCH", "/me", map[string]any{"privacy_prefs": map[string]bool{"model_training": true}})
	if st != 403 || glueErrCode(out) != "forbidden" || glueReason(out) != "minor_not_eligible" {
		t.Fatalf("model training through PATCH /me: %d %v", st, out)
	}
	st, out = g.call(t, teen, "POST", "/consent", map[string]any{"document": "model_training", "version": "1", "granted": true})
	if st != 403 || glueReason(out) != "minor_not_eligible" {
		t.Fatalf("model training through POST /consent: %d %v", st, out)
	}
	if n := g.count(t, `SELECT count(*) FROM consent_record WHERE account_id = $1 AND document = 'model_training'`, teen.AccountID); n != 0 {
		t.Fatalf("%d model_training records of a teen", n)
	}
	_, me := g.call(t, teen, "GET", "/me", nil)
	if priv := me["privacy_prefs"].(map[string]any); priv["model_training"] != false {
		t.Fatalf("privacy_prefs = %v", priv)
	}
}

func isPrivate(t *testing.T, g *glue, p *service.Principal) bool {
	t.Helper()
	return g.count(t, `SELECT count(*) FROM account WHERE id = $1 AND is_private`, p.AccountID) == 1
}

// The retired photo-processing key on an old row changes nothing: a camera
// capture is never refused for it and the key is never shown.
func TestALegacyPhotoProcessingKeyNoLongerGatesCapture(t *testing.T) {
	g := glueSetup(t)
	ctx := context.Background()
	p := g.person(t, "oldrow")
	for _, d := range []string{"tos", "privacy"} {
		if _, err := g.s.RecordConsent(ctx, p, d, "2026-12"); err != nil {
			t.Fatal(err)
		}
	}
	tmpl := "women"
	if _, err := g.s.UpdateMe(ctx, p, service.MePatch{MeasurementTemplate: &tmpl, TemplateSet: true}); err != nil {
		t.Fatal(err)
	}
	g.exec(t, `UPDATE account SET privacy_prefs = privacy_prefs || '{"ai_processing": false}' WHERE id = $1`, p.AccountID)
	if st, out := g.call(t, p, "POST", "/me/sessions", map[string]any{"input_height_cm": 168}); st != 201 {
		t.Fatalf("camera capture with a legacy key: %d %v", st, out)
	}
	_, me := g.call(t, p, "GET", "/me", nil)
	if priv := me["privacy_prefs"].(map[string]any); priv["ai_processing"] != nil || priv["nearby_recommendations"] != true || priv["model_training"] != false {
		t.Fatalf("privacy_prefs = %v", priv)
	}
}
