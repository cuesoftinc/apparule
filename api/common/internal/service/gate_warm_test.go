package service

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

// The warm call asks the gate's /ready (which is what starts a stopped instance on Cloud Run) and never fails the
// caller: a gate that is still starting answers ready false.
func TestWarmUploadGateAsksTheGateAndNeverFails(t *testing.T) {
	ready := false
	var path string
	gate := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		path = r.URL.Path
		if !ready {
			w.WriteHeader(http.StatusServiceUnavailable)
		}
	}))
	defer gate.Close()
	s := &Services{Ads: AdsDeps{Policy: NewAdPolicyHTTP(gate.URL)}}
	p := &Principal{AccountID: "a"}

	out, err := s.WarmUploadGate(context.Background(), p)
	if err != nil || out["ready"] || path != "/ready" {
		t.Fatalf("starting gate: %v %v asked %q; want ready false from /ready", out, err, path)
	}
	ready = true
	if out, err := s.WarmUploadGate(context.Background(), p); err != nil || !out["ready"] {
		t.Fatalf("ready gate: %v %v; want ready true", out, err)
	}
	gate.Close()
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	if out, err := s.WarmUploadGate(ctx, p); err != nil || out["ready"] {
		t.Fatalf("gate away: %v %v; want ready false and no error", out, err)
	}
}
