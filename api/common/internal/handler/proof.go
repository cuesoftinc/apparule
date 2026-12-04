package handler

import (
	"errors"
	"log/slog"
	"net/http"
	"strconv"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/proof"
)

// WithProof turns the email sign-in code request's proof on; without it the
// request is not checked.
func (h *AuthHandler) WithProof(v *proof.Verifier) *AuthHandler {
	h.proof = v
	return h
}

// humanProof is the proof an email code request carries: the platform it names
// and that platform's evidence. Web sends a Turnstile token, Android a Play
// Integrity token (or why it has none), iPhone a challenge from
// POST /api/v1/auth/proof/challenge with its key id and an attestation, the
// first time, or an assertion after.
type humanProof struct {
	Platform    string `json:"platform"`
	Token       string `json:"token"`
	Error       string `json:"error"`
	KeyID       string `json:"key_id"`
	Challenge   string `json:"challenge"`
	Attestation string `json:"attestation"`
	Assertion   string `json:"assertion"`
}

// checkProof runs the proof check for a code request and writes the refusal
// when it does not pass.
func (h *AuthHandler) checkProof(w http.ResponseWriter, r *http.Request, p *humanProof, binding string) bool {
	if h.proof == nil {
		return true
	}
	req := proof.Request{Binding: binding, Source: h.sourceHash(r)}
	if p != nil {
		req.Platform, req.Token, req.ClientError = p.Platform, p.Token, p.Error
		req.KeyID, req.Challenge, req.Attestation, req.Assertion = p.KeyID, p.Challenge, p.Attestation, p.Assertion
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

func writeRefusal(w http.ResponseWriter, r *http.Request, err error) {
	var refusal *proof.Refusal
	if !errors.As(err, &refusal) {
		slog.ErrorContext(r.Context(), "human proof check", "error", err)
		writeError(w, http.StatusServiceUnavailable, proof.CodeUnavailable, "We can't check this request right now. Try again in a few minutes.", nil)
		return
	}
	if refusal.RetryAfter > 0 {
		w.Header().Set("Retry-After", strconv.Itoa(int(refusal.RetryAfter/time.Second)))
	}
	writeError(w, refusal.Status, refusal.Code, refusal.Message, refusal.Details)
}
