package mail

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestBrevoSendsThePlainAndEscapedMessage(t *testing.T) {
	var got map[string]any
	var key string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		key = r.Header.Get("api-key")
		body, _ := io.ReadAll(r.Body)
		_ = json.Unmarshal(body, &got)
		w.WriteHeader(http.StatusCreated)
	}))
	defer srv.Close()

	b := NewBrevo("k-1", "noreply@example.com", "Apparule", srv.URL)
	if err := b.Send(context.Background(), Message{To: "a@example.com", Subject: "Code", Text: "Your code is 123456. <b>"}); err != nil {
		t.Fatal(err)
	}
	if key != "k-1" {
		t.Fatalf("api-key = %q", key)
	}
	to := got["to"].([]any)[0].(map[string]any)
	if to["email"] != "a@example.com" || got["subject"] != "Code" || got["textContent"] != "Your code is 123456. <b>" {
		t.Fatalf("body = %v", got)
	}
	if html := got["htmlContent"].(string); strings.Contains(html, "<b>") || !strings.Contains(html, "&lt;b&gt;") {
		t.Fatalf("html not escaped: %q", html)
	}
}

func TestBrevoRefusalIsAnErrorWithoutTheBody(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Error(w, `{"message":"secret detail"}`, http.StatusUnauthorized)
	}))
	defer srv.Close()
	err := NewBrevo("k", "f@example.com", "A", srv.URL).Send(context.Background(), Message{To: "a@example.com"})
	if err == nil || !strings.Contains(err.Error(), "401") || strings.Contains(err.Error(), "secret detail") {
		t.Fatalf("err = %v", err)
	}
}

func TestBrevoDefaultsToBrevosEndpoint(t *testing.T) {
	if b := NewBrevo("k", "f@example.com", "A", ""); b.url != brevoURL {
		t.Fatalf("url = %q", b.url)
	}
}

func TestBrevoDropsMessagesToReservedAddresses(t *testing.T) {
	calls := 0
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls++
		w.WriteHeader(http.StatusCreated)
	}))
	defer srv.Close()
	b := NewBrevo("k", "f@example.com", "A", srv.URL)
	for _, to := range []string{"temi.adeyemi@apparule.test", "x@Apparule.TEST", "a@b.invalid", "a@host.example", "a@localhost"} {
		if err := b.Send(context.Background(), Message{To: to, Subject: "Code"}); err != nil {
			t.Fatalf("%s: %v", to, err)
		}
	}
	if calls != 0 {
		t.Fatalf("Brevo was called %d times for reserved addresses", calls)
	}
	if err := b.Send(context.Background(), Message{To: "real@person.com", Subject: "Code"}); err != nil || calls != 1 {
		t.Fatalf("a real address was not sent: %v, %d calls", err, calls)
	}
}
