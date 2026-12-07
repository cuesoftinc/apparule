package main

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
)

// The store review address takes the human-proof check every address takes: in
// enforce its code request without a proof is refused before the service, and
// in off or monitor it goes through as any other.
func TestTheReviewAddressTakesTheSameProofCheck(t *testing.T) {
	for mode, want := range map[string]int{config.ProofEnforce: http.StatusForbidden, config.ProofMonitor: http.StatusAccepted, config.ProofOff: http.StatusAccepted} {
		cfg := proofConfig(mode)
		cfg.Auth.ReviewSignInEmail, cfg.Auth.ReviewSignInCode = "appreview@cuesoft.io", "271828"
		for _, addr := range []string{"appreview@cuesoft.io", "AppReview@cuesoft.io", "a@example.com"} {
			sink := &codeSink{}
			h, err := newAuthHandler(cfg, sink, ratelimit.NewMemorySSOStore(), nil, nil, nil)
			if err != nil {
				t.Fatal(err)
			}
			req := httptest.NewRequest(http.MethodPost, "/api/v1/auth/email/code",
				strings.NewReader(`{"email":"`+addr+`","binding":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}`))
			req.Header.Set("Content-Type", "application/json")
			req.Header.Set("Origin", webOrigin)
			rec := httptest.NewRecorder()
			h.EmailCodeRequest(rec, req)
			reached := 0
			if want == http.StatusAccepted {
				reached = 1
			}
			if rec.Code != want || sink.codes != reached || (want == http.StatusForbidden && !strings.Contains(rec.Body.String(), "human_proof_required")) {
				t.Errorf("%s %s: %d %s, %d codes", mode, addr, rec.Code, rec.Body, sink.codes)
			}
		}
	}
}
