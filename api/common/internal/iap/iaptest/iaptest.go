// Package iaptest signs StoreKit-shaped JWS values with a throwaway root, for
// tests of code that verifies Apple's signatures.
package iaptest

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/asn1"
	"encoding/base64"
	"encoding/json"
	"math/big"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/iap"
)

// Issuer is a root, an intermediate and a leaf, built the way Apple's are.
type Issuer struct {
	Root  *x509.Certificate
	chain []string
	key   *ecdsa.PrivateKey
	now   time.Time
}

func newCert(tmpl, parent *x509.Certificate, pub *ecdsa.PublicKey, signer *ecdsa.PrivateKey) (*x509.Certificate, []byte) {
	der, err := x509.CreateCertificate(rand.Reader, tmpl, parent, pub, signer)
	if err != nil {
		panic(err)
	}
	c, err := x509.ParseCertificate(der)
	if err != nil {
		panic(err)
	}
	return c, der
}

func template(serial int64, cn string, ca bool, marker asn1.ObjectIdentifier, now time.Time) *x509.Certificate {
	t := &x509.Certificate{SerialNumber: big.NewInt(serial), Subject: pkix.Name{CommonName: cn},
		NotBefore: now.Add(-time.Hour), NotAfter: now.Add(24 * time.Hour), BasicConstraintsValid: true, IsCA: ca}
	if ca {
		t.KeyUsage = x509.KeyUsageCertSign
	} else {
		t.KeyUsage = x509.KeyUsageDigitalSignature
	}
	if marker != nil {
		t.ExtraExtensions = []pkix.Extension{{Id: marker, Value: []byte{5, 0}}}
	}
	return t
}

// New makes an issuer valid around now.
func New(now time.Time, withMarkers bool) *Issuer {
	gen := func() *ecdsa.PrivateKey {
		k, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
		if err != nil {
			panic(err)
		}
		return k
	}
	rootKey, midKey, leafKey := gen(), gen(), gen()
	var midMark, leafMark asn1.ObjectIdentifier
	if withMarkers {
		midMark, leafMark = asn1.ObjectIdentifier{1, 2, 840, 113635, 100, 6, 2, 1}, asn1.ObjectIdentifier{1, 2, 840, 113635, 100, 6, 11, 1}
	}
	rootT := template(1, "Test Root", true, nil, now)
	root, rootDER := newCert(rootT, rootT, &rootKey.PublicKey, rootKey)
	mid, midDER := newCert(template(2, "Test Intermediate", true, midMark, now), root, &midKey.PublicKey, rootKey)
	_, leafDER := newCert(template(3, "Test Leaf", false, leafMark, now), mid, &leafKey.PublicKey, midKey)
	enc := base64.StdEncoding.EncodeToString
	return &Issuer{Root: root, chain: []string{enc(leafDER), enc(midDER), enc(rootDER)}, key: leafKey, now: now}
}

// Verifier trusts this issuer's root.
func (i *Issuer) Verifier(bundle string, sandbox bool) *iap.Verifier {
	pool := x509.NewCertPool()
	pool.AddCert(i.Root)
	return &iap.Verifier{Roots: pool, BundleID: bundle, Sandbox: sandbox, Now: func() time.Time { return i.now }}
}

// Sign makes a compact JWS of payload.
func (i *Issuer) Sign(payload any) string {
	header, _ := json.Marshal(map[string]any{"alg": "ES256", "x5c": i.chain})
	body, _ := json.Marshal(payload)
	b64 := base64.RawURLEncoding.EncodeToString
	signing := b64(header) + "." + b64(body)
	sum := sha256.Sum256([]byte(signing))
	r, s, err := ecdsa.Sign(rand.Reader, i.key, sum[:])
	if err != nil {
		panic(err)
	}
	sig := make([]byte, 64)
	r.FillBytes(sig[:32])
	s.FillBytes(sig[32:])
	return signing + "." + b64(sig)
}

// Transaction is a signedTransactionInfo for t.
func (i *Issuer) Transaction(t iap.Transaction) string { return i.Sign(t) }

// Notification is a signedPayload carrying signedTransaction (may be empty).
func (i *Issuer) Notification(uuid, kind, subtype, bundle, env, signedTransaction string) string {
	n := map[string]any{"notificationType": kind, "subtype": subtype, "notificationUUID": uuid, "version": "2.0",
		"data": map[string]any{"bundleId": bundle, "environment": env, "signedTransactionInfo": signedTransaction}}
	return i.Sign(n)
}
