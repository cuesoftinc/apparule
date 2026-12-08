package handler

import (
	"errors"
	"log/slog"
	"net/http"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
)

const (
	providerAppleNative     = "apple_native"
	descAppleNativeOff      = "Apple sign-in in the app is not available right now."
	descAppleNativeExpired  = "Apple sign-in expired. Please try again."
	descAppleNativeRejected = "Apple sign-in could not be completed. Please try again."
	maxAppleNativeBody      = 16 << 10
)

type appleNativeStarted struct {
	State     string `json:"state"`
	Nonce     string `json:"nonce"`
	ExpiresIn int    `json:"expires_in"`
}

// appleNativeRequest is what the system sheet gave the app. The name is sent
// only on the first authorization and is not signed.
type appleNativeRequest struct {
	State             string `json:"state"`
	IdentityToken     string `json:"identity_token"`
	AuthorizationCode string `json:"authorization_code"`
	GivenName         string `json:"given_name"`
	FamilyName        string `json:"family_name"`
}

func (h *AuthHandler) appleNativeOn() bool { return h.apple != nil && h.apple.NativeEnabled() }

// AppleNativeStart opens a native Sign in with Apple:
// POST /api/v1/auth/sso/apple/native/start answers 200 {state, nonce,
// expires_in}. The start is metered and reserved exactly as the web start is,
// and the nonce the app hands the system sheet is kept in a single-use state.
func (h *AuthHandler) AppleNativeStart(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	if !h.exchangeAllowed(r, true) {
		writeError(w, http.StatusForbidden, "csrf_rejected", "The sign-in request is not allowed.", nil)
		return
	}
	if !h.appleNativeOn() {
		writeError(w, http.StatusServiceUnavailable, "apple_native_unavailable", descAppleNativeOff, nil)
		return
	}
	state, err := randomURLToken()
	if err != nil {
		slog.ErrorContext(r.Context(), "apple native start: generate state", "error", err)
		writeError(w, http.StatusInternalServerError, "sso_start_failed", descAppleStartFailed, nil)
		return
	}
	sourceHash := h.sourceHash(r)
	a := h.cfg.Auth
	allowed, err := h.store.AllowSSOStart(r.Context(), sourceHash, state, time.Now(), ratelimit.SSOStartLimits{
		RateWindow:    ssoStartRateWindow,
		StateTTL:      ssoStateTTL,
		SourceRate:    a.StartSourceRate,
		GlobalRate:    a.StartGlobalRate,
		SourcePending: a.StartSourcePending,
		GlobalPending: a.StartGlobalPending,
	})
	if err != nil {
		slog.ErrorContext(r.Context(), "apple native start: reserve start", "error", err)
		writeError(w, http.StatusServiceUnavailable, "sso_unavailable", descAppleStartFailed, nil)
		return
	}
	if !allowed {
		w.Header().Set("Retry-After", "60")
		writeError(w, http.StatusTooManyRequests, "rate_limited", descRateLimited, nil)
		return
	}
	nonce, err := randomURLToken()
	if err != nil {
		h.release(r.Context(), sourceHash, state)
		slog.ErrorContext(r.Context(), "apple native start: generate nonce", "error", err)
		writeError(w, http.StatusInternalServerError, "sso_start_failed", descAppleStartFailed, nil)
		return
	}
	// CodeVerifier only marks the record as one this service wrote.
	rec := ssoState{Provider: providerAppleNative, Nonce: nonce, CodeVerifier: state, SourceHash: sourceHash}
	if err := h.store.Set(r.Context(), state, rec, ssoStateTTL); err != nil {
		h.release(r.Context(), sourceHash, state)
		slog.ErrorContext(r.Context(), "apple native start: store state", "error", err)
		writeError(w, http.StatusServiceUnavailable, "sso_unavailable", descAppleStartFailed, nil)
		return
	}
	writeJSON(w, http.StatusOK, appleNativeStarted{State: state, Nonce: nonce, ExpiresIn: int(ssoStateTTL / time.Second)})
}

// AppleNativeFinish signs in with what the system sheet returned:
// POST /api/v1/auth/sso/apple/native with {state, identity_token,
// authorization_code, given_name, family_name}. The state is taken once, so a
// token can never be presented twice; the identity token must name a bundle
// id and carry the state's nonce; the code is redeemed as that bundle id so
// the refresh token can be revoked at deletion. It answers as the emailed
// code's verify does: the session token in the body and the session cookie.
func (h *AuthHandler) AppleNativeFinish(w http.ResponseWriter, r *http.Request) {
	var req appleNativeRequest
	if !h.readJSONBodyLimit(w, r, &req, maxAppleNativeBody) {
		return
	}
	if !h.appleNativeOn() {
		writeError(w, http.StatusServiceUnavailable, "apple_native_unavailable", descAppleNativeOff, nil)
		return
	}
	if !isURLToken(req.State) || req.IdentityToken == "" || req.AuthorizationCode == "" {
		writeError(w, http.StatusBadRequest, "invalid_request", descInvalidRequest, nil)
		return
	}
	var rec ssoState
	if err := h.store.Take(r.Context(), req.State, &rec); err != nil {
		if !errors.Is(err, ratelimit.ErrStateMiss) {
			slog.ErrorContext(r.Context(), "apple native: load state", "error", err)
		}
		writeError(w, http.StatusUnauthorized, "expired_state", descAppleNativeExpired, nil)
		return
	}
	h.release(r.Context(), rec.SourceHash, req.State)
	if rec.Provider != providerAppleNative || rec.Nonce == "" {
		slog.WarnContext(r.Context(), "apple native: state from another flow", "provider", rec.Provider)
		writeError(w, http.StatusUnauthorized, "invalid_state", descAppleNativeExpired, nil)
		return
	}

	identity, bundleID, err := h.apple.VerifyNativeIDToken(r.Context(), req.IdentityToken, rec.Nonce)
	if err != nil {
		slog.ErrorContext(r.Context(), "apple native: verify identity token", "error", err)
		writeError(w, http.StatusUnauthorized, "apple_token_invalid", descAppleNativeRejected, nil)
		return
	}
	tokens, err := h.apple.ExchangeNativeCode(r.Context(), bundleID, req.AuthorizationCode)
	if err != nil {
		slog.ErrorContext(r.Context(), "apple native: exchange code", "error", err)
		writeError(w, http.StatusUnauthorized, "sso_failed", descAppleNativeRejected, nil)
		return
	}
	exchanged, err := h.apple.VerifyExchangedIDToken(r.Context(), tokens.IDToken, bundleID)
	if err != nil || exchanged.Sub != identity.Sub {
		h.svc.DropAppleToken(r.Context(), tokens.RefreshToken) // never kept for an identity that failed
		slog.ErrorContext(r.Context(), "apple native: exchanged token does not match", "error", err)
		writeError(w, http.StatusUnauthorized, "apple_token_invalid", descAppleNativeRejected, nil)
		return
	}
	identity.RefreshToken = tokens.RefreshToken
	identity.Name = appleDisplayName(req.GivenName, req.FamilyName)

	accountID, err := h.svc.SignInApple(r.Context(), identity)
	if err != nil {
		slog.ErrorContext(r.Context(), "apple native: sign in", "error", err)
		code, message := signInFailure(err, descAppleNativeRejected)
		status := http.StatusUnauthorized
		switch {
		case errors.Is(err, auth.ErrAccountDisabled):
			status = http.StatusForbidden
		case errors.Is(err, auth.ErrAppleAccountConflict):
			status = http.StatusConflict
		}
		writeError(w, status, code, message, nil)
		return
	}
	token, err := h.svc.IssueSession(r.Context(), accountID)
	if err != nil {
		slog.ErrorContext(r.Context(), "apple native: issue session", "error", err)
		writeError(w, http.StatusServiceUnavailable, "sso_unavailable", descAppleNativeRejected, nil)
		return
	}
	ttl := h.cfg.Auth.JWTAccessTTL
	http.SetCookie(w, h.cookie(h.cfg.Auth.SessionCookieName, token, int(ttl/time.Second)))
	writeJSON(w, http.StatusOK, loginResponse{AccessToken: token, ExpiresIn: int(ttl / time.Second)})
}
