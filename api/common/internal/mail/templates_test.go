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
	m := SignInCode("a@example.com", "482913", 10)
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
	if m := DeletionCancelled("a@example.com", notice); m.To != "a@example.com" || m.Subject != "Your Apparule account deletion was cancelled" || m.HTML == "" || !strings.Contains(m.Text, "secure the account you sign in with") {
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
