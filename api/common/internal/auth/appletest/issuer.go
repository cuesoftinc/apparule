// Package appletest is a local stand-in for Apple's identity service: signing
// keys, an authorize page that posts back like response_mode=form_post, a
// token endpoint and a revoke endpoint. It is test-only: nothing in the server
// imports it and the production image does not build or copy it.
package appletest

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/rsa"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"encoding/pem"
	"fmt"
	"html"
	"math/big"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"time"

	"github.com/golang-jwt/jwt/v5"
)

// User is a test Apple account.
type User struct {
	Sub   string
	Email string
	// Relay marks Email as a private relay address.
	Relay bool
	// Unverified makes the token say the email is not verified.
	Unverified bool
	First      string
	Last       string
}

// Code is a pending authorization the token endpoint will redeem once.
type Code struct {
	User  User
	Nonce string
	// Overrides change the issued token to prove the verifier rejects it.
	Audience  string
	Issuer    string
	ExpiresIn time.Duration
	// OtherKey signs with a key that is not in the published key set.
	OtherKey bool
	// RS384 signs with the published key under a different algorithm.
	RS384 bool
	// OmitRefresh answers the exchange without a refresh token.
	OmitRefresh bool
	// ClientID is who Apple issued the code to: the Services ID when empty, a
	// bundle id for a code the app got from the system sheet.
	ClientID string
	// ExchangedSub, when set, is the subject of the token the exchange returns.
	ExchangedSub string
}

// Issuer is one running fake Apple.
type Issuer struct {
	// BaseURL is the issuer URL; it is set when the handler is mounted.
	BaseURL string
	// ClientID, TeamID and KeyID are what the client secret must carry.
	ClientID string
	TeamID   string
	KeyID    string
	// ClientKey is the EC key whose private half the server is configured with.
	ClientKey *ecdsa.PrivateKey
	// NativeClientIDs are the bundle ids that may redeem and revoke as
	// themselves, as App IDs grouped with the Services ID can.
	NativeClientIDs []string

	rsaKey   *rsa.PrivateKey
	rsaKID   string
	otherKey *rsa.PrivateKey

	mu          sync.Mutex
	codes       map[string]Code
	refresh     map[string]string // refresh token -> the client it was issued to
	revoked     []string
	posts       map[string]int // POST path -> calls, refused ones too
	keysFetched int
	// FailRevoke answers the revoke endpoint with a 500.
	failRevoke bool
	// DefaultUser is who the authorize page signs in.
	DefaultUser User
	seenFirst   map[string]bool
	// Now is the issuer's clock.
	Now func() time.Time
	// KeysMaxAge is the Cache-Control max-age of the key set, in seconds.
	KeysMaxAge int
}

// New builds an issuer with fresh keys.
func New(clientID, teamID, keyID string) (*Issuer, error) {
	rsaKey, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		return nil, err
	}
	other, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		return nil, err
	}
	ec, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return nil, err
	}
	return &Issuer{
		ClientID: clientID, TeamID: teamID, KeyID: keyID, ClientKey: ec,
		rsaKey: rsaKey, rsaKID: "test-key-1", otherKey: other,
		codes: map[string]Code{}, refresh: map[string]string{}, seenFirst: map[string]bool{}, posts: map[string]int{},
		DefaultUser: User{Sub: "001234.test.apple", Email: "apple.tester@example.com", First: "Ada", Last: "Tester"},
		Now:         time.Now, KeysMaxAge: 3600,
	}, nil
}

// ClientKeyPEM is the .p8 form of the client key, as the server is configured.
func (i *Issuer) ClientKeyPEM() (string, error) {
	der, err := x509.MarshalPKCS8PrivateKey(i.ClientKey)
	if err != nil {
		return "", err
	}
	return string(pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: der})), nil
}

// RotateKey replaces the signing key under a new key id; tokens signed with the
// old key stop verifying once a client refetches the key set.
func (i *Issuer) RotateKey(kid string) error {
	k, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		return err
	}
	i.mu.Lock()
	defer i.mu.Unlock()
	i.rsaKey, i.rsaKID = k, kid
	return nil
}

// FailRevoke makes the revoke endpoint answer 500 (or stop doing so).
func (i *Issuer) FailRevoke(on bool) {
	i.mu.Lock()
	i.failRevoke = on
	i.mu.Unlock()
}

// Revoked lists the refresh tokens revoked so far.
func (i *Issuer) Revoked() []string {
	i.mu.Lock()
	defer i.mu.Unlock()
	return append([]string(nil), i.revoked...)
}

// Posts counts every POST to path ("/auth/token" or "/auth/revoke"),
// including the ones the issuer refuses.
func (i *Issuer) Posts(path string) int {
	i.mu.Lock()
	defer i.mu.Unlock()
	return i.posts[path]
}

// KeyFetches counts GET /auth/keys calls.
func (i *Issuer) KeyFetches() int {
	i.mu.Lock()
	defer i.mu.Unlock()
	return i.keysFetched
}

// NewCode registers an authorization and returns its code.
func (i *Issuer) NewCode(c Code) string {
	code := randomString(24)
	i.mu.Lock()
	i.codes[code] = c
	i.mu.Unlock()
	return code
}

// IDToken signs an identity token directly, for verifier tests.
func (i *Issuer) IDToken(c Code) (string, error) {
	i.mu.Lock()
	defer i.mu.Unlock()
	return i.signLocked(c)
}

func (i *Issuer) signLocked(c Code) (string, error) {
	now := i.Now()
	aud, iss, ttl := c.Audience, c.Issuer, c.ExpiresIn
	if aud == "" {
		aud = i.clientOf(c)
	}
	if iss == "" {
		iss = i.BaseURL
	}
	if ttl == 0 {
		ttl = 10 * time.Minute
	}
	claims := jwt.MapClaims{
		"iss": iss, "aud": aud, "sub": c.User.Sub,
		"iat": now.Unix(), "exp": now.Add(ttl).Unix(),
		"nonce": c.Nonce, "nonce_supported": true,
	}
	if c.User.Email != "" {
		claims["email"] = c.User.Email
		claims["email_verified"] = fmt.Sprint(!c.User.Unverified)
		claims["is_private_email"] = fmt.Sprint(c.User.Relay)
	}
	method := jwt.SigningMethod(jwt.SigningMethodRS256)
	if c.RS384 {
		method = jwt.SigningMethodRS384
	}
	tok := jwt.NewWithClaims(method, claims)
	key, kid := i.rsaKey, i.rsaKID
	if c.OtherKey {
		key = i.otherKey
	}
	tok.Header["kid"] = kid
	return tok.SignedString(key)
}

// Handler serves /auth/authorize, /auth/token, /auth/revoke and /auth/keys.
func (i *Issuer) Handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /auth/keys", i.serveKeys)
	mux.HandleFunc("GET /auth/authorize", i.serveAuthorize)
	mux.HandleFunc("POST /auth/token", i.serveToken)
	mux.HandleFunc("POST /auth/revoke", i.serveRevoke)
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodPost {
			i.mu.Lock()
			i.posts[r.URL.Path]++
			i.mu.Unlock()
		}
		mux.ServeHTTP(w, r)
	})
}

func (i *Issuer) serveKeys(w http.ResponseWriter, _ *http.Request) {
	i.mu.Lock()
	i.keysFetched++
	pub, kid, maxAge := &i.rsaKey.PublicKey, i.rsaKID, i.KeysMaxAge
	i.mu.Unlock()
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", fmt.Sprintf("public, max-age=%d", maxAge))
	_ = json.NewEncoder(w).Encode(map[string]any{"keys": []map[string]string{{
		"kty": "RSA", "kid": kid, "use": "sig", "alg": "RS256",
		"n": base64.RawURLEncoding.EncodeToString(pub.N.Bytes()),
		"e": base64.RawURLEncoding.EncodeToString(big.NewInt(int64(pub.E)).Bytes()),
	}}})
}

// serveAuthorize signs DefaultUser in at once and posts the result back to the
// redirect URI the way Apple's form_post response mode does, name only the
// first time the user authorizes.
func (i *Issuer) serveAuthorize(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	if q.Get("client_id") != i.ClientID || q.Get("response_type") != "code" || q.Get("response_mode") != "form_post" {
		http.Error(w, "invalid_request", http.StatusBadRequest)
		return
	}
	redirect := q.Get("redirect_uri")
	if u, err := url.Parse(redirect); err != nil || u.Host == "" {
		http.Error(w, "invalid redirect_uri", http.StatusBadRequest)
		return
	}
	fields := url.Values{"state": {q.Get("state")}}
	if q.Get("test_denied") == "1" {
		fields.Set("error", "user_cancelled_authorize")
	} else {
		user := i.DefaultUser
		fields.Set("code", i.NewCode(Code{User: user, Nonce: q.Get("nonce")}))
		i.mu.Lock()
		first := !i.seenFirst[user.Sub]
		i.seenFirst[user.Sub] = true
		i.mu.Unlock()
		if first && user.First != "" {
			blob, _ := json.Marshal(map[string]any{
				"name":  map[string]string{"firstName": user.First, "lastName": user.Last},
				"email": user.Email,
			})
			fields.Set("user", string(blob))
		}
	}
	var b strings.Builder
	b.WriteString(`<!doctype html><meta charset="utf-8"><title>Test Apple</title><body onload="document.forms[0].submit()">`)
	b.WriteString(`<form method="post" action="` + html.EscapeString(redirect) + `">`)
	for k, vs := range fields {
		b.WriteString(`<input type="hidden" name="` + html.EscapeString(k) + `" value="` + html.EscapeString(vs[0]) + `">`)
	}
	b.WriteString(`<noscript><button>Continue</button></noscript></form>`)
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	_, _ = w.Write([]byte(b.String()))
}

func (i *Issuer) clientOf(c Code) string {
	if c.ClientID != "" {
		return c.ClientID
	}
	return i.ClientID
}

func (i *Issuer) knownClient(id string) bool {
	if id == i.ClientID {
		return true
	}
	for _, n := range i.NativeClientIDs {
		if id == n {
			return true
		}
	}
	return false
}

// checkClientSecret verifies the ES256 client secret the way Apple does: the
// secret's subject is the client_id it is sent with.
func (i *Issuer) checkClientSecret(r *http.Request) bool {
	client := r.PostFormValue("client_id")
	if !i.knownClient(client) {
		return false
	}
	var rc jwt.RegisteredClaims
	tok, err := jwt.NewParser(jwt.WithValidMethods([]string{"ES256"}), jwt.WithIssuer(i.TeamID),
		jwt.WithSubject(client), jwt.WithAudience(i.BaseURL), jwt.WithExpirationRequired()).
		ParseWithClaims(r.PostFormValue("client_secret"), &rc, func(*jwt.Token) (any, error) { return &i.ClientKey.PublicKey, nil })
	return err == nil && tok.Header["kid"] == i.KeyID
}

func (i *Issuer) serveToken(w http.ResponseWriter, r *http.Request) {
	if !i.checkClientSecret(r) {
		jsonError(w, http.StatusBadRequest, "invalid_client")
		return
	}
	if r.PostFormValue("grant_type") != "authorization_code" {
		jsonError(w, http.StatusBadRequest, "unsupported_grant_type")
		return
	}
	i.mu.Lock()
	defer i.mu.Unlock()
	code := r.PostFormValue("code")
	c, ok := i.codes[code]
	if !ok || i.clientOf(c) != r.PostFormValue("client_id") {
		jsonError(w, http.StatusBadRequest, "invalid_grant")
		return
	}
	delete(i.codes, code) // single use
	if c.ExchangedSub != "" {
		c.User.Sub = c.ExchangedSub
	}
	idToken, err := i.signLocked(c)
	if err != nil {
		jsonError(w, http.StatusInternalServerError, "server_error")
		return
	}
	out := map[string]any{"access_token": randomString(16), "token_type": "Bearer", "expires_in": 3600, "id_token": idToken}
	if !c.OmitRefresh {
		rt := "r." + randomString(24)
		i.refresh[rt] = i.clientOf(c)
		out["refresh_token"] = rt
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(out)
}

func (i *Issuer) serveRevoke(w http.ResponseWriter, r *http.Request) {
	if !i.checkClientSecret(r) {
		jsonError(w, http.StatusBadRequest, "invalid_client")
		return
	}
	i.mu.Lock()
	defer i.mu.Unlock()
	if i.failRevoke {
		jsonError(w, http.StatusInternalServerError, "server_error")
		return
	}
	token := r.PostFormValue("token")
	if client, ok := i.refresh[token]; !ok || client != r.PostFormValue("client_id") {
		jsonError(w, http.StatusBadRequest, "invalid_grant")
		return
	}
	delete(i.refresh, token)
	i.revoked = append(i.revoked, token)
	w.WriteHeader(http.StatusOK)
}

func jsonError(w http.ResponseWriter, status int, code string) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(map[string]string{"error": code})
}

func randomString(n int) string {
	b := make([]byte, n)
	_, _ = rand.Read(b)
	return base64.RawURLEncoding.EncodeToString(b)
}
