package iap

import (
	"context"
	"crypto/ecdsa"
	"crypto/rand"
	"crypto/sha256"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"encoding/pem"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"time"
)

const (
	productionAPI = "https://api.storekit.itunes.apple.com"
	sandboxAPI    = "https://api.storekit-sandbox.itunes.apple.com"
)

// ErrUnknownTransaction is Apple saying it has no such transaction: what a
// forged or foreign one gets.
var ErrUnknownTransaction = errors.New("iap: Apple does not know that transaction")

// Lookup reads one transaction's current state from Apple. The client's own
// copy cannot show a refund made after it was signed.
type Lookup interface {
	Transaction(ctx context.Context, id, environment string) (*Transaction, error)
}

// ServerAPI is the App Store Server API (Get Transaction Info), signed with an
// In-App Purchase key from App Store Connect.
type ServerAPI struct {
	IssuerID string
	KeyID    string
	Key      *ecdsa.PrivateKey
	Verifier *Verifier
	HTTP     *http.Client
	// Production and Sandbox override the hosts, for tests.
	Production, Sandbox string
	Now                 func() time.Time
}

// NewServerAPI parses the PEM private key (PKCS8, "\n" sequences allowed).
func NewServerAPI(issuerID, keyID, privateKey string, v *Verifier) (*ServerAPI, error) {
	if issuerID == "" || keyID == "" || privateKey == "" {
		return nil, errors.New("iap: the App Store Server API key is not configured")
	}
	block, _ := pem.Decode([]byte(strings.ReplaceAll(privateKey, `\n`, "\n")))
	if block == nil {
		return nil, errors.New("iap: the App Store Server API key is not PEM")
	}
	k, err := x509.ParsePKCS8PrivateKey(block.Bytes)
	if err != nil {
		return nil, fmt.Errorf("iap: the App Store Server API key: %w", err)
	}
	key, ok := k.(*ecdsa.PrivateKey)
	if !ok {
		return nil, errors.New("iap: the App Store Server API key is not an EC key")
	}
	return &ServerAPI{IssuerID: issuerID, KeyID: keyID, Key: key, Verifier: v, HTTP: &http.Client{Timeout: 10 * time.Second}}, nil
}

func (a *ServerAPI) now() time.Time {
	if a.Now != nil {
		return a.Now()
	}
	return time.Now()
}

func (a *ServerAPI) token() (string, error) {
	b64 := base64.RawURLEncoding.EncodeToString
	head, _ := json.Marshal(map[string]string{"alg": "ES256", "kid": a.KeyID, "typ": "JWT"})
	now := a.now()
	body, _ := json.Marshal(map[string]any{"iss": a.IssuerID, "iat": now.Unix(), "exp": now.Add(10 * time.Minute).Unix(),
		"aud": "appstoreconnect-v1", "bid": a.Verifier.BundleID})
	signing := b64(head) + "." + b64(body)
	sum := sha256.Sum256([]byte(signing))
	r, s, err := ecdsa.Sign(rand.Reader, a.Key, sum[:])
	if err != nil {
		return "", err
	}
	sig := make([]byte, 64)
	r.FillBytes(sig[:32])
	s.FillBytes(sig[32:])
	return signing + "." + b64(sig), nil
}

// Transaction asks Apple for transaction id in the named environment and
// checks the signed answer the same way as one from the app.
func (a *ServerAPI) Transaction(ctx context.Context, id, environment string) (*Transaction, error) {
	host := or(a.Production, productionAPI)
	if environment != Production {
		host = or(a.Sandbox, sandboxAPI)
	}
	tok, err := a.token()
	if err != nil {
		return nil, err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, host+"/inApps/v1/transactions/"+url.PathEscape(id), nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("Authorization", "Bearer "+tok)
	resp, err := a.HTTP.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	raw, _ := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	switch {
	case resp.StatusCode == http.StatusNotFound:
		return nil, ErrUnknownTransaction
	case resp.StatusCode != http.StatusOK:
		return nil, fmt.Errorf("iap: App Store Server API answered %d", resp.StatusCode)
	}
	var out struct {
		Signed string `json:"signedTransactionInfo"`
	}
	if err := json.Unmarshal(raw, &out); err != nil || out.Signed == "" {
		return nil, errors.New("iap: App Store Server API answered without a transaction")
	}
	return a.Verifier.Transaction(out.Signed)
}

func or(a, b string) string {
	if a != "" {
		return a
	}
	return b
}
