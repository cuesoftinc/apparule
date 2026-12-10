package handler

import (
	"bytes"
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"mime"
	"net"
	"net/http"
	"net/netip"
	"net/url"
	"strings"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/middleware"
	"github.com/cuesoftinc/apparule/api/common/internal/proof"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
)

const (
	oauthHandoffCookie = "apparule_oauth_handoff"
	ssoStateTTL        = 10 * time.Minute
	ssoStartRateWindow = time.Minute

	descStartFailed    = "Google sign-in could not be started. Please try again."
	descRateLimited    = "Too many sign-in attempts. Please wait and try again."
	descInvalidHandoff = "Google sign-in expired. Please try again."
	descInvalidRequest = "The sign-in request is invalid."
	descVerifierNeeded = "This origin must finish sign-in with its verifier: start login with ?cv=<challenge> and POST {handoff, verifier} as JSON to /api/v1/auth/sso/exchange."
	descExchangeFailed = "Google sign-in could not be completed. Please try again."
	descAccessDenied   = "Google sign-in was cancelled."
	descMissingState   = "Google sign-in state is missing. Please try again."
	descInvalidState   = "Google sign-in state is invalid. Please try again."
	descExpiredState   = "Google sign-in expired. Please try again."
	descMissingCode    = "Google did not return an authorization code. Please try again."
)

// ssoState is the stored payload of a pending sign-in. CodeVerifier is our
// PKCE secret for Google; Challenge is the client's commitment made before the
// redirect; ReturnTo was allowlisted at start and cannot change mid-flow.
type ssoState struct {
	// Provider keeps a state made for one provider from finishing another's
	// callback; states stored before it existed are Google's.
	Provider     string `json:"provider,omitempty"`
	Nonce        string `json:"nonce,omitempty"`
	CodeVerifier string `json:"code_verifier"`
	Challenge    string `json:"challenge,omitempty"`
	SourceHash   string `json:"source_hash,omitempty"`
	ReturnTo     string `json:"return_to,omitempty"`
}

// AuthService is the slice of the account service the sign-in endpoints need.
type AuthService interface {
	SignInGoogle(ctx context.Context, id *auth.Identity) (string, error)
	SignInApple(ctx context.Context, id *auth.AppleIdentity) (string, error)
	RequestEmailCode(ctx context.Context, email, binding, sourceHash string) error
	VerifyEmailCode(ctx context.Context, email, code, binding string) (string, error)
	RequestPhoneCode(ctx context.Context, phone, binding, sourceHash string) error
	VerifyPhoneCode(ctx context.Context, phone, code, binding string) (string, error)
	PhoneEnabled() bool
	DropAppleToken(ctx context.Context, token string)
	CreateSSOHandoff(ctx context.Context, accountID, challenge string) (bodyCode, cookieCode string, err error)
	RedeemSSOHandoff(ctx context.Context, code, channel, verifier string) (string, error)
	RevokeSession(ctx context.Context, accountID string, epoch int64) (bool, error)
	IssueSession(ctx context.Context, accountID string) (string, error)
}

// GoogleClient is the Google side of the sign-in.
type GoogleClient interface {
	AuthorizeURL(redirectURI, state, codeChallenge string) string
	ExchangeCode(ctx context.Context, code, redirectURI, codeVerifier string) (*auth.Identity, error)
}

// AuthHandler serves Google and Apple sign-in, email codes, the handoff
// exchange and logout.
type AuthHandler struct {
	cfg    *config.Config
	svc    AuthService
	store  ratelimit.SSOStore
	google GoogleClient
	apple  AppleClient
	proof  *proof.Verifier
}

func NewAuthHandler(cfg *config.Config, svc AuthService, store ratelimit.SSOStore, google GoogleClient) *AuthHandler {
	return &AuthHandler{cfg: cfg, svc: svc, store: store, google: google}
}

// WithApple turns Sign in with Apple on; without it the Apple routes answer
// that Apple sign-in is unavailable.
func (h *AuthHandler) WithApple(a AppleClient) *AuthHandler {
	h.apple = a
	return h
}

// GoogleLogin starts Google sign-in: GET /api/v1/auth/sso/google?cv=<challenge>.
func (h *AuthHandler) GoogleLogin(w http.ResponseWriter, r *http.Request) {
	h.beginSSO(w, r, ssoStart{
		provider:    providerGoogle,
		startError:  descStartFailed,
		callbackURI: h.cfg.Auth.GoogleRedirectURI,
		redirect: func(state, _, challenge string) string {
			return h.google.AuthorizeURL(h.cfg.Auth.GoogleRedirectURI, state, challenge)
		},
	})
}

const (
	providerGoogle = "google"
	providerApple  = "apple"
)

// ssoStart is what differs between providers when a sign-in begins.
type ssoStart struct {
	provider   string
	startError string
	// needNonce asks for a nonce to be committed in the state and sent along.
	needNonce bool
	// cookieSameSite overrides the state cookie's SameSite: a cross-site POST
	// callback carries it only as SameSite=None.
	cookieSameSite http.SameSite
	// callbackURI is where the provider sends the browser back; the state
	// cookie must reach that host.
	callbackURI string
	redirect    func(state, nonce, pkceChallenge string) string
}

// beginSSO is the start of every provider's flow: allowlist the return, meter
// the start, keep a single-use state and send the browser to the provider.
func (h *AuthHandler) beginSSO(w http.ResponseWriter, r *http.Request, p ssoStart) {
	w.Header().Set("Cache-Control", "no-store")

	returnTo := strings.TrimSpace(r.URL.Query().Get("return_to"))
	if returnTo != "" && !h.cfg.IsAllowedRedirectURL(returnTo) {
		h.startError(w, r, http.StatusBadRequest, "return_to_not_allowed",
			"return_to is not an allowed origin. Add its origin to CORS_ORIGINS.")
		return
	}
	// Another app can claim a custom scheme, so the app leg must bind a verifier.
	if h.cfg.IsAppReturnURL(returnTo) && !isURLToken(r.URL.Query().Get("cv")) {
		h.startError(w, r, http.StatusBadRequest, "challenge_required",
			"Sign-in from the app must start with ?cv=<challenge>.")
		return
	}

	state, err := randomURLToken()
	if err != nil {
		slog.ErrorContext(r.Context(), p.provider+" login: generate state", "error", err)
		h.startError(w, r, http.StatusInternalServerError, "sso_start_failed", p.startError)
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
		slog.ErrorContext(r.Context(), p.provider+" login: reserve start", "error", err)
		h.startError(w, r, http.StatusServiceUnavailable, "sso_unavailable", p.startError)
		return
	}
	if !allowed {
		w.Header().Set("Retry-After", "60")
		h.startError(w, r, http.StatusTooManyRequests, "rate_limited", descRateLimited)
		return
	}

	verifier, err := randomURLToken()
	var nonce string
	if err == nil && p.needNonce {
		nonce, err = randomURLToken()
	}
	if err != nil {
		h.release(r.Context(), sourceHash, state)
		slog.ErrorContext(r.Context(), p.provider+" login: generate secrets", "error", err)
		h.startError(w, r, http.StatusInternalServerError, "sso_start_failed", p.startError)
		return
	}

	// The endpoint is unauthenticated: only a canonical commitment is stored.
	challenge := r.URL.Query().Get("cv")
	if !isURLToken(challenge) {
		challenge = ""
	}
	rec := ssoState{Provider: p.provider, Nonce: nonce, CodeVerifier: verifier, Challenge: challenge, SourceHash: sourceHash, ReturnTo: returnTo}
	if err := h.store.Set(r.Context(), state, rec, ssoStateTTL); err != nil {
		h.release(r.Context(), sourceHash, state)
		slog.ErrorContext(r.Context(), p.provider+" login: store state", "error", err)
		h.startError(w, r, http.StatusServiceUnavailable, "sso_unavailable", p.startError)
		return
	}

	c := h.stateCookie(state, int(ssoStateTTL/time.Second))
	if p.cookieSameSite != 0 {
		c.SameSite = p.cookieSameSite
	}
	c.Domain = callbackCookieDomain(browserHost(r), p.callbackURI)
	http.SetCookie(w, c)
	http.Redirect(w, r, p.redirect(state, nonce, auth.PKCEChallengeS256(verifier)), http.StatusTemporaryRedirect)
}

// GoogleCallback finishes the Google leg: GET /api/v1/auth/sso/google/callback.
func (h *AuthHandler) GoogleCallback(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")

	stateCookie, err := r.Cookie(h.cfg.Auth.OAuthStateCookie)
	if err != nil || stateCookie.Value == "" {
		h.redirectError(w, r, "", "missing_state", descMissingState)
		return
	}
	queryState := r.URL.Query().Get("state")
	if queryState == "" || queryState != stateCookie.Value {
		h.redirectError(w, r, "", "invalid_state", descInvalidState)
		return
	}
	h.clearStateCookie(w, h.cfg.Auth.GoogleRedirectURI)

	if oauthErr := r.URL.Query().Get("error"); oauthErr != "" {
		rec := h.discardState(r.Context(), queryState)
		code, description := "oauth_failed", descExchangeFailed
		if oauthErr == "access_denied" {
			code, description = "access_denied", descAccessDenied
		}
		slog.InfoContext(r.Context(), "google sign-in rejected by provider", "provider_error", oauthErr)
		h.redirectError(w, r, rec.ReturnTo, code, description)
		return
	}

	code := r.URL.Query().Get("code")
	if code == "" {
		rec := h.discardState(r.Context(), queryState)
		h.redirectError(w, r, rec.ReturnTo, "missing_code", descMissingCode)
		return
	}

	var rec ssoState
	if err := h.store.Take(r.Context(), queryState, &rec); err != nil || rec.CodeVerifier == "" {
		if err != nil && !errors.Is(err, ratelimit.ErrStateMiss) {
			slog.ErrorContext(r.Context(), "google callback: load state", "error", err)
		}
		h.redirectError(w, r, "", "expired_state", descExpiredState)
		return
	}
	h.release(r.Context(), rec.SourceHash, queryState)
	if rec.Provider != "" && rec.Provider != providerGoogle {
		h.redirectError(w, r, "", "invalid_state", descInvalidState)
		return
	}

	identity, err := h.google.ExchangeCode(r.Context(), code, h.cfg.Auth.GoogleRedirectURI, rec.CodeVerifier)
	if err != nil {
		slog.ErrorContext(r.Context(), "google callback: exchange code", "error", err)
		h.redirectError(w, r, rec.ReturnTo, "sso_failed", descExchangeFailed)
		return
	}
	accountID, err := h.svc.SignInGoogle(r.Context(), identity)
	if err != nil {
		slog.ErrorContext(r.Context(), "google callback: sign in", "error", err)
		code, message := signInFailure(err, descExchangeFailed)
		h.redirectError(w, r, rec.ReturnTo, code, message)
		return
	}
	bodyCode, cookieCode, err := h.svc.CreateSSOHandoff(r.Context(), accountID, rec.Challenge)
	if err != nil {
		slog.ErrorContext(r.Context(), "google callback: create handoff", "error", err)
		h.redirectError(w, r, rec.ReturnTo, "sso_failed", descExchangeFailed)
		return
	}

	// Each channel has its own secret, so a captured callback URL cannot
	// redeem through the cookie path.
	http.SetCookie(w, h.cookie(oauthHandoffCookie, cookieCode, int((5*time.Minute)/time.Second)))
	http.Redirect(w, r, h.webBase(rec.ReturnTo)+"/auth/callback?handoff="+url.QueryEscape(bodyCode), http.StatusFound)
}

type exchangeRequest struct {
	Handoff  string `json:"handoff"`
	Verifier string `json:"verifier"`
}

type loginResponse struct {
	AccessToken string `json:"access_token"`
	ExpiresIn   int    `json:"expires_in"`
}

// ExchangeSSOHandoff trades a one-time handoff for the session:
// POST /api/v1/auth/sso/exchange with {handoff, verifier}, or no body to
// redeem the HttpOnly handoff cookie.
func (h *AuthHandler) ExchangeSSOHandoff(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")

	body, err := io.ReadAll(http.MaxBytesReader(w, r.Body, 4096))
	if err != nil {
		var tooLarge *http.MaxBytesError
		if errors.As(err, &tooLarge) {
			writeError(w, http.StatusRequestEntityTooLarge, "request_too_large", descInvalidRequest, nil)
		} else {
			writeError(w, http.StatusBadRequest, "invalid_body", descInvalidRequest, nil)
		}
		return
	}

	var req exchangeRequest
	viaBody := len(body) > 0
	if viaBody {
		mediaType, params, mtErr := mime.ParseMediaType(r.Header.Get("Content-Type"))
		charset, hasCharset := params["charset"]
		if mtErr != nil || mediaType != "application/json" || (hasCharset && !strings.EqualFold(charset, "utf-8")) {
			writeError(w, http.StatusBadRequest, "invalid_body", descInvalidRequest, nil)
			return
		}
		if err := decodeSingleJSON(body, &req); err != nil {
			writeError(w, http.StatusBadRequest, "invalid_body", descInvalidRequest, nil)
			return
		}
		if !isURLToken(req.Handoff) || !isPKCEVerifier(req.Verifier) {
			writeError(w, http.StatusBadRequest, "invalid_request", descInvalidRequest, nil)
			return
		}
	}

	if !h.exchangeAllowed(r, viaBody) {
		if !viaBody && h.secondaryOrigin(r) {
			writeError(w, http.StatusUnauthorized, "handoff_verifier_required", descVerifierNeeded, nil)
			return
		}
		writeError(w, http.StatusUnauthorized, "handoff_invalid", descInvalidHandoff, nil)
		return
	}

	code, channel := req.Handoff, auth.HandoffChannelBody
	if !viaBody {
		cookie, cerr := r.Cookie(oauthHandoffCookie)
		if cerr != nil || !isURLToken(cookie.Value) {
			writeError(w, http.StatusUnauthorized, "handoff_invalid", descInvalidHandoff, nil)
			return
		}
		code, channel = cookie.Value, auth.HandoffChannelCookie
	}

	token, err := h.svc.RedeemSSOHandoff(r.Context(), code, channel, req.Verifier)
	if errors.Is(err, auth.ErrHandoffInvalid) {
		writeError(w, http.StatusUnauthorized, "handoff_invalid", descInvalidHandoff, nil)
		return
	}
	if err != nil {
		slog.ErrorContext(r.Context(), "sso exchange", "error", err)
		writeError(w, http.StatusServiceUnavailable, "sso_unavailable", descExchangeFailed, nil)
		return
	}

	ttl := h.cfg.Auth.JWTAccessTTL
	http.SetCookie(w, h.cookie(oauthHandoffCookie, "", -1))
	http.SetCookie(w, h.cookie(h.cfg.Auth.SessionCookieName, token, int(ttl/time.Second)))
	writeJSON(w, http.StatusOK, loginResponse{AccessToken: token, ExpiresIn: int(ttl / time.Second)})
}

// Logout revokes the caller's sessions and clears the cookies:
// POST /api/v1/auth/logout.
func (h *AuthHandler) Logout(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")

	token, fromCookie := bearerToken(r), false
	if token == "" {
		if c, err := r.Cookie(h.cfg.Auth.SessionCookieName); err == nil {
			token, fromCookie = c.Value, true
		}
	}
	if (fromCookie || token == "") && !middleware.CookieRequestAllowed(h.cfg, r) {
		writeError(w, http.StatusForbidden, "csrf_rejected", "The logout request is not allowed.", nil)
		return
	}
	http.SetCookie(w, h.cookie(h.cfg.Auth.SessionCookieName, "", -1))
	http.SetCookie(w, h.cookie(oauthHandoffCookie, "", -1))

	if token != "" {
		claims, err := auth.ParseToken(h.cfg.Auth.JWTSecret, token)
		if err == nil {
			if _, err := h.svc.RevokeSession(r.Context(), claims.Subject, claims.SessionEpoch); err != nil {
				slog.ErrorContext(r.Context(), "logout: revoke session", "error", err)
				writeError(w, http.StatusServiceUnavailable, "logout_unavailable", "Logout is temporarily unavailable.", nil)
				return
			}
		}
	}
	w.WriteHeader(http.StatusNoContent)
}

func bearerToken(r *http.Request) string {
	token, _ := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer ")
	return strings.TrimSpace(token)
}

// exchangeAllowed: the body channel is bound to the verifier and needs only an
// allowlisted Origin; the cookie channel carries an ambient credential and is
// pinned to the web app.
func (h *AuthHandler) exchangeAllowed(r *http.Request, viaBody bool) bool {
	if viaBody {
		origin := strings.TrimSpace(r.Header.Get("Origin"))
		return origin == "" || h.cfg.IsAllowedOrigin(origin)
	}
	return middleware.CookieRequestAllowed(h.cfg, r)
}

// secondaryOrigin reports an allowlisted Origin other than the web app.
func (h *AuthHandler) secondaryOrigin(r *http.Request) bool {
	origin := strings.TrimRight(strings.TrimSpace(r.Header.Get("Origin")), "/")
	return origin != "" && origin != h.cfg.WebURL && h.cfg.IsAllowedOrigin(origin)
}

func (h *AuthHandler) discardState(ctx context.Context, state string) ssoState {
	var rec ssoState
	if err := h.store.Take(ctx, state, &rec); err == nil {
		h.release(ctx, rec.SourceHash, state)
	}
	return rec
}

func (h *AuthHandler) release(ctx context.Context, sourceHash, reservationID string) {
	if err := h.store.ReleaseSSOStart(ctx, sourceHash, reservationID); err != nil {
		slog.WarnContext(ctx, "release sso pending capacity", "error", err)
	}
}

func (h *AuthHandler) stateCookie(value string, maxAge int) *http.Cookie {
	return h.cookie(h.cfg.Auth.OAuthStateCookie, value, maxAge)
}

// clearStateCookie expires the state cookie both host-only and on the
// callback's domain, whichever the start set.
func (h *AuthHandler) clearStateCookie(w http.ResponseWriter, callbackURI string) {
	http.SetCookie(w, h.stateCookie("", -1))
	if domain := cookieDomainOf(callbackURI); domain != "" {
		c := h.stateCookie("", -1)
		c.Domain = domain
		http.SetCookie(w, c)
	}
}

// browserHost is the host the browser addressed, without its port.
func browserHost(r *http.Request) string {
	host := r.Host
	if fwd := strings.TrimSpace(strings.Split(r.Header.Get("X-Forwarded-Host"), ",")[0]); fwd != "" {
		host = fwd
	}
	if h, _, err := net.SplitHostPort(host); err == nil {
		host = h
	}
	return strings.ToLower(host)
}

// cookieDomainOf is the callback's host when a cookie may name it as its
// domain: a dotted DNS name, not an IP or localhost.
func cookieDomainOf(callbackURI string) string {
	u, err := url.Parse(callbackURI)
	if err != nil {
		return ""
	}
	host := strings.ToLower(u.Hostname())
	if host == "" || !strings.Contains(host, ".") || net.ParseIP(host) != nil {
		return ""
	}
	return host
}

// callbackCookieDomain scopes the state cookie to the callback's host when
// sign-in starts on a subdomain of it (the app on api.apparule.com, Google
// returning to apparule.com); otherwise the cookie stays host-only.
func callbackCookieDomain(startHost, callbackURI string) string {
	domain := cookieDomainOf(callbackURI)
	if domain == "" || startHost == domain || !strings.HasSuffix(startHost, "."+domain) {
		return ""
	}
	return domain
}

func (h *AuthHandler) cookie(name, value string, maxAge int) *http.Cookie {
	c := &http.Cookie{
		Name:     name,
		Value:    value,
		Path:     "/",
		MaxAge:   maxAge,
		HttpOnly: true,
		Secure:   h.cfg.SecureCookies(),
		SameSite: http.SameSiteLaxMode,
	}
	if maxAge < 0 {
		c.Expires = time.Unix(1, 0).UTC()
	}
	return c
}

func (h *AuthHandler) webBase(returnTo string) string {
	if returnTo != "" {
		return strings.TrimRight(returnTo, "/")
	}
	return h.cfg.WebURL
}

// redirectError reports a failed sign-in to the page that started it.
func (h *AuthHandler) redirectError(w http.ResponseWriter, r *http.Request, returnTo, code, message string) {
	target := h.webBase(returnTo) + "/signin?error=" + url.QueryEscape(code) +
		"&error_description=" + url.QueryEscape(message) +
		"&message=" + url.QueryEscape(message)
	http.Redirect(w, r, target, http.StatusFound)
}

// startError answers a browser navigation with a redirect, anything else JSON.
func (h *AuthHandler) startError(w http.ResponseWriter, r *http.Request, status int, code, message string) {
	if strings.EqualFold(strings.TrimSpace(r.Header.Get("Sec-Fetch-Dest")), "document") ||
		strings.Contains(strings.ToLower(r.Header.Get("Accept")), "text/html") {
		h.redirectError(w, r, "", code, message)
		return
	}
	writeError(w, status, code, message, nil)
}

// sourceHash buckets sign-in calls by caller address; an unreadable address
// shares one bucket. A caller the web proxy vouches for (a valid signed
// ClientAddressHeader) is its address; anyone else is the address
// TRUSTED_PROXY_HOPS reads from X-Forwarded-For, so a direct caller can never
// choose its own.
func (h *AuthHandler) sourceHash(r *http.Request) string {
	return callerSource(h.cfg.Auth.ClientAddressSecret, h.cfg.Auth.TrustedProxyHops, r)
}

// callerSource buckets a caller by address for rate limits; see sourceHash.
func callerSource(secret string, hops int, r *http.Request) string {
	now := time.Now()
	ip, ok := signedClientIP(r, secret, now)
	if !ok {
		if r.Header.Get(ClientAddressHeader) != "" {
			warnUnverifiedClientAddress(r.Context(), now)
		}
		ip, ok = sourceIP(r, hops)
	}
	if !ok {
		return ratelimit.UnattributedSource
	}
	sum := sha256.Sum256([]byte(sourceBucketKey(ip)))
	return hex.EncodeToString(sum[:])[:16]
}

// sourceBucketKey keys an IPv6 source by its /64, the block one subscriber controls.
func sourceBucketKey(ip string) string {
	addr, err := netip.ParseAddr(ip)
	if err != nil || !addr.Is6() {
		return ip
	}
	prefix, err := addr.Prefix(64)
	if err != nil {
		return ip
	}
	return prefix.String()
}

// sourceIP reads the peer address, or the address TRUSTED_PROXY_HOPS proxies
// from the right in X-Forwarded-For.
func sourceIP(r *http.Request, hops int) (string, bool) {
	peer, ok := parseIP(r.RemoteAddr)
	if !ok {
		return "", false
	}
	if hops <= 0 {
		return peer.String(), true
	}
	parts := strings.Split(strings.Join(r.Header.Values("X-Forwarded-For"), ","), ",")
	if len(parts) < hops {
		return "", false
	}
	ip, ok := parseIP(strings.TrimSpace(parts[len(parts)-hops]))
	if !ok {
		return "", false
	}
	return ip.String(), true
}

func parseIP(raw string) (netip.Addr, bool) {
	if ap, err := netip.ParseAddrPort(raw); err == nil {
		return ap.Addr().Unmap().WithZone(""), true
	}
	addr, err := netip.ParseAddr(raw)
	if err != nil {
		return netip.Addr{}, false
	}
	return addr.Unmap().WithZone(""), true
}

func randomURLToken() (string, error) {
	b := make([]byte, 32)
	if _, err := rand.Read(b); err != nil {
		return "", err
	}
	return base64.RawURLEncoding.EncodeToString(b), nil
}

// isURLToken reports a canonical base64url SHA-256 digest or 32-byte token:
// exactly 43 characters of the base64url alphabet.
func isURLToken(s string) bool {
	if len(s) != 43 {
		return false
	}
	for i := 0; i < len(s); i++ {
		c := s[i]
		if !(c >= 'A' && c <= 'Z' || c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '-' || c == '_') {
			return false
		}
	}
	return true
}

// isPKCEVerifier reports RFC 7636 code-verifier syntax: 43 to 128 unreserved characters.
func isPKCEVerifier(s string) bool {
	if len(s) < 43 || len(s) > 128 {
		return false
	}
	for i := 0; i < len(s); i++ {
		c := s[i]
		if !(c >= 'A' && c <= 'Z' || c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '-' || c == '.' || c == '_' || c == '~') {
			return false
		}
	}
	return true
}

func decodeSingleJSON(body []byte, dst any) error {
	dec := json.NewDecoder(bytes.NewReader(body))
	dec.DisallowUnknownFields()
	if err := dec.Decode(dst); err != nil {
		return err
	}
	var extra any
	if err := dec.Decode(&extra); !errors.Is(err, io.EOF) {
		if err == nil {
			return errors.New("multiple JSON values")
		}
		return err
	}
	return nil
}
