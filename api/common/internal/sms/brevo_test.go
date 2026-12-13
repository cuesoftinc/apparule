package sms

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestBrevoSendsTheDocumentedRequest(t *testing.T) {
	var got map[string]any
	var key, method, ctype string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		key, method, ctype = r.Header.Get("api-key"), r.Method, r.Header.Get("Content-Type")
		_ = json.NewDecoder(r.Body).Decode(&got)
		w.WriteHeader(http.StatusCreated)
		_, _ = w.Write([]byte(`{"messageId":1511882900176220}`))
	}))
	defer srv.Close()
	if err := NewBrevo("k-test", "Apparule", srv.URL).Send(context.Background(), "+2348012345678", "Your code is 123456"); err != nil {
		t.Fatal(err)
	}
	if method != http.MethodPost || key != "k-test" || ctype != "application/json" {
		t.Fatalf("method %q key %q type %q", method, key, ctype)
	}
	want := map[string]any{"sender": "Apparule", "recipient": "2348012345678", "content": "Your code is 123456", "type": "transactional"}
	if len(got) != len(want) {
		t.Fatalf("body %v", got)
	}
	for k, v := range want {
		if got[k] != v {
			t.Errorf("%s = %v, want %v", k, got[k], v)
		}
	}
}

func TestBrevoErrorsMapToCodes(t *testing.T) {
	for _, tc := range []struct {
		name   string
		status int
		body   string
		code   string
	}{
		{"no credits", 400, `{"code":"not_enough_credits","message":"x"}`, CodeNoCredits},
		{"payment required", 402, `{}`, CodeNoCredits},
		{"bad key", 401, `{"code":"unauthorized","message":"Key not found"}`, CodeUnauthorized},
		{"ip blocked", 403, `{"code":"permission_denied"}`, CodeUnauthorized},
		{"bad number", 400, `{"code":"invalid_parameter","message":"recipient"}`, CodeBadRequest},
		{"throttled", 429, `{}`, CodeRateLimited},
		{"outage", 503, `not json`, CodeUnavailable},
	} {
		t.Run(tc.name, func(t *testing.T) {
			srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				w.WriteHeader(tc.status)
				_, _ = w.Write([]byte(tc.body))
			}))
			defer srv.Close()
			err := NewBrevo("k", "", srv.URL).Send(context.Background(), "+14155550100", "hi")
			if !IsCode(err, tc.code) {
				t.Fatalf("got %v, want code %s", err, tc.code)
			}
		})
	}
}

func TestBrevoUnreachableIsUnavailableAndDefaultsTheSender(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(http.ResponseWriter, *http.Request) {}))
	url := srv.URL
	srv.Close()
	b := NewBrevo("k", "", url)
	if b.sender != DefaultSender {
		t.Fatalf("sender %q", b.sender)
	}
	if err := b.Send(context.Background(), "+14155550100", "hi"); !IsCode(err, CodeUnavailable) {
		t.Fatalf("got %v", err)
	}
}

func TestValidSender(t *testing.T) {
	for in, want := range map[string]bool{"Apparule": true, "A1": true, "": false, "TwelveChars1": false, "App-Rule": false, "App rule": false, "Appärule": false} {
		if got := ValidSender(in); got != want {
			t.Errorf("%q = %v, want %v", in, got, want)
		}
	}
}
