package tryon

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"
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
	got, err := c.Fit(context.Background(), FitRequest{PostID: "p", GarmentGLBKey: "g.glb", Wearer: "female", Measures: map[string]float64{"waist": 70.5}, MeasuresHash: "h"})
	if err != nil || got.Status != "ready" || got.GLBKey != "a/b.glb" {
		t.Fatalf("got %+v, %v", got, err)
	}
	if seen.PostID != "p" || seen.GarmentGLBKey != "g.glb" || seen.Wearer != "female" || seen.Measures["waist"] != 70.5 || seen.MeasuresHash != "h" {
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

func TestFakeRecordsCalls(t *testing.T) {
	f := &Fake{}
	if got, _ := f.Fit(context.Background(), FitRequest{PostID: "p", MeasuresHash: "h"}); got.Status != "ready" || got.GLBKey == "" {
		t.Fatalf("default answer %+v", got)
	}
	if len(f.Calls()) != 1 || f.Calls()[0].PostID != "p" {
		t.Fatalf("calls %+v", f.Calls())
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
