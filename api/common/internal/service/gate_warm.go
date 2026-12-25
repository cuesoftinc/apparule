package service

import (
	"context"
	"log/slog"
	"net/http"
	"os"
	"sync"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
)

// GateWarmer starts the upload gate (api/moderation) ahead of an upload: it scales to zero, and a cold start takes
// one to two minutes, so the apps ask for it when a composer, camera or Measure opens.
type GateWarmer interface {
	// Warm asks the gate whether it is ready; the asking is what starts a stopped instance.
	Warm(ctx context.Context) (ready bool, err error)
}

// gateWarmWait is how long a warm call waits for the gate: long enough that the request reaches Cloud Run, which
// then starts the instance whatever the caller does; a ready gate answers well inside it.
const gateWarmWait = 8 * time.Second

// Warm is GET /ready on the gate, signed like the ad policy call.
func (a *AdPolicyHTTP) Warm(ctx context.Context) (bool, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, a.BaseURL+"/ready", nil)
	if err != nil {
		return false, err
	}
	if os.Getenv("K_SERVICE") != "" || os.Getenv("CLOUD_RUN_JOB") != "" {
		token, err := a.idToken(ctx)
		if err != nil {
			return false, err
		}
		req.Header.Set("Authorization", "Bearer "+token)
	}
	resp, err := a.Client.Do(req)
	if err != nil {
		return false, err
	}
	defer resp.Body.Close()
	return resp.StatusCode == http.StatusOK, nil
}

// gateWarmFresh: a gate that answered ready this recently is warm (Cloud Run keeps an idle instance about 15
// minutes), so a warm call does nothing. gateWarmEvery: at most one wake goes out in this long across every caller,
// longer than a cold start (about 95 s in production, 21-25 Dec 2026), so a starting gate is never asked twice and
// Cloud Run is never pushed to start a second instance for it.
const (
	gateWarmFresh = 5 * time.Minute
	gateWarmEvery = 3 * time.Minute
)

// gateWarmState is this instance's memory of the last wake; the global limit in the rate limiter covers every instance.
type gateWarmState struct {
	mu        sync.Mutex
	lastReady time.Time
	lastSent  time.Time
}

var gateWarm gateWarmState

// WarmUploadGate is POST /media/warm, for a signed-in account: it starts the upload gate if it is asleep and says
// whether it is ready. The apps call it without waiting when a composer, camera or Measure opens. It does nothing when
// the gate answered ready in the last gateWarmFresh or a wake went out in the last gateWarmEvery (here or, through the
// shared limiter, on any instance), so real traffic costs at most one wake every three minutes. It never fails the
// caller (the upload itself waits for a starting gate); only the account's own rate limit answers 429.
func (s *Services) WarmUploadGate(ctx context.Context, p *Principal) (map[string]bool, error) {
	if err := s.take(ctx, p, ratelimit.Rule{Name: "gate_warm", Max: 10, Window: time.Minute}); err != nil {
		return nil, err
	}
	if s.Ads.Policy == nil {
		return map[string]bool{"ready": true}, nil
	}
	warmer, ok := s.Ads.Policy.(GateWarmer)
	if !ok {
		return map[string]bool{"ready": true}, nil
	}
	now := time.Now
	if s.Now != nil {
		now = s.Now
	}
	gateWarm.mu.Lock()
	switch {
	case now().Sub(gateWarm.lastReady) < gateWarmFresh:
		gateWarm.mu.Unlock()
		return map[string]bool{"ready": true}, nil
	case now().Sub(gateWarm.lastSent) < gateWarmEvery:
		gateWarm.mu.Unlock()
		return map[string]bool{"ready": false}, nil
	}
	gateWarm.lastSent = now()
	gateWarm.mu.Unlock()
	if ok, _ := s.Limiter.Take(ctx, "gate_warm:all", 1, ratelimit.Rule{Name: "gate_warm_all", Max: 1, Window: gateWarmEvery}); !ok {
		return map[string]bool{"ready": false}, nil
	}
	started := time.Now()
	wctx, cancel := context.WithTimeout(ctx, gateWarmWait)
	defer cancel()
	ready, err := warmer.Warm(wctx)
	if ready {
		gateWarm.mu.Lock()
		gateWarm.lastReady = now()
		gateWarm.mu.Unlock()
	}
	slog.InfoContext(ctx, "upload gate warmed", "step", "gate_warm", "ready", ready, "ms", time.Since(started).Milliseconds(),
		"error", errString(err))
	return map[string]bool{"ready": ready}, nil
}

func errString(err error) string {
	if err == nil {
		return ""
	}
	return err.Error()
}
