package service

import (
	"context"
	"log/slog"
	"net/http"
	"os"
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

// WarmUploadGate is POST /media/warm: it starts the upload gate if it is asleep and says whether it is ready. It
// never fails the caller (the upload itself waits for a starting gate); only its own rate limit answers 429.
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
	started := time.Now()
	wctx, cancel := context.WithTimeout(ctx, gateWarmWait)
	defer cancel()
	ready, err := warmer.Warm(wctx)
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
