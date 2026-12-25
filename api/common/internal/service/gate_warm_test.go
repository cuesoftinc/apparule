package service

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

func resetGateWarm() { gateWarm = gateWarmState{} }

type fakeClock struct{ t time.Time }

func (c *fakeClock) now() time.Time { return c.t }

// The warm call asks the gate's /ready (which is what starts a stopped instance on Cloud Run) and never fails the
// caller: a gate that is still starting answers ready false.
func TestWarmUploadGateAsksTheGateAndNeverFails(t *testing.T) {
	resetGateWarm()
	defer resetGateWarm()
	ready := false
	asked := 0
	var path string
	gate := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		path = r.URL.Path
		asked++
		if !ready {
			w.WriteHeader(http.StatusServiceUnavailable)
		}
	}))
	defer gate.Close()
	clock := &fakeClock{t: time.Date(2026, 12, 25, 22, 0, 0, 0, time.UTC)}
	s := &Services{Ads: AdsDeps{Policy: NewAdPolicyHTTP(gate.URL)}, Now: clock.now}
	p := &Principal{AccountID: "a"}

	out, err := s.WarmUploadGate(context.Background(), p)
	if err != nil || out["ready"] || path != "/ready" || asked != 1 {
		t.Fatalf("starting gate: %v %v asked %q %d times; want ready false from one /ready", out, err, path, asked)
	}
	// A second screen opening while the gate starts sends nothing: one wake per gateWarmEvery across callers.
	clock.t = clock.t.Add(time.Minute)
	if out, err := s.WarmUploadGate(context.Background(), &Principal{AccountID: "b"}); err != nil || out["ready"] || asked != 1 {
		t.Fatalf("while starting: %v %v asked %d; want ready false and no second wake", out, err, asked)
	}
	ready = true
	clock.t = clock.t.Add(gateWarmEvery)
	if out, err := s.WarmUploadGate(context.Background(), p); err != nil || !out["ready"] || asked != 2 {
		t.Fatalf("ready gate: %v %v asked %d; want ready true", out, err, asked)
	}
	// Warm: nothing is sent while the last ready answer is fresh.
	clock.t = clock.t.Add(gateWarmFresh - time.Second)
	if out, err := s.WarmUploadGate(context.Background(), p); err != nil || !out["ready"] || asked != 2 {
		t.Fatalf("warm gate: %v %v asked %d; want ready true and no call", out, err, asked)
	}
	gate.Close()
	clock.t = clock.t.Add(gateWarmFresh + gateWarmEvery)
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	if out, err := s.WarmUploadGate(ctx, p); err != nil || out["ready"] {
		t.Fatalf("gate away: %v %v; want ready false and no error", out, err)
	}
}
