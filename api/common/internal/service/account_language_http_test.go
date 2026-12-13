package service_test

import (
	"context"
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/i18n"
)

func TestTheLanguageIsSavedOnTheAccountAndValidated(t *testing.T) {
	s := socialSetup(t)
	ada := s.shopper(t, "lang")
	me := func() map[string]any {
		t.Helper()
		r := s.call(t, ada, "GET", "/me", nil)
		if r.Status != 200 {
			t.Fatalf("me %d %s", r.Status, r.Body)
		}
		return r.json(t)
	}
	if got, ok := me()["language"]; !ok || got != nil {
		t.Fatalf("an account that picked none has a null language: %v", got)
	}
	for _, code := range []string{"fr", "pt", "sw", "ar", "en"} {
		if r := s.call(t, ada, "PATCH", "/me/language", map[string]any{"language": code}); r.Status != 200 || r.json(t)["language"] != code {
			t.Fatalf("pick %s: %d %s", code, r.Status, r.Body)
		}
		if got := me()["language"]; got != code {
			t.Fatalf("GET /me after picking %s: %v", code, got)
		}
	}
	for _, bad := range []any{"de", "", "FR", "fr-CA", 3, nil} {
		if r := s.call(t, ada, "PATCH", "/me/language", map[string]any{"language": bad}); r.Status != 422 {
			t.Fatalf("%v: %d %s", bad, r.Status, r.Body)
		}
	}
	if got := s.text(t, `SELECT language FROM account WHERE id = $1`, ada.AccountID); got != "en" {
		t.Fatalf("a refused language changed the row: %q", got)
	}
	if r := s.call(t, nil, "PATCH", "/me/language", map[string]any{"language": "fr"}); r.Status != 401 {
		t.Fatalf("signed out: %d %s", r.Status, r.Body)
	}
}

func TestSignInTakesTheAskedLanguageOnlyWhenTheAccountHasNone(t *testing.T) {
	s := socialSetup(t)
	ada := s.shopper(t, "langsignin")
	ctx := context.Background()
	if _, err := s.s.IssueSession(i18n.WithLanguage(ctx, "pt"), ada.AccountID); err != nil {
		t.Fatal(err)
	}
	if got := s.text(t, `SELECT coalesce(language, '') FROM account WHERE id = $1`, ada.AccountID); got != "pt" {
		t.Fatalf("an account with none takes the sign-in's language: %q", got)
	}
	if _, err := s.s.IssueSession(i18n.WithLanguage(ctx, "fr"), ada.AccountID); err != nil {
		t.Fatal(err)
	}
	if got := s.text(t, `SELECT coalesce(language, '') FROM account WHERE id = $1`, ada.AccountID); got != "pt" {
		t.Fatalf("a language the account picked is not replaced: %q", got)
	}
	bob := s.shopper(t, "langnone")
	if _, err := s.s.IssueSession(ctx, bob.AccountID); err != nil {
		t.Fatal(err)
	}
	if got := s.text(t, `SELECT coalesce(language, '') FROM account WHERE id = $1`, bob.AccountID); got != "" {
		t.Fatalf("a sign-in that asked for none sets none: %q", got)
	}
}

func TestNotificationsAreWrittenInTheRecipientsLanguage(t *testing.T) {
	s := socialSetup(t)
	fr := s.designer(t, "dfrench", true)
	ar := s.designer(t, "darabic", true)
	none := s.designer(t, "dnone", true)
	fan := s.shopper(t, "fan")
	s.exec(t, `UPDATE account SET language = 'fr' WHERE id = $1`, fr.AccountID)
	s.exec(t, `UPDATE account SET language = 'ar' WHERE id = $1`, ar.AccountID)
	s.follow(t, fan, fr)
	s.follow(t, fan, ar)
	s.follow(t, fan, none)
	if got := s.notes(t, fr, "follow"); len(got) != 1 || got[0] != fan.Username+" a commencé à vous suivre" {
		t.Fatalf("French recipient: %q", got)
	}
	if got := s.notes(t, ar, "follow"); len(got) != 1 || got[0] != "بدأ "+fan.Username+" بمتابعتك" {
		t.Fatalf("Arabic recipient: %q", got)
	}
	if got := s.notes(t, none, "follow"); len(got) != 1 || got[0] != fan.Username+" started following you" {
		t.Fatalf("recipient with no language reads English: %q", got)
	}
	// The queued delivery carries the recipient's language and the same text, so the push title and the email follow it.
	q := `SELECT payload->'recipient'->>'language' || '|' || (payload->>'text') FROM outbox WHERE event = 'apparule.notifications.created' AND payload->>'account_id' = $1 AND payload->>'kind' = 'follow'`
	if got := s.text(t, q, fr.AccountID); got != "fr|"+fan.Username+" a commencé à vous suivre" {
		t.Fatalf("outbox for the French recipient: %q", got)
	}
	if got := s.text(t, q, none.AccountID); got != "en|"+fan.Username+" started following you" {
		t.Fatalf("outbox for the recipient with no language: %q", got)
	}
}

func TestTheSignInCodeEmailIsWrittenInTheLanguageTheRequestAsked(t *testing.T) {
	e := signinSetup(t)
	ctx := i18n.WithLanguage(context.Background(), "fr")
	if err := e.s.RequestEmailCode(ctx, "fr@example.com", owner, "src1"); err != nil {
		t.Fatal(err)
	}
	m := e.mail.sent[len(e.mail.sent)-1]
	if m.Subject != "Votre code de connexion Apparule" || !strings.Contains(m.Text, "Code: ") || !strings.Contains(m.Text, "Utilisez ce code") || !strings.Contains(m.Text, "10 minutes") {
		t.Fatalf("French sign-in email: %q / %q", m.Subject, m.Text)
	}
	if !strings.Contains(m.HTML, `lang="fr"`) || !strings.Contains(m.HTML, `dir="ltr"`) {
		t.Fatalf("French email document lang and dir")
	}
	ar := i18n.WithLanguage(context.Background(), "ar")
	if err := e.s.RequestEmailCode(ar, "ar@example.com", owner, "src2"); err != nil {
		t.Fatal(err)
	}
	m = e.mail.sent[len(e.mail.sent)-1]
	if m.Subject != "رمز تسجيل الدخول إلى Apparule" || !strings.Contains(m.HTML, `dir="rtl"`) || !strings.Contains(m.HTML, `lang="ar"`) {
		t.Fatalf("Arabic sign-in email: %q", m.Subject)
	}
	if err := e.s.RequestEmailCode(context.Background(), "en@example.com", owner, "src3"); err != nil {
		t.Fatal(err)
	}
	if m = e.mail.sent[len(e.mail.sent)-1]; m.Subject != "Your Apparule sign-in code" || !strings.Contains(m.HTML, `lang="en"`) {
		t.Fatalf("English sign-in email: %q", m.Subject)
	}
}
