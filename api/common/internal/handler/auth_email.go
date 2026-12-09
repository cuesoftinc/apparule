package handler

import (
	"context"
	"errors"
	"io"
	"log/slog"
	"mime"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// verifyWindow is the span the verify call limits count over.
const verifyWindow = time.Hour

// Binding is a secret the client makes for the code it asks for and sends again
// to use it: nobody else can try that code.
type emailCodeRequest struct {
	Email   string      `json:"email"`
	Binding string      `json:"binding"`
	Proof   *humanProof `json:"proof"`
}

type emailVerifyRequest struct {
	Email   string `json:"email"`
	Code    string `json:"code"`
	Binding string `json:"binding"`
}

type emailCodeSent struct {
	ExpiresIn   int `json:"expires_in"`
	ResendAfter int `json:"resend_after"`
}

// maxCodeRequestBody bounds a code request: the proof it carries may hold a
// Play Integrity token of up to 16 KiB (the proof package's own cap), which a
// default body would refuse in every mode.
const maxCodeRequestBody = 32 << 10

// readJSONBody reads a small JSON body for a sign-in call from an allowed origin.
func (h *AuthHandler) readJSONBody(w http.ResponseWriter, r *http.Request, dst any) bool {
	return h.readJSONBodyLimit(w, r, dst, 4096)
}

// readJSONBodyLimit is readJSONBody for a body of up to limit bytes.
func (h *AuthHandler) readJSONBodyLimit(w http.ResponseWriter, r *http.Request, dst any, limit int64) bool {
	w.Header().Set("Cache-Control", "no-store")
	if !h.exchangeAllowed(r, true) {
		writeError(w, http.StatusForbidden, "csrf_rejected", "The sign-in request is not allowed.", nil)
		return false
	}
	body, err := io.ReadAll(http.MaxBytesReader(w, r.Body, limit))
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_body", descInvalidRequest, nil)
		return false
	}
	mediaType, params, mtErr := mime.ParseMediaType(r.Header.Get("Content-Type"))
	charset, hasCharset := params["charset"]
	if mtErr != nil || mediaType != "application/json" || (hasCharset && !strings.EqualFold(charset, "utf-8")) {
		writeError(w, http.StatusBadRequest, "invalid_body", descInvalidRequest, nil)
		return false
	}
	if err := decodeSingleJSON(body, dst); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_body", descInvalidRequest, nil)
		return false
	}
	return true
}

// EmailCodeRequest sends a one-time sign-in code: POST /api/v1/auth/email/code
// with {email, binding, proof}. The proof is checked first, as the platform's
// mode says (flows/auth.md). It answers 202 whether or not the address has an
// account.
func (h *AuthHandler) EmailCodeRequest(w http.ResponseWriter, r *http.Request) {
	var req emailCodeRequest
	if !h.readJSONBodyLimit(w, r, &req, maxCodeRequestBody) {
		return
	}
	if !h.checkProof(w, r, req.Proof, req.Binding) {
		if h.cfg.Auth.IsReviewSignInEmail(auth.NormalizeEmail(req.Email)) {
			service.AuditReviewRequestRefused(r.Context(), service.ReviewRefusalHumanProof, h.sourceHash(r))
		}
		return
	}
	if err := h.svc.RequestEmailCode(r.Context(), req.Email, req.Binding, h.sourceHash(r)); err != nil {
		fail(w, r, err)
		return
	}
	a := h.cfg.Auth
	writeJSON(w, http.StatusAccepted, emailCodeSent{ExpiresIn: int(a.EmailCodeTTL / time.Second), ResendAfter: int(a.EmailCodeResendGap / time.Second)})
}

// EmailCodeVerify signs in with a code: POST /api/v1/auth/email/verify with
// {email, code, binding}. It answers as the handoff exchange does: the session
// token in the body and in the session cookie. A wrong code, or the wrong
// binding, answers 401. Every call is counted against its source when it is
// admitted and a right code gives the count back, so a source that has
// EMAIL_VERIFY_SOURCE_HOURLY_LIMIT calls this hour that did not redeem a code,
// however many arrived at once, or a service that has taken
// EMAIL_VERIFY_GLOBAL_HOURLY_LIMIT calls, is refused with 429 before the
// database; a right code from any other source still redeems.
func (h *AuthHandler) EmailCodeVerify(w http.ResponseWriter, r *http.Request) {
	var req emailVerifyRequest
	if !h.readJSONBody(w, r, &req) {
		return
	}
	a := h.cfg.Auth
	now := time.Now()
	source := h.sourceHash(r)
	limits := ratelimit.VerifyLimits{Window: verifyWindow, SourceMax: a.EmailVerifySourceHour, GlobalMax: a.EmailVerifyGlobalHour}
	allowed, err := h.store.AllowVerify(r.Context(), source, now, limits)
	if err != nil {
		slog.ErrorContext(r.Context(), "email code verify: count call", "error", err)
		writeError(w, http.StatusServiceUnavailable, "email_unavailable", "Email sign-in is not available right now", nil)
		return
	}
	if !allowed {
		if a.IsReviewSignInEmail(auth.NormalizeEmail(req.Email)) {
			service.AuditReviewFailed(r.Context(), service.ReviewFailedVerifyLimit)
		}
		wait := verifyWindow - time.Duration(now.UnixNano())%verifyWindow
		w.Header().Set("Retry-After", strconv.Itoa(int(wait/time.Second)+1))
		writeError(w, http.StatusTooManyRequests, "rate_limited", descRateLimited, nil)
		return
	}
	token, err := h.svc.VerifyEmailCode(r.Context(), req.Email, req.Code, req.Binding)
	if !errors.Is(err, auth.ErrEmailCodeInvalid) { // the call was counted at admission; only a wrong code keeps it
		if refundErr := h.store.RefundVerify(context.WithoutCancel(r.Context()), source, now, limits); refundErr != nil {
			slog.ErrorContext(r.Context(), "email code verify: refund call", "error", refundErr)
		}
	}
	switch {
	case errors.Is(err, auth.ErrEmailCodeInvalid):
		writeError(w, http.StatusUnauthorized, "code_invalid", "That code is wrong or has expired. Ask for a new one.", nil)
		return
	case errors.Is(err, auth.ErrAccountDisabled):
		writeError(w, http.StatusForbidden, "account_disabled", "This account has been disabled. Contact support if this is unexpected.", nil)
		return
	case err != nil:
		slog.ErrorContext(r.Context(), "email code verify", "error", err)
		fail(w, r, err)
		return
	}
	ttl := a.JWTAccessTTL
	http.SetCookie(w, h.cookie(a.SessionCookieName, token, int(ttl/time.Second)))
	writeJSON(w, http.StatusOK, loginResponse{AccessToken: token, ExpiresIn: int(ttl / time.Second)})
}

type phoneCodeRequest struct {
	Phone   string      `json:"phone"`
	Binding string      `json:"binding"`
	Proof   *humanProof `json:"proof"`
}

type phoneVerifyRequest struct {
	Phone   string `json:"phone"`
	Code    string `json:"code"`
	Binding string `json:"binding"`
}

// PhoneCodeRequest texts a one-time sign-in code: POST /api/v1/auth/phone/code
// with {phone, binding, proof}. It answers 202 whether or not the number has
// an account.
func (h *AuthHandler) PhoneCodeRequest(w http.ResponseWriter, r *http.Request) {
	var req phoneCodeRequest
	if !h.readJSONBodyLimit(w, r, &req, maxCodeRequestBody) {
		return
	}
	if !h.checkProof(w, r, req.Proof, req.Binding) {
		return
	}
	if err := h.svc.RequestPhoneCode(r.Context(), req.Phone, req.Binding, h.sourceHash(r)); err != nil {
		fail(w, r, err)
		return
	}
	a := h.cfg.Auth
	writeJSON(w, http.StatusAccepted, emailCodeSent{ExpiresIn: int(a.EmailCodeTTL / time.Second), ResendAfter: int(a.EmailCodeResendGap / time.Second)})
}

// PhoneCodeVerify signs in with a texted code: POST /api/v1/auth/phone/verify
// with {phone, code, binding}; it answers as the email verify does.
func (h *AuthHandler) PhoneCodeVerify(w http.ResponseWriter, r *http.Request) {
	var req phoneVerifyRequest
	if !h.readJSONBody(w, r, &req) {
		return
	}
	a := h.cfg.Auth
	now := time.Now()
	source := h.sourceHash(r)
	limits := ratelimit.VerifyLimits{Window: verifyWindow, SourceMax: a.EmailVerifySourceHour, GlobalMax: a.EmailVerifyGlobalHour}
	allowed, err := h.store.AllowVerify(r.Context(), source, now, limits)
	if err != nil {
		slog.ErrorContext(r.Context(), "phone code verify: count call", "error", err)
		writeError(w, http.StatusServiceUnavailable, "phone_unavailable", "Phone sign-in is not available right now", nil)
		return
	}
	if !allowed {
		wait := verifyWindow - time.Duration(now.UnixNano())%verifyWindow
		w.Header().Set("Retry-After", strconv.Itoa(int(wait/time.Second)+1))
		writeError(w, http.StatusTooManyRequests, "rate_limited", descRateLimited, nil)
		return
	}
	token, err := h.svc.VerifyPhoneCode(r.Context(), req.Phone, req.Code, req.Binding)
	if !errors.Is(err, auth.ErrEmailCodeInvalid) {
		if refundErr := h.store.RefundVerify(context.WithoutCancel(r.Context()), source, now, limits); refundErr != nil {
			slog.ErrorContext(r.Context(), "phone code verify: refund call", "error", refundErr)
		}
	}
	switch {
	case errors.Is(err, auth.ErrEmailCodeInvalid):
		writeError(w, http.StatusUnauthorized, "code_invalid", "That code is wrong or has expired. Ask for a new one.", nil)
		return
	case errors.Is(err, auth.ErrAccountDisabled):
		writeError(w, http.StatusForbidden, "account_disabled", "This account has been disabled. Contact support if this is unexpected.", nil)
		return
	case err != nil:
		fail(w, r, err)
		return
	}
	ttl := a.JWTAccessTTL
	http.SetCookie(w, h.cookie(a.SessionCookieName, token, int(ttl/time.Second)))
	writeJSON(w, http.StatusOK, loginResponse{AccessToken: token, ExpiresIn: int(ttl / time.Second)})
}
