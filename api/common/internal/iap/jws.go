package iap

import (
	"crypto/ecdsa"
	"crypto/sha256"
	"crypto/x509"
	_ "embed"
	"encoding/asn1"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"math/big"
	"strings"
	"time"
)

//go:embed AppleRootCA-G3.cer
var appleRootG3 []byte

var (
	// ErrBadJWS is a signed value Apple did not sign, or one that is malformed.
	ErrBadJWS = errors.New("iap: the signed value is not valid")

	// Apple marks the receipt-signing leaf and the intermediate that issued it.
	oidLeaf         = asn1.ObjectIdentifier{1, 2, 840, 113635, 100, 6, 11, 1}
	oidIntermediate = asn1.ObjectIdentifier{1, 2, 840, 113635, 100, 6, 2, 1}
	oidApplePrefix  = asn1.ObjectIdentifier{1, 2, 840, 113635, 100, 6}
)

// Verifier checks Apple's JWS values (StoreKit 2 transactions and App Store
// Server Notifications v2) against a root and the bundle that owns them.
type Verifier struct {
	Roots    *x509.CertPool
	BundleID string
	// Sandbox lets Sandbox and Xcode transactions through (staging); a
	// production deployment accepts Production only.
	Sandbox bool
	Now     func() time.Time
}

// NewVerifier trusts Apple Root CA - G3, the root of every StoreKit signature.
func NewVerifier(bundleID string, sandbox bool) (*Verifier, error) {
	root, err := x509.ParseCertificate(appleRootG3)
	if err != nil {
		return nil, err
	}
	pool := x509.NewCertPool()
	pool.AddCert(root)
	return &Verifier{Roots: pool, BundleID: bundleID, Sandbox: sandbox, Now: time.Now}, nil
}

type jwsHeader struct {
	Alg string   `json:"alg"`
	X5C []string `json:"x5c"`
}

// Transaction is the part of a StoreKit 2 JWSTransactionDecodedPayload promotion reads.
type Transaction struct {
	TransactionID         string `json:"transactionId"`
	OriginalTransactionID string `json:"originalTransactionId"`
	BundleID              string `json:"bundleId"`
	ProductID             string `json:"productId"`
	Type                  string `json:"type"`
	AppAccountToken       string `json:"appAccountToken"`
	Environment           string `json:"environment"`
	Quantity              int    `json:"quantity"`
	PurchaseDate          int64  `json:"purchaseDate"`
	RevocationDate        int64  `json:"revocationDate"`
	RevocationReason      int    `json:"revocationReason"`
	Currency              string `json:"currency"`
	Price                 int64  `json:"price"`
	Storefront            string `json:"storefront"`
}

// Notification is an App Store Server Notification v2 payload.
type Notification struct {
	NotificationType string `json:"notificationType"`
	Subtype          string `json:"subtype"`
	NotificationUUID string `json:"notificationUUID"`
	Data             struct {
		Environment           string `json:"environment"`
		BundleID              string `json:"bundleId"`
		SignedTransactionInfo string `json:"signedTransactionInfo"`
	} `json:"data"`
}

// Environments Apple names.
const (
	Production = "Production"
	Sandbox    = "Sandbox"
	Xcode      = "Xcode"
)

// payload checks the signature and the certificate chain of a compact JWS and
// returns its decoded payload.
func (v *Verifier) payload(token string) ([]byte, error) {
	parts := strings.Split(token, ".")
	if len(parts) != 3 {
		return nil, ErrBadJWS
	}
	rawHeader, err := base64.RawURLEncoding.DecodeString(parts[0])
	if err != nil {
		return nil, ErrBadJWS
	}
	var h jwsHeader
	if json.Unmarshal(rawHeader, &h) != nil || h.Alg != "ES256" || len(h.X5C) < 2 || len(h.X5C) > 4 {
		return nil, ErrBadJWS
	}
	certs := make([]*x509.Certificate, len(h.X5C))
	for i, c := range h.X5C {
		der, err := base64.StdEncoding.DecodeString(c)
		if err != nil {
			return nil, ErrBadJWS
		}
		if certs[i], err = x509.ParseCertificate(der); err != nil {
			return nil, ErrBadJWS
		}
		certs[i].UnhandledCriticalExtensions = withoutApple(certs[i].UnhandledCriticalExtensions)
	}
	leaf, mid := certs[0], certs[1]
	if !hasExtension(leaf, oidLeaf) || !hasExtension(mid, oidIntermediate) {
		return nil, ErrBadJWS
	}
	inter := x509.NewCertPool()
	for _, c := range certs[1:] {
		inter.AddCert(c)
	}
	if _, err := leaf.Verify(x509.VerifyOptions{Roots: v.Roots, Intermediates: inter, CurrentTime: v.Now(),
		KeyUsages: []x509.ExtKeyUsage{x509.ExtKeyUsageAny}}); err != nil {
		return nil, fmt.Errorf("%w: chain: %v", ErrBadJWS, err)
	}
	pub, ok := leaf.PublicKey.(*ecdsa.PublicKey)
	if !ok {
		return nil, ErrBadJWS
	}
	sig, err := base64.RawURLEncoding.DecodeString(parts[2])
	if err != nil || len(sig) != 64 {
		return nil, ErrBadJWS
	}
	sum := sha256.Sum256([]byte(parts[0] + "." + parts[1]))
	r, s := new(big.Int).SetBytes(sig[:32]), new(big.Int).SetBytes(sig[32:])
	if !ecdsa.Verify(pub, sum[:], r, s) {
		return nil, ErrBadJWS
	}
	body, err := base64.RawURLEncoding.DecodeString(parts[1])
	if err != nil {
		return nil, ErrBadJWS
	}
	return body, nil
}

func hasExtension(c *x509.Certificate, oid asn1.ObjectIdentifier) bool {
	for _, e := range c.Extensions {
		if e.Id.Equal(oid) {
			return true
		}
	}
	return false
}

// withoutApple drops Apple's own marker extensions from the critical ones Go
// does not know; any other unknown critical extension still fails the chain.
func withoutApple(in []asn1.ObjectIdentifier) []asn1.ObjectIdentifier {
	var out []asn1.ObjectIdentifier
	for _, oid := range in {
		if len(oid) > len(oidApplePrefix) && oid[:len(oidApplePrefix)].Equal(oidApplePrefix) {
			continue
		}
		out = append(out, oid)
	}
	return out
}

// Errors a transaction can fail with once its signature is good.
var (
	ErrWrongBundle      = errors.New("iap: the transaction is for another app")
	ErrWrongEnvironment = errors.New("iap: the transaction is from an environment this deployment does not accept")
)

func (v *Verifier) environmentOK(env string) bool {
	return env == Production || v.Sandbox && (env == Sandbox || env == Xcode)
}

// Transaction verifies a signedTransactionInfo: Apple's signature, this app's
// bundle id, an accepted environment. The product, the buyer and whether the
// transaction was used before are the caller's checks.
func (v *Verifier) Transaction(signed string) (*Transaction, error) {
	body, err := v.payload(signed)
	if err != nil {
		return nil, err
	}
	var t Transaction
	if json.Unmarshal(body, &t) != nil || t.TransactionID == "" || t.ProductID == "" {
		return nil, ErrBadJWS
	}
	if t.BundleID != v.BundleID {
		return nil, ErrWrongBundle
	}
	if !v.environmentOK(t.Environment) {
		return nil, ErrWrongEnvironment
	}
	return &t, nil
}

// Notification verifies a signedPayload and, when it carries one, the
// transaction inside it; tx is nil for a notification without a transaction.
func (v *Verifier) Notification(signed string) (*Notification, *Transaction, error) {
	body, err := v.payload(signed)
	if err != nil {
		return nil, nil, err
	}
	var n Notification
	if json.Unmarshal(body, &n) != nil || n.NotificationUUID == "" || n.NotificationType == "" {
		return nil, nil, ErrBadJWS
	}
	if n.Data.BundleID != v.BundleID {
		return nil, nil, ErrWrongBundle
	}
	if !v.environmentOK(n.Data.Environment) {
		return nil, nil, ErrWrongEnvironment
	}
	if n.Data.SignedTransactionInfo == "" {
		return &n, nil, nil
	}
	tx, err := v.Transaction(n.Data.SignedTransactionInfo)
	return &n, tx, err
}
