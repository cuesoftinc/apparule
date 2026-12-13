package handler

import (
	"errors"
	"log/slog"
	"net/http"
	"strconv"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/proof"
)

// WithProof sets the verifier of the email sign-in code request's proof. With
// none set the request is checked by no one, which is only right while every
// platform's mode is off: any other mode refuses the request with 503, so a
// verifier lost in the wiring fails closed.
func (h *AuthHandler) WithProof(v *proof.Verifier) *AuthHandler {
	h.proof = v
	return h
}

// humanProof is the proof an email code request carries: the platform it names
// and that platform's evidence. Web sends a Turnstile token, Android a Play
// Integrity token (or why it has none), iPhone a challenge from
// POST /api/v1/auth/proof/challenge with its key id and an assertion from the
// key it registered at POST /api/v1/auth/proof/attest.
type humanProof struct {
	Platform  string `json:"platform"`
	Token     string `json:"token"`
	Error     string `json:"error"`
	KeyID     string `json:"key_id"`
	Challenge string `json:"challenge"`
	Assertion string `json:"assertion"`
}

// checkProof runs the proof check for a code request and writes the refusal
// when it does not pass.
func (h *AuthHandler) checkProof(w http.ResponseWriter, r *http.Request, p *humanProof, binding string) bool {
	if h.proof == nil {
		if !h.cfg.HumanProof.Any() {
			return true
		}
		slog.ErrorContext(r.Context(), "human proof check", "event", "human_proof.checked", "outcome", proof.StatusUnverified,
			"decision", "rejected", "reason", proof.ReasonVerifierSetup, "error", "the proof verifier is not wired")
		writeRefusal(w, r, &proof.Refusal{Status: http.StatusServiceUnavailable, Code: proof.CodeUnavailable,
			Message: "We can't check this request right now. Try again in a few minutes."})
		return false
	}
	req := proof.Request{Binding: binding, Source: h.sourceHash(r)}
	if p != nil {
		req.Platform, req.Token, req.ClientError = p.Platform, p.Token, p.Error
		req.KeyID, req.Challenge, req.Assertion = p.KeyID, p.Challenge, p.Assertion
	}
	if _, err := h.proof.Check(r.Context(), req); err != nil {
		writeRefusal(w, r, err)
		return false
	}
	return true
}

// ProofChallenge issues the one-time challenge an iPhone binds its App Attest
// proof to: POST /api/v1/auth/proof/challenge. It answers 200 {challenge,
// expires_in}.
func (h *AuthHandler) ProofChallenge(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	if !h.exchangeAllowed(r, true) {
		writeError(w, http.StatusForbidden, "csrf_rejected", "The sign-in request is not allowed.", nil)
		return
	}
	c, err := h.proof.IssueChallenge(r.Context(), h.sourceHash(r))
	if err != nil {
		writeRefusal(w, r, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"challenge": c.Value, "expires_in": int(c.ExpiresIn / time.Second)})
}

// attestRequest is an iPhone's first proof: its App Attest key and the
// attestation Apple made for it under a challenge from ProofChallenge.
type attestRequest struct {
	KeyID       string `json:"key_id"`
	Challenge   string `json:"challenge"`
	Attestation string `json:"attestation"`
}

// maxAttestBody bounds an attestation body: Apple's object is about 5 KB, 8 KB
// as base64.
const maxAttestBody = 32 << 10

// ProofAttest registers an iPhone's App Attest key: POST
// /api/v1/auth/proof/attest with {key_id, challenge, attestation}. It answers
// 204 once the attestation verifies against Apple's root (or at once while the
// iOS check is off); later code requests carry assertions from that key.
func (h *AuthHandler) ProofAttest(w http.ResponseWriter, r *http.Request) {
	var req attestRequest
	if !h.readJSONBodyLimit(w, r, &req, maxAttestBody) {
		return
	}
	if _, err := h.proof.Attest(r.Context(), proof.Request{
		Platform: proof.IOS, KeyID: req.KeyID, Challenge: req.Challenge, Attestation: req.Attestation, Source: h.sourceHash(r),
	}); err != nil {
		writeRefusal(w, r, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func writeRefusal(w http.ResponseWriter, r *http.Request, err error) {
	var refusal *proof.Refusal
	if !errors.As(err, &refusal) {
		slog.ErrorContext(r.Context(), "human proof check", "error", err)
		writeError(w, http.StatusServiceUnavailable, proof.CodeUnavailable, "We can't check this request right now. Try again in a few minutes.", nil)
		return
	}
	if refusal.RetryAfter > 0 {
		w.Header().Set("Retry-After", strconv.Itoa(int((refusal.RetryAfter+time.Second-1)/time.Second)))
	}
	writeError(w, refusal.Status, refusal.Code, refusal.Message, refusal.Details)
}
