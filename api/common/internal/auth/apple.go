package auth

import (
	"context"
	"crypto"
	"crypto/ecdsa"
	"crypto/rsa"
	"crypto/subtle"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"encoding/pem"
	"errors"
	"fmt"
	"io"
	"math/big"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/golang-jwt/jwt/v5"
)

// DefaultAppleBaseURL is Apple's identity service; it is also the issuer of
// every identity token.
const DefaultAppleBaseURL = "https://appleid.apple.com"

const (
	appleJWKSDefaultTTL = time.Hour
	appleJWKSMinTTL     = 5 * time.Minute
	appleJWKSMaxTTL     = 24 * time.Hour
	// appleJWKSRefetchGap bounds how often an unknown key id may force a refetch.
	appleJWKSRefetchGap  = 10 * time.Second
	appleClientSecretTTL = 5 * time.Minute
)

// Errors a caller can tell apart; every one of them means "do not sign in".
var (
	ErrAppleToken    = errors.New("apple identity token invalid")
	ErrAppleExchange = errors.New("apple code exchange failed")
)

// AppleConfig is the Apple side of sign-in. ClientID is the Services ID the
// web flow authorizes as; Audiences adds the bundle ids of native apps.
type AppleConfig struct {
	ClientID    string
	TeamID      string
	KeyID       string
	PrivateKey  string // PEM, PKCS8 EC P-256 (the .p8 file)
	RedirectURI string
	BaseURL     string
	Audiences   []string
}

// AppleIdentity is what the rest of the service learns from Apple.
type AppleIdentity struct {
	Sub string
	// Email is Apple's address for the user: their own, or a private relay.
	Email string
	// EmailVerified is true only when Apple vouches for the address.
	EmailVerified bool
	// PrivateRelay is true when Email is a relay address Apple forwards from.
	PrivateRelay bool
	// Name is read from the first-authorization payload, never from the token.
	Name string
	// RefreshToken is kept sealed so account deletion can revoke it.
	RefreshToken string
}

// Apple is the Apple client: authorize URL, code exchange, identity-token
// verification against Apple's cached signing keys, and token revocation.
type Apple struct {
	cfg    AppleConfig
	client *http.Client
	key    *ecdsa.PrivateKey
	now    func() time.Time

	mu        sync.Mutex
	keys      map[string]crypto.PublicKey
	fetchedAt time.Time
	expiresAt time.Time
	lastFetch time.Time
}

// NewApple validates the configuration and parses the signing key.
func NewApple(cfg AppleConfig) (*Apple, error) {
	cfg.BaseURL = strings.TrimRight(strings.TrimSpace(cfg.BaseURL), "/")
	if cfg.BaseURL == "" {
		cfg.BaseURL = DefaultAppleBaseURL
	}
	if err := checkAppleBaseURL(cfg.BaseURL); err != nil {
		return nil, err
	}
	if cfg.ClientID == "" || cfg.TeamID == "" || cfg.KeyID == "" || cfg.RedirectURI == "" {
		return nil, errors.New("apple sso: APPLE_CLIENT_ID, APPLE_TEAM_ID, APPLE_KEY_ID and APPLE_REDIRECT_URI are required")
	}
	key, err := ParseApplePrivateKey(cfg.PrivateKey)
	if err != nil {
		return nil, err
	}
	return &Apple{
		cfg:    cfg,
		client: &http.Client{Timeout: 15 * time.Second},
		key:    key,
		now:    time.Now,
		keys:   map[string]crypto.PublicKey{},
	}, nil
}

// checkAppleBaseURL accepts https anywhere and plain http only on loopback,
// where the local test issuer runs.
func checkAppleBaseURL(base string) error {
	u, err := url.Parse(base)
	if err != nil || u.Host == "" {
		return errors.New("apple sso: APPLE_AUTH_BASE_URL is not a URL")
	}
	if u.Scheme == "https" {
		return nil
	}
	host := u.Hostname()
	if u.Scheme == "http" && (host == "localhost" || host == "127.0.0.1" || host == "::1") {
		return nil
	}
	return errors.New("apple sso: APPLE_AUTH_BASE_URL must be https (http only on loopback)")
}

// ParseApplePrivateKey reads the .p8 key: PEM with real or escaped newlines.
func ParseApplePrivateKey(raw string) (*ecdsa.PrivateKey, error) {
	raw = strings.ReplaceAll(strings.TrimSpace(raw), `\n`, "\n")
	block, _ := pem.Decode([]byte(raw))
	if block == nil {
		return nil, errors.New("apple sso: APPLE_PRIVATE_KEY is not PEM")
	}
	parsed, err := x509.ParsePKCS8PrivateKey(block.Bytes)
	if err != nil {
		return nil, fmt.Errorf("apple sso: APPLE_PRIVATE_KEY: %w", err)
	}
	key, ok := parsed.(*ecdsa.PrivateKey)
	if !ok {
		return nil, errors.New("apple sso: APPLE_PRIVATE_KEY is not an EC key")
	}
	return key, nil
}

// SetHTTPClient replaces the outbound client (tests).
func (a *Apple) SetHTTPClient(c *http.Client) { a.client = c }

// SetClock replaces the clock used for expiry checks (tests).
func (a *Apple) SetClock(now func() time.Time) { a.now = now }

// AuthorizeURL is where the browser goes to sign in. response_mode=form_post
// is required by Apple whenever name or email scopes are requested.
func (a *Apple) AuthorizeURL(state, nonce string) string {
	q := url.Values{
		"client_id":     {a.cfg.ClientID},
		"redirect_uri":  {a.cfg.RedirectURI},
		"response_type": {"code"},
		"response_mode": {"form_post"},
		"scope":         {"name email"},
		"state":         {state},
		"nonce":         {nonce},
	}
	return a.cfg.BaseURL + "/auth/authorize?" + q.Encode()
}

// RedirectURI is the registered return URL.
func (a *Apple) RedirectURI() string { return a.cfg.RedirectURI }

// clientSecret is the short-lived ES256 JWT Apple takes as the client secret.
func (a *Apple) clientSecret() (string, error) {
	now := a.now()
	tok := jwt.NewWithClaims(jwt.SigningMethodES256, jwt.RegisteredClaims{
		Issuer:    a.cfg.TeamID,
		Subject:   a.cfg.ClientID,
		Audience:  jwt.ClaimStrings{a.cfg.BaseURL},
		IssuedAt:  jwt.NewNumericDate(now),
		ExpiresAt: jwt.NewNumericDate(now.Add(appleClientSecretTTL)),
	})
	tok.Header["kid"] = a.cfg.KeyID
	return tok.SignedString(a.key)
}

// AppleTokens is the token endpoint's answer to a code exchange.
type AppleTokens struct {
	IDToken      string
	RefreshToken string
}

// ExchangeCode redeems the authorization code with the client secret.
func (a *Apple) ExchangeCode(ctx context.Context, code string) (*AppleTokens, error) {
	secret, err := a.clientSecret()
	if err != nil {
		return nil, fmt.Errorf("apple sso: client secret: %w", err)
	}
	form := url.Values{
		"client_id":     {a.cfg.ClientID},
		"client_secret": {secret},
		"code":          {code},
		"grant_type":    {"authorization_code"},
		"redirect_uri":  {a.cfg.RedirectURI},
	}
	body, status, err := a.post(ctx, "/auth/token", form)
	if err != nil {
		return nil, fmt.Errorf("%w: %v", ErrAppleExchange, err)
	}
	if status != http.StatusOK {
		return nil, fmt.Errorf("%w: token endpoint returned %d: %s", ErrAppleExchange, status, bodySnippet(body))
	}
	var resp struct {
		IDToken      string `json:"id_token"`
		RefreshToken string `json:"refresh_token"`
	}
	if err := json.Unmarshal(body, &resp); err != nil || resp.IDToken == "" {
		return nil, fmt.Errorf("%w: unreadable token response", ErrAppleExchange)
	}
	return &AppleTokens{IDToken: resp.IDToken, RefreshToken: resp.RefreshToken}, nil
}

// Revoke ends the user's Apple authorization for this app (guideline 5.1.1(v)).
// A token Apple no longer knows counts as revoked.
func (a *Apple) Revoke(ctx context.Context, refreshToken string) error {
	secret, err := a.clientSecret()
	if err != nil {
		return fmt.Errorf("apple sso: client secret: %w", err)
	}
	form := url.Values{
		"client_id":       {a.cfg.ClientID},
		"client_secret":   {secret},
		"token":           {refreshToken},
		"token_type_hint": {"refresh_token"},
	}
	body, status, err := a.post(ctx, "/auth/revoke", form)
	if err != nil {
		return fmt.Errorf("apple sso: revoke: %w", err)
	}
	if status == http.StatusOK {
		return nil
	}
	if status == http.StatusBadRequest && strings.Contains(string(body), "invalid_grant") {
		return nil
	}
	return fmt.Errorf("apple sso: revoke returned %d: %s", status, bodySnippet(body))
}

func (a *Apple) post(ctx context.Context, path string, form url.Values) ([]byte, int, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, a.cfg.BaseURL+path, strings.NewReader(form.Encode()))
	if err != nil {
		return nil, 0, err
	}
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	resp, err := a.client.Do(req)
	if err != nil {
		return nil, 0, err
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	return body, resp.StatusCode, err
}

// appleClaims are the identity-token claims the service reads. Apple sends
// the boolean claims as strings on some paths and as booleans on others.
type appleClaims struct {
	jwt.RegisteredClaims
	Email          string   `json:"email"`
	EmailVerified  flexBool `json:"email_verified"`
	IsPrivateEmail flexBool `json:"is_private_email"`
	Nonce          string   `json:"nonce"`
}

type flexBool bool

func (b *flexBool) UnmarshalJSON(data []byte) error {
	switch strings.Trim(string(data), `"`) {
	case "true":
		*b = true
	case "false", "null", "":
		*b = false
	default:
		return fmt.Errorf("not a boolean: %s", data)
	}
	return nil
}

// VerifyIDToken checks an identity token: RS256 signature against Apple's
// published keys, issuer, audience, expiry and the nonce this sign-in
// committed to. Nothing is read from a token that fails any of them.
func (a *Apple) VerifyIDToken(ctx context.Context, raw, nonce string) (*AppleIdentity, error) {
	if nonce == "" {
		return nil, fmt.Errorf("%w: no nonce to check", ErrAppleToken)
	}
	audiences := append([]string{a.cfg.ClientID}, a.cfg.Audiences...)
	var c appleClaims
	_, err := jwt.NewParser(
		jwt.WithValidMethods([]string{"RS256"}),
		jwt.WithIssuer(a.cfg.BaseURL),
		jwt.WithExpirationRequired(),
		jwt.WithIssuedAt(),
		jwt.WithLeeway(30*time.Second),
		jwt.WithTimeFunc(a.now),
	).ParseWithClaims(raw, &c, func(t *jwt.Token) (any, error) {
		kid, _ := t.Header["kid"].(string)
		if kid == "" {
			return nil, errors.New("token has no key id")
		}
		return a.keyFor(ctx, kid)
	})
	if err != nil {
		return nil, fmt.Errorf("%w: %v", ErrAppleToken, err)
	}
	if !audienceAllowed(c.Audience, audiences) {
		return nil, fmt.Errorf("%w: wrong audience", ErrAppleToken)
	}
	if subtle.ConstantTimeCompare([]byte(c.Nonce), []byte(nonce)) != 1 {
		return nil, fmt.Errorf("%w: nonce mismatch", ErrAppleToken)
	}
	if c.Subject == "" {
		return nil, fmt.Errorf("%w: no subject", ErrAppleToken)
	}
	return &AppleIdentity{
		Sub:           c.Subject,
		Email:         strings.TrimSpace(c.Email),
		EmailVerified: bool(c.EmailVerified),
		PrivateRelay:  bool(c.IsPrivateEmail) || strings.HasSuffix(strings.ToLower(c.Email), "@privaterelay.appleid.com"),
	}, nil
}

func audienceAllowed(got jwt.ClaimStrings, allowed []string) bool {
	for _, g := range got {
		for _, want := range allowed {
			if g != "" && g == want {
				return true
			}
		}
	}
	return false
}

// keyFor returns Apple's signing key for kid from the cache, refetching the
// key set when it has expired or the key is unknown (a rotation), at most once
// per refetch gap.
func (a *Apple) keyFor(ctx context.Context, kid string) (crypto.PublicKey, error) {
	a.mu.Lock()
	defer a.mu.Unlock()
	now := a.now()
	if key, ok := a.keys[kid]; ok && now.Before(a.expiresAt) {
		return key, nil
	}
	if !a.lastFetch.IsZero() && now.Sub(a.lastFetch) < appleJWKSRefetchGap {
		if key, ok := a.keys[kid]; ok {
			return key, nil
		}
		return nil, errors.New("unknown signing key")
	}
	if err := a.fetchKeys(ctx, now); err != nil {
		// Keep serving cached keys through an Apple outage, never an unknown one.
		if key, ok := a.keys[kid]; ok {
			return key, nil
		}
		return nil, err
	}
	key, ok := a.keys[kid]
	if !ok {
		return nil, errors.New("unknown signing key")
	}
	return key, nil
}

type jwk struct {
	Kty string `json:"kty"`
	Kid string `json:"kid"`
	Use string `json:"use"`
	Alg string `json:"alg"`
	N   string `json:"n"`
	E   string `json:"e"`
}

func (a *Apple) fetchKeys(ctx context.Context, now time.Time) error {
	a.lastFetch = now
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, a.cfg.BaseURL+"/auth/keys", nil)
	if err != nil {
		return err
	}
	resp, err := a.client.Do(req)
	if err != nil {
		return fmt.Errorf("apple sso: fetch keys: %w", err)
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	if err != nil {
		return err
	}
	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("apple sso: keys returned %d", resp.StatusCode)
	}
	var set struct {
		Keys []jwk `json:"keys"`
	}
	if err := json.Unmarshal(body, &set); err != nil {
		return fmt.Errorf("apple sso: decode keys: %w", err)
	}
	keys := map[string]crypto.PublicKey{}
	for _, k := range set.Keys {
		if k.Kty != "RSA" || k.Kid == "" || (k.Alg != "" && k.Alg != "RS256") {
			continue
		}
		pub, err := k.rsaKey()
		if err != nil {
			continue
		}
		keys[k.Kid] = pub
	}
	if len(keys) == 0 {
		return errors.New("apple sso: key set has no usable keys")
	}
	a.keys = keys
	a.fetchedAt = now
	a.expiresAt = now.Add(cacheLifetime(resp.Header.Get("Cache-Control")))
	return nil
}

func (k jwk) rsaKey() (*rsa.PublicKey, error) {
	n, err := base64.RawURLEncoding.DecodeString(k.N)
	if err != nil {
		return nil, err
	}
	e, err := base64.RawURLEncoding.DecodeString(k.E)
	if err != nil {
		return nil, err
	}
	exp := new(big.Int).SetBytes(e)
	if !exp.IsInt64() || exp.Int64() < 3 {
		return nil, errors.New("bad exponent")
	}
	return &rsa.PublicKey{N: new(big.Int).SetBytes(n), E: int(exp.Int64())}, nil
}

// cacheLifetime reads max-age from Cache-Control, bounded to 5 minutes..24 hours.
func cacheLifetime(header string) time.Duration {
	ttl := appleJWKSDefaultTTL
	for _, part := range strings.Split(header, ",") {
		part = strings.TrimSpace(strings.ToLower(part))
		if v, ok := strings.CutPrefix(part, "max-age="); ok {
			if secs, err := strconv.Atoi(v); err == nil {
				ttl = time.Duration(secs) * time.Second
			}
		}
	}
	return min(max(ttl, appleJWKSMinTTL), appleJWKSMaxTTL)
}
