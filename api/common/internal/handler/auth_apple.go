package handler

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"mime"
	"net/http"
	"net/url"
	"strings"
	"time"
	"unicode"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
)

const (
	descAppleStartFailed = "Apple sign-in could not be started. Please try again."
	descAppleUnavailable = "Apple sign-in is not available right now."
	descAppleFailed      = "Apple sign-in could not be completed. Please try again."
	descAppleCancelled   = "Apple sign-in was cancelled."
	descAppleNoCode      = "Apple did not return an authorization code. Please try again."
	maxApplePostBytes    = 1 << 16
	maxNameRunes         = 60
)

// AppleClient is the Apple side of the sign-in.
type AppleClient interface {
	AuthorizeURL(state, nonce string) string
	ExchangeCode(ctx context.Context, code string) (*auth.AppleTokens, error)
	VerifyIDToken(ctx context.Context, raw, nonce string) (*auth.AppleIdentity, error)
	// The native flow: the system sheet's identity token and code, issued to
	// one of the app bundle ids.
	NativeEnabled() bool
	VerifyNativeIDToken(ctx context.Context, raw, nonce string) (*auth.AppleIdentity, string, error)
	ExchangeNativeCode(ctx context.Context, bundleID, code string) (*auth.AppleTokens, error)
	VerifyExchangedIDToken(ctx context.Context, raw, bundleID string) (*auth.AppleIdentity, error)
}

// AppleLogin starts Sign in with Apple: GET /api/v1/auth/sso/apple?cv=<challenge>.
// The challenge is required on every client: Apple posts back cross-site, so
// the verifier only the starting client holds is what binds the finish to it.
func (h *AuthHandler) AppleLogin(w http.ResponseWriter, r *http.Request) {
	if h.apple == nil {
		w.Header().Set("Cache-Control", "no-store")
		h.startError(w, r, http.StatusServiceUnavailable, "apple_unavailable", descAppleUnavailable)
		return
	}
	if !isURLToken(r.URL.Query().Get("cv")) {
		w.Header().Set("Cache-Control", "no-store")
		h.startError(w, r, http.StatusBadRequest, "challenge_required", "Apple sign-in must start with ?cv=<challenge>.")
		return
	}
	sameSite := http.SameSiteLaxMode
	if h.cfg.SecureCookies() {
		sameSite = http.SameSiteNoneMode // the callback is a cross-site POST from Apple
	}
	h.beginSSO(w, r, ssoStart{
		provider:       providerApple,
		startError:     descAppleStartFailed,
		needNonce:      true,
		cookieSameSite: sameSite,
		callbackURI:    h.cfg.Auth.AppleRedirectURI,
		redirect: func(state, nonce, _ string) string {
			return h.apple.AuthorizeURL(state, nonce)
		},
	})
}

// AppleCallback finishes the Apple leg: POST /api/v1/auth/sso/apple/callback,
// the form Apple posts back (response_mode=form_post).
func (h *AuthHandler) AppleCallback(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	if h.apple == nil {
		h.redirectError(w, r, "", "apple_unavailable", descAppleUnavailable)
		return
	}
	mediaType, _, err := mime.ParseMediaType(r.Header.Get("Content-Type"))
	if err != nil || mediaType != "application/x-www-form-urlencoded" {
		h.redirectError(w, r, "", "invalid_state", descInvalidState)
		return
	}
	r.Body = http.MaxBytesReader(w, r.Body, maxApplePostBytes)
	if err := r.ParseForm(); err != nil {
		h.redirectError(w, r, "", "invalid_state", descInvalidState)
		return
	}
	form := r.PostForm

	stateCookie, err := r.Cookie(h.cfg.Auth.OAuthStateCookie)
	if err != nil || stateCookie.Value == "" {
		h.redirectError(w, r, "", "missing_state", descMissingState)
		return
	}
	formState := form.Get("state")
	if formState == "" || formState != stateCookie.Value {
		h.redirectError(w, r, "", "invalid_state", descInvalidState)
		return
	}
	h.clearStateCookie(w, h.cfg.Auth.AppleRedirectURI)

	if oauthErr := form.Get("error"); oauthErr != "" {
		rec := h.discardState(r.Context(), formState)
		code, description := "oauth_failed", descAppleFailed
		if oauthErr == "user_cancelled_authorize" || oauthErr == "access_denied" {
			code, description = "access_denied", descAppleCancelled
		}
		slog.InfoContext(r.Context(), "apple sign-in rejected by provider", "provider_error", oauthErr)
		h.redirectError(w, r, rec.ReturnTo, code, description)
		return
	}
	authCode := form.Get("code")
	if authCode == "" {
		rec := h.discardState(r.Context(), formState)
		h.redirectError(w, r, rec.ReturnTo, "missing_code", descAppleNoCode)
		return
	}

	var rec ssoState
	if err := h.store.Take(r.Context(), formState, &rec); err != nil || rec.CodeVerifier == "" {
		if err != nil && !errors.Is(err, ratelimit.ErrStateMiss) {
			slog.ErrorContext(r.Context(), "apple callback: load state", "error", err)
		}
		h.redirectError(w, r, "", "expired_state", descExpiredState)
		return
	}
	h.release(r.Context(), rec.SourceHash, formState)
	if rec.Provider != providerApple || rec.Nonce == "" || rec.Challenge == "" {
		h.redirectError(w, r, "", "invalid_state", descInvalidState)
		return
	}

	tokens, err := h.apple.ExchangeCode(r.Context(), authCode)
	if err != nil {
		slog.ErrorContext(r.Context(), "apple callback: exchange code", "error", err)
		h.redirectError(w, r, rec.ReturnTo, "sso_failed", descAppleFailed)
		return
	}
	identity, err := h.apple.VerifyIDToken(r.Context(), tokens.IDToken, rec.Nonce)
	if err != nil {
		h.svc.DropAppleToken(r.Context(), tokens.RefreshToken) // never kept for an identity that failed
		slog.ErrorContext(r.Context(), "apple callback: verify identity token", "error", err)
		h.redirectError(w, r, rec.ReturnTo, "sso_failed", descAppleFailed)
		return
	}
	identity.RefreshToken = tokens.RefreshToken
	identity.Name = appleUserName(form.Get("user"))

	accountID, err := h.svc.SignInApple(r.Context(), identity)
	if err != nil {
		slog.ErrorContext(r.Context(), "apple callback: sign in", "error", err)
		code, message := signInFailure(err, descAppleFailed)
		h.redirectError(w, r, rec.ReturnTo, code, message)
		return
	}
	h.finishSignIn(w, r, rec, accountID)
}

// finishSignIn mints the handoff for a signed-in account and sends the browser
// to the page that exchanges it. Each channel has its own secret, so a captured
// callback URL cannot redeem through the cookie path.
func (h *AuthHandler) finishSignIn(w http.ResponseWriter, r *http.Request, rec ssoState, accountID string) {
	bodyCode, cookieCode, err := h.svc.CreateSSOHandoff(r.Context(), accountID, rec.Challenge)
	if err != nil {
		slog.ErrorContext(r.Context(), "sign-in: create handoff", "error", err)
		h.redirectError(w, r, rec.ReturnTo, "sso_failed", descExchangeFailed)
		return
	}
	http.SetCookie(w, h.cookie(oauthHandoffCookie, cookieCode, int((5*time.Minute)/time.Second)))
	http.Redirect(w, r, h.webBase(rec.ReturnTo)+"/auth/callback?handoff="+url.QueryEscape(bodyCode), http.StatusFound)
}

// appleUserName reads the name from the `user` field Apple posts with the very
// first authorization, and nowhere else: Apple never sends it again, and it is
// not signed, so it is trimmed to a display name and nothing more.
func appleUserName(raw string) string {
	if raw == "" {
		return ""
	}
	var u struct {
		Name struct {
			First string `json:"firstName"`
			Last  string `json:"lastName"`
		} `json:"name"`
	}
	if json.Unmarshal([]byte(raw), &u) != nil {
		return ""
	}
	return appleDisplayName(u.Name.First, u.Name.Last)
}

// appleDisplayName joins the given and family name Apple sends once, unsigned,
// into a trimmed, capped display name.
func appleDisplayName(first, last string) string {
	name := strings.Join(strings.Fields(first+" "+last), " ")
	name = strings.Map(func(r rune) rune {
		if unicode.IsControl(r) {
			return -1
		}
		return r
	}, name)
	if runes := []rune(name); len(runes) > maxNameRunes {
		name = string(runes[:maxNameRunes])
	}
	return strings.TrimSpace(name)
}

// signInFailure names a refused sign-in for the redirect back to the app.
func signInFailure(err error, fallback string) (code, message string) {
	switch {
	case errors.Is(err, auth.ErrAccountDisabled):
		return "account_disabled", "This account has been disabled. Contact support if this is unexpected."
	case errors.Is(err, auth.ErrAppleAccountConflict):
		return "account_conflict", "This email already belongs to an Apparule account linked to a different Apple ID."
	}
	return "sso_failed", fallback
}
