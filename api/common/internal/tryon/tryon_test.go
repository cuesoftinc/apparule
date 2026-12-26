package tryon

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

func serve(t *testing.T, status int, body string, seen *FitRequest) *HTTP {
	t.Helper()
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost || r.URL.Path != "/v1/fit" {
			t.Errorf("%s %s", r.Method, r.URL.Path)
		}
		if seen != nil {
			_ = json.NewDecoder(r.Body).Decode(seen)
		}
		w.WriteHeader(status)
		_, _ = w.Write([]byte(body))
	}))
	t.Cleanup(srv.Close)
	return NewHTTP(srv.URL + "/")
}

func TestFitPostsTheRequestAndReadsReady(t *testing.T) {
	var seen FitRequest
	c := serve(t, 200, `{"status":"ready","glb_key":"a/b.glb"}`, &seen)
	got, err := c.Fit(context.Background(), FitRequest{PostID: "p", GarmentGLBKey: "g.glb", Wearer: "female", Measures: map[string]float64{"waist": 70.5}, Look: &Look{Hair: "afro", HairColour: "black"}, MeasuresHash: "h"})
	if err != nil || got.Status != "ready" || got.GLBKey != "a/b.glb" {
		t.Fatalf("got %+v, %v", got, err)
	}
	if seen.PostID != "p" || seen.GarmentGLBKey != "g.glb" || seen.Wearer != "female" || seen.Measures["waist"] != 70.5 || seen.MeasuresHash != "h" || seen.Look == nil || seen.Look.Hair != "afro" || seen.Look.HairColour != "black" {
		t.Fatalf("worker saw %+v", seen)
	}
}

func TestFitReadsProcessingFromA202(t *testing.T) {
	got, err := serve(t, 202, `{"status":"processing"}`, nil).Fit(context.Background(), FitRequest{})
	if err != nil || got.Status != "processing" || got.GLBKey != "" {
		t.Fatalf("got %+v, %v", got, err)
	}
}

func TestFitRefusesWhatItCannotTrust(t *testing.T) {
	for name, c := range map[string]*HTTP{
		"500":             serve(t, 500, `{}`, nil),
		"not json":        serve(t, 200, `nope`, nil),
		"ready, no key":   serve(t, 200, `{"status":"ready"}`, nil),
		"unknown status":  serve(t, 200, `{"status":"done","glb_key":"x"}`, nil),
		"nothing listens": NewHTTP("http://127.0.0.1:1"),
	} {
		if _, err := c.Fit(context.Background(), FitRequest{}); !errors.Is(err, ErrUnavailable) {
			t.Errorf("%s: err = %v, want ErrUnavailable", name, err)
		}
	}
}

func TestA422IsARefusedFitNotAnOutage(t *testing.T) {
	// The worker answers 422 for a fit that failed in this window or cannot be made; asking again starts a new job.
	_, err := serve(t, 422, `{"status":"failed"}`, nil).Fit(context.Background(), FitRequest{})
	if !errors.Is(err, ErrRefused) || errors.Is(err, ErrUnavailable) {
		t.Fatalf("err = %v, want ErrRefused only", err)
	}
	// Other 4xx (a token the worker refuses) stay an outage to retry.
	if _, err := serve(t, 403, `{}`, nil).Fit(context.Background(), FitRequest{}); !errors.Is(err, ErrUnavailable) {
		t.Fatalf("403: err = %v, want ErrUnavailable", err)
	}
}

func TestFitSendsTheCallersIdentityToken(t *testing.T) {
	var auth, audience string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		auth = r.Header.Get("Authorization")
		_, _ = w.Write([]byte(`{"status":"processing"}`))
	}))
	t.Cleanup(srv.Close)
	c := NewHTTP(srv.URL)
	c.Token = func(_ context.Context, a string) (string, error) { audience = a; return "tok", nil }
	if _, err := c.Fit(context.Background(), FitRequest{}); err != nil {
		t.Fatal(err)
	}
	if auth != "Bearer tok" || audience != srv.URL {
		t.Fatalf("auth %q, audience %q", auth, audience)
	}
	c.Token = func(context.Context, string) (string, error) { return "", errors.New("no metadata") }
	if _, err := c.Fit(context.Background(), FitRequest{}); !errors.Is(err, ErrUnavailable) {
		t.Fatalf("err = %v, want ErrUnavailable", err)
	}
}

func TestAWorkerStillStartingIsAnsweredProcessing(t *testing.T) {
	release := make(chan struct{})
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		select {
		case <-release:
		case <-r.Context().Done():
		}
	}))
	t.Cleanup(srv.Close)
	t.Cleanup(func() { close(release) })
	c := NewHTTP(srv.URL)
	c.Wait = 50 * time.Millisecond

	start := time.Now()
	got, err := c.Fit(context.Background(), FitRequest{})
	if err != nil || got == nil || got.Status != "processing" || got.GLBKey != "" {
		t.Fatalf("got %+v, %v; want processing", got, err)
	}
	if time.Since(start) > 2*time.Second {
		t.Fatalf("Fit waited %s past a 50ms wait", time.Since(start))
	}
}

func TestACallersWaitOverridesTheClients(t *testing.T) {
	release := make(chan struct{})
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		select {
		case <-release:
		case <-r.Context().Done():
		}
	}))
	t.Cleanup(srv.Close)
	t.Cleanup(func() { close(release) })
	c := NewHTTP(srv.URL)
	c.Wait = time.Minute

	start := time.Now()
	got, err := c.Fit(WithWait(context.Background(), 50*time.Millisecond), FitRequest{})
	if err != nil || got == nil || got.Status != "processing" {
		t.Fatalf("got %+v, %v; want processing", got, err)
	}
	if time.Since(start) > 2*time.Second {
		t.Fatalf("Fit waited %s past the caller's 50ms wait", time.Since(start))
	}
}

func TestACallerThatGivesUpIsNotAnsweredProcessing(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { <-r.Context().Done() }))
	t.Cleanup(srv.Close)
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	if got, err := NewHTTP(srv.URL).Fit(ctx, FitRequest{}); err == nil {
		t.Fatalf("got %+v; want the caller's cancellation to be an error", got)
	}
}
