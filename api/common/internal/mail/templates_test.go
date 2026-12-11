package mail

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"reflect"
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/contract/email"
)

// fixtureSlots is the slots of a fixture of contract/email/fixtures.json, the file api/commerce draws from too.
func fixtureSlots(t *testing.T, id string) email.Slots {
	t.Helper()
	raw, err := os.ReadFile("../../contract/email/fixtures.json")
	if err != nil {
		t.Fatal(err)
	}
	var doc struct {
		Fixtures []struct {
			ID    string      `json:"id"`
			Slots email.Slots `json:"slots"`
		} `json:"fixtures"`
	}
	if err := json.Unmarshal(raw, &doc); err != nil {
		t.Fatal(err)
	}
	for _, f := range doc.Fixtures {
		if f.ID == id {
			return f.Slots
		}
	}
	t.Fatalf("no fixture %q", id)
	return email.Slots{}
}

func TestSignInCodeIsTheFixtureAndKeepsTheCodeOutOfTheSubjectAndPreheader(t *testing.T) {
	s := SignInCodeSlots("482913", 10)
	if want := fixtureSlots(t, "common-sign-in-code"); !reflect.DeepEqual(s, want) {
		t.Fatalf("slots = %+v, fixture = %+v", s, want)
	}
	m := SignInCode("a@example.com", "", "482913", 10)
	if m.Subject != "Your Apparule sign-in code" || strings.Contains(m.Subject, "482913") || strings.Contains(s.Preheader, "482913") {
		t.Fatalf("the code is in the subject or preheader: %q %q", m.Subject, s.Preheader)
	}
	if !strings.Contains(m.Text, "Code: 482913") || !strings.Contains(m.HTML, ">482913<") || !strings.Contains(m.HTML, "Expires in 10 minutes") || !strings.Contains(m.Text, "ignore this email") {
		t.Fatalf("the code email lacks its code, expiry or ignore line: %q", m.Text)
	}
}

func TestSignInCodeSaysOneMinuteInTheSingular(t *testing.T) {
	if got := SignInCodeSlots("123456", 1).Code.Caption; got != "Expires in 1 minute" {
		t.Fatalf("caption = %q", got)
	}
}

func TestDeletionCancelledIsTheFixture(t *testing.T) {
	notice := "You signed in, so your account deletion was cancelled and your account stays open. To delete it, request deletion again in Settings."
	if want := fixtureSlots(t, "common-deletion-cancelled"); !reflect.DeepEqual(DeletionCancelledSlots(notice), want) {
		t.Fatalf("slots = %+v, fixture = %+v", DeletionCancelledSlots(notice), want)
	}
	if m := DeletionCancelled("a@example.com", "", notice); m.To != "a@example.com" || m.Subject != "Your Apparule account deletion was cancelled" || m.HTML == "" || !strings.Contains(m.Text, "secure the account you sign in with") {
		t.Fatalf("message = %+v", m)
	}
}

func TestDesignedFallsBackToTextWhenTheLayoutRefuses(t *testing.T) {
	m := Designed("a@example.com", "Subject", email.Slots{Title: "T", Headline: "Head", Paragraphs: []string{"One", "Two"}, Button: &email.Button{Label: "Go", Href: "javascript:alert(1)"}})
	if m.HTML != "" || m.Text != "Head\n\nOne\n\nTwo\n\nGo: javascript:alert(1)" {
		t.Fatalf("message = %+v", m)
	}
}

func TestBrevoDrawsATextOnlyMessageInTheLayout(t *testing.T) {
	var got map[string]any
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, _ := io.ReadAll(r.Body)
		_ = json.Unmarshal(body, &got)
		w.WriteHeader(http.StatusCreated)
	}))
	defer srv.Close()
	err := NewBrevo("k", "f@example.com", "Apparule", srv.URL).Send(context.Background(), Message{To: "a@example.com", Subject: "Hello <b>", Text: "First line.\n\nSecond & last."})
	if err != nil {
		t.Fatal(err)
	}
	html := got["htmlContent"].(string)
	for _, want := range []string{"prefers-color-scheme:dark", "APPARULE BY CUESOFT", "Hello &lt;b&gt;", "Second &amp; last.", "https://privacy.cuesoft.io/apparule/"} {
		if !strings.Contains(html, want) {
			t.Errorf("html lacks %q", want)
		}
	}
	if got["textContent"] != "First line.\n\nSecond & last." {
		t.Errorf("textContent = %q", got["textContent"])
	}
}

func TestSignInCodeIsWrittenInTheAskedLanguageAndStaysOutOfTheSubject(t *testing.T) {
	for lang, want := range map[string]struct{ subject, body, htmlLang, dir string }{
		"fr": {"Votre code de connexion Apparule", "Utilisez ce code pour vous connecter", "fr", "ltr"},
		"pt": {"O teu código de início de sessão da Apparule", "Usa este código", "pt", "ltr"},
		"sw": {"Msimbo wako wa kuingia wa Apparule", "Tumia msimbo huu", "sw", "ltr"},
		"ar": {"رمز تسجيل الدخول إلى Apparule", "استخدم هذا الرمز", "ar", "rtl"},
	} {
		m := SignInCode("a@example.com", lang, "482913", 10)
		if m.Subject != want.subject || strings.Contains(m.Subject, "482913") {
			t.Errorf("%s subject = %q", lang, m.Subject)
		}
		if !strings.Contains(m.Text, want.body) || !strings.Contains(m.Text, "Code: 482913") || !strings.Contains(m.HTML, ">482913<") {
			t.Errorf("%s body lacks its words or its code: %q", lang, m.Text)
		}
		if !strings.Contains(m.HTML, `<html lang="`+want.htmlLang+`" dir="`+want.dir+`"`) {
			t.Errorf("%s document is not lang=%s dir=%s", lang, want.htmlLang, want.dir)
		}
		if strings.Contains(m.Text, "Privacy:") || strings.Contains(m.HTML, ">Privacy<") || strings.Contains(m.Text, "Questions?") {
			t.Errorf("%s footer is still English: %q", lang, m.Text)
		}
	}
	// A language the product does not have reads English, with the layout's own English lang and dir.
	m := SignInCode("a@example.com", "de", "482913", 1)
	if m.Subject != "Your Apparule sign-in code" || !strings.Contains(m.HTML, `<html lang="en" dir="ltr"`) || !strings.Contains(m.HTML, "Expires in 1 minute") {
		t.Errorf("unsupported language: %q", m.Subject)
	}
}

func TestSignInCodeSaysTheMinutesInTheLanguagesPlural(t *testing.T) {
	if got := SignInCodeSlotsIn("ar", "123456", 2).Code.Caption; got != "تنتهي صلاحيته خلال دقيقتان" {
		t.Errorf("two minutes in Arabic = %q", got)
	}
	if got := SignInCodeSlotsIn("fr", "123456", 1).Code.Caption; got != "Expire dans 1 minute" {
		t.Errorf("one minute in French = %q", got)
	}
	if got := SignInCodeSlotsIn("fr", "123456", 10).Code.Caption; got != "Expire dans 10 minutes" {
		t.Errorf("ten minutes in French = %q", got)
	}
}

func TestDeletionCancelledIsWrittenInTheAccountsLanguage(t *testing.T) {
	m := DeletionCancelled("a@example.com", "fr", "Notice")
	if m.Subject != "La suppression de votre compte Apparule a été annulée" || !strings.Contains(m.Text, "Notice") || !strings.Contains(m.Text, "Si ce n’était pas vous") {
		t.Errorf("French deletion email: %q / %q", m.Subject, m.Text)
	}
	if want := fixtureSlots(t, "common-deletion-cancelled"); !reflect.DeepEqual(DeletionCancelledSlotsIn("en", want.Paragraphs[0]), want) {
		t.Errorf("English stays the fixture")
	}
}
