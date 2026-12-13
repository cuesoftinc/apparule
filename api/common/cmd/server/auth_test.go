package main

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/proof"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

const webOrigin = "https://app.example.com"

func proofConfig(mode string) *config.Config {
	cfg := &config.Config{WebURL: webOrigin, CORSOrigins: []string{webOrigin}}
	cfg.HumanProof = config.HumanProof{
		TurnstileMode: mode, TurnstileSecret: "s", TurnstileHostnames: []string{"app.example.com"},
		PlayIntegrityMode: config.ProofOff, AppAttestMode: config.ProofOff, AppAttestEnvironment: config.AppAttestProduction, SourceHourly: 120,
	}
	return cfg
}

func codeRequest(t *testing.T, mode string) *httptest.ResponseRecorder {
	t.Helper()
	h, err := newAuthHandler(proofConfig(mode), nil, ratelimit.NewMemorySSOStore(), nil, nil, nil)
	if err != nil {
		t.Fatal(err)
	}
	req := httptest.NewRequest(http.MethodPost, "/api/v1/auth/email/code",
		strings.NewReader(`{"email":"a@example.com","binding":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}`))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Origin", webOrigin)
	rec := httptest.NewRecorder()
	h.EmailCodeRequest(rec, req)
	return rec
}

// The real server's handler is built through newAuthHandler: a code request
// without a proof is refused in enforce and never reaches the service (nil here).
func TestTheServersAuthHandlerChecksTheProofItsSettingsAsk(t *testing.T) {
	rec := codeRequest(t, config.ProofEnforce)
	if rec.Code != http.StatusForbidden || !strings.Contains(rec.Body.String(), "human_proof_required") {
		t.Fatalf("%d %s", rec.Code, rec.Body)
	}
}

// codeSink takes the one call a code request makes after its proof passed.
type codeSink struct {
	handler.AuthService
	codes int
}

func (c *codeSink) RequestEmailCode(context.Context, string, string, string) error {
	c.codes++
	return nil
}

func TestTheServersAuthHandlerLetsARequestThroughWhenItsModesAreOffOrMonitor(t *testing.T) {
	for _, mode := range []string{config.ProofOff, config.ProofMonitor} {
		sink := &codeSink{}
		h, err := newAuthHandler(proofConfig(mode), sink, ratelimit.NewMemorySSOStore(), nil, nil, nil)
		if err != nil {
			t.Fatal(err)
		}
		req := httptest.NewRequest(http.MethodPost, "/api/v1/auth/email/code",
			strings.NewReader(`{"email":"a@example.com","binding":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}`))
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("Origin", webOrigin)
		rec := httptest.NewRecorder()
		h.EmailCodeRequest(rec, req)
		if rec.Code != http.StatusAccepted || sink.codes != 1 {
			t.Fatalf("%s: %d %s, %d codes", mode, rec.Code, rec.Body, sink.codes)
		}
	}
}

func TestTheServerRefusesToStartWithAVerifierThatIsNotTheOneItsSettingsDescribe(t *testing.T) {
	orig := buildVerifier
	t.Cleanup(func() { buildVerifier = orig })
	for name, build := range map[string]func(config.HumanProof, *repository.DB, proof.Challenges, ratelimit.ProofGuard) *proof.Verifier{
		"none": func(config.HumanProof, *repository.DB, proof.Challenges, ratelimit.ProofGuard) *proof.Verifier {
			return nil
		},
		"every mode off": func(c config.HumanProof, db *repository.DB, ch proof.Challenges, g ratelimit.ProofGuard) *proof.Verifier {
			c.TurnstileMode = config.ProofOff
			return orig(c, db, ch, g)
		},
		"another hour cap": func(c config.HumanProof, db *repository.DB, ch proof.Challenges, g ratelimit.ProofGuard) *proof.Verifier {
			c.SourceHourly++
			return orig(c, db, ch, g)
		},
	} {
		buildVerifier = build
		h, err := newAuthHandler(proofConfig(config.ProofEnforce), nil, ratelimit.NewMemorySSOStore(), nil, nil, nil)
		if err == nil || h != nil || !strings.Contains(err.Error(), "human proof") {
			t.Fatalf("%s: handler %v, err %v", name, h, err)
		}
	}
}
