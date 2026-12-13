package proof

import (
	"bytes"
	"context"
	"crypto/ecdh"
	"crypto/ecdsa"
	"crypto/sha256"
	"crypto/x509"
	_ "embed"
	"encoding/asn1"
	"encoding/base64"
	"encoding/binary"
	"encoding/pem"
	"errors"
	"fmt"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
)

// appAttestRootPEM is Apple's App Attestation Root CA, from
// https://www.apple.com/certificateauthority/Apple_App_Attestation_Root_CA.pem
// (SHA-256 1CB9823BA28BA6AD2D33A006941DE2AE4F513EF1D4E831B9F7E0FA7B6242C932,
// valid until 15 Mar 2045).
//
//go:embed apple_app_attest_root_ca.crt
var appAttestRootPEM []byte

// AppleRoots is the pool holding Apple's App Attestation Root CA.
func AppleRoots() *x509.CertPool {
	pool := x509.NewCertPool()
	if !pool.AppendCertsFromPEM(appAttestRootPEM) {
		panic("proof: embedded Apple App Attestation Root CA does not parse")
	}
	return pool
}

// nonceOID is the extension of the attestation certificate that carries the
// nonce Apple computed from the authenticator data and the client data hash.
var nonceOID = asn1.ObjectIdentifier{1, 2, 840, 113635, 100, 8, 2}

var (
	productionAAGUID  = append([]byte("appattest"), make([]byte, 7)...)
	developmentAAGUID = []byte("appattestdevelop")
)

const (
	// authDataHeader is rpIdHash, flags and counter.
	authDataHeader = 37
	// attestedHeader adds the AAGUID and the credential id length.
	attestedHeader = authDataHeader + 16 + 2
	keyIDBytes     = sha256.Size
)

// ErrKeyUnknown is a key the server has never registered.
var ErrKeyUnknown = errors.New("proof: app attest key unknown")

// ErrKeyExists is a key registered before: App Attest attests a key once.
var ErrKeyExists = errors.New("proof: app attest key already registered")

// Key is a device key the server registered from an attestation.
type Key struct {
	// ID is base64 of the SHA-256 of the public key's uncompressed point, the
	// key id App Attest gives the app.
	ID string
	// PublicKey is the key as PKIX DER.
	PublicKey   []byte
	Counter     uint32
	Environment string
}

// KeyStore holds registered keys.
type KeyStore interface {
	Get(ctx context.Context, id string) (*Key, error)
	// Register stores a key with its counter; ErrKeyExists when the id is taken.
	Register(ctx context.Context, k Key) error
	// AdvanceCounter stores counter when it is above the stored one and says
	// whether it did, atomically.
	AdvanceCounter(ctx context.Context, id string, counter uint32) (bool, error)
}

// AppAttest judges an iPhone request. An install registers its device key once
// with an attestation, verified against Apple's root (Register); each code
// request then carries an assertion signed by that key, whose counter must keep
// rising (Check). Both are bound to the server through its one-time challenge,
// and an assertion also to the request through the client data hash.
type AppAttest struct {
	AppID       string
	Environment string
	// Roots is Apple's root; AppleRoots when nil.
	Roots      *x509.CertPool
	Keys       KeyStore
	Challenges Challenges
}

// Check judges the assertion a code request carries.
func (a *AppAttest) Check(ctx context.Context, r Request, _ time.Time) (string, error) {
	if r.KeyID == "" || r.Challenge == "" || r.Assertion == "" {
		return ReasonProofMissing, nil
	}
	if reason, err := a.spend(ctx, r.Challenge); reason != "" || err != nil {
		return reason, err
	}
	raw, ok := decodeBase64(r.Assertion)
	if !ok {
		return ReasonAssertionBad, nil
	}
	key, err := a.Keys.Get(ctx, r.KeyID)
	if errors.Is(err, ErrKeyUnknown) {
		return ReasonKeyUnknown, nil
	}
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrUnavailable, err)
	}
	if key.Environment != a.Environment {
		// registered when the server took another App Attest environment
		return ReasonKeyUnknown, nil
	}
	counter, reason := a.verifyAssertion(raw, key, ClientDataHash(Purpose, r.Binding, r.Challenge))
	if reason != "" {
		return reason, nil
	}
	advanced, err := a.Keys.AdvanceCounter(ctx, key.ID, counter)
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrUnavailable, err)
	}
	if !advanced {
		return ReasonCounterReplay, nil
	}
	return "", nil
}

// Register verifies an attestation and stores its key. The attestation is
// bound to the challenge alone: no request exists yet.
func (a *AppAttest) Register(ctx context.Context, r Request, now time.Time) (string, error) {
	if r.KeyID == "" || r.Challenge == "" || r.Attestation == "" {
		return ReasonProofMissing, nil
	}
	if reason, err := a.spend(ctx, r.Challenge); reason != "" || err != nil {
		return reason, err
	}
	raw, ok := decodeBase64(r.Attestation)
	if !ok {
		return ReasonAttestationBad, nil
	}
	key, reason := a.verifyAttestation(raw, r.KeyID, AttestClientDataHash(r.Challenge), now)
	if reason != "" {
		return reason, nil
	}
	switch err := a.Keys.Register(ctx, *key); {
	case errors.Is(err, ErrKeyExists):
		return ReasonKeyExists, nil
	case err != nil:
		return "", fmt.Errorf("%w: %w", ErrUnavailable, err)
	}
	return "", nil
}

// spend takes the challenge: it is good once, and a failed attempt uses it up.
func (a *AppAttest) spend(ctx context.Context, challenge string) (string, error) {
	spent, err := takeChallenge(ctx, a.Challenges, challenge)
	if err != nil {
		return "", err
	}
	if !spent {
		return ReasonChallengeStale, nil
	}
	return "", nil
}

// verifyAttestation follows Apple's "Validating apps that connect to your
// server": certificate chain to the App Attest root, the nonce in the leaf,
// the key id, the app id hash, a zero counter, the environment and the
// credential id.
func (a *AppAttest) verifyAttestation(raw []byte, keyID string, clientDataHash []byte, now time.Time) (*Key, string) {
	obj, err := decodeCBORMap(raw)
	if err != nil {
		return nil, ReasonAttestationBad
	}
	if f, _ := obj["fmt"].(string); f != "apple-appattest" {
		return nil, ReasonAttestationBad
	}
	authData, _ := obj["authData"].([]byte)
	stmt, _ := obj["attStmt"].(map[string]any)
	chain, _ := stmt["x5c"].([]any)
	if len(chain) < 2 || len(authData) < attestedHeader {
		return nil, ReasonAttestationBad
	}
	certs := make([]*x509.Certificate, 0, len(chain))
	for _, item := range chain {
		der, _ := item.([]byte)
		cert, err := x509.ParseCertificate(der)
		if err != nil {
			return nil, ReasonAttestationBad
		}
		certs = append(certs, cert)
	}
	leaf := certs[0]
	intermediates := x509.NewCertPool()
	for _, c := range certs[1:] {
		intermediates.AddCert(c)
	}
	roots := a.Roots
	if roots == nil {
		roots = AppleRoots()
	}
	if _, err := leaf.Verify(x509.VerifyOptions{
		Roots: roots, Intermediates: intermediates, CurrentTime: now,
		KeyUsages: []x509.ExtKeyUsage{x509.ExtKeyUsageAny},
	}); err != nil {
		return nil, ReasonAttestationBad
	}
	nonce := sha256.Sum256(append(append([]byte(nil), authData...), clientDataHash...))
	if !nonceMatches(leaf, nonce[:]) {
		return nil, ReasonAttestationBad
	}
	pub, ok := leaf.PublicKey.(*ecdsa.PublicKey)
	if !ok {
		return nil, ReasonAttestationBad
	}
	ecdhKey, err := pub.ECDH()
	if err != nil || ecdhKey.Curve() != ecdh.P256() {
		return nil, ReasonAttestationBad
	}
	point := ecdhKey.Bytes()
	id := sha256.Sum256(point)
	if want, ok := decodeBase64(keyID); !ok || !bytes.Equal(want, id[:]) {
		return nil, ReasonAttestationBad
	}
	appHash := sha256.Sum256([]byte(a.AppID))
	if !bytes.Equal(authData[:32], appHash[:]) {
		return nil, ReasonAttestationBad
	}
	if binary.BigEndian.Uint32(authData[33:37]) != 0 {
		return nil, ReasonAttestationBad
	}
	aaguid := authData[authDataHeader : authDataHeader+16]
	wantAAGUID := productionAAGUID
	if a.Environment == config.AppAttestDevelopment {
		wantAAGUID = developmentAAGUID
	}
	if !bytes.Equal(aaguid, wantAAGUID) {
		return nil, ReasonAttestationBad
	}
	credLen := int(binary.BigEndian.Uint16(authData[authDataHeader+16 : attestedHeader]))
	if credLen != keyIDBytes || len(authData) < attestedHeader+credLen || !bytes.Equal(authData[attestedHeader:attestedHeader+credLen], id[:]) {
		return nil, ReasonAttestationBad
	}
	der, err := x509.MarshalPKIXPublicKey(pub)
	if err != nil {
		return nil, ReasonAttestationBad
	}
	return &Key{ID: base64.StdEncoding.EncodeToString(id[:]), PublicKey: der, Counter: 0, Environment: a.Environment}, ""
}

// verifyAssertion checks an assertion against the stored key: the app id
// hash, the signature over the nonce, and returns the counter it carries.
func (a *AppAttest) verifyAssertion(raw []byte, key *Key, clientDataHash []byte) (uint32, string) {
	obj, err := decodeCBORMap(raw)
	if err != nil {
		return 0, ReasonAssertionBad
	}
	sig, _ := obj["signature"].([]byte)
	authData, _ := obj["authenticatorData"].([]byte)
	if len(sig) == 0 || len(authData) < authDataHeader {
		return 0, ReasonAssertionBad
	}
	appHash := sha256.Sum256([]byte(a.AppID))
	if !bytes.Equal(authData[:32], appHash[:]) {
		return 0, ReasonAssertionBad
	}
	parsed, err := x509.ParsePKIXPublicKey(key.PublicKey)
	pub, ok := parsed.(*ecdsa.PublicKey)
	if err != nil || !ok {
		return 0, ReasonAssertionBad
	}
	nonce := sha256.Sum256(append(append([]byte(nil), authData...), clientDataHash...))
	digest := sha256.Sum256(nonce[:])
	if !ecdsa.VerifyASN1(pub, digest[:], sig) {
		return 0, ReasonAssertionBad
	}
	return binary.BigEndian.Uint32(authData[33:37]), ""
}

// nonceMatches reads the nonce out of the leaf's Apple extension: a sequence
// holding the nonce as an octet string in an explicit context tag 1.
func nonceMatches(leaf *x509.Certificate, nonce []byte) bool {
	for _, ext := range leaf.Extensions {
		if !ext.Id.Equal(nonceOID) {
			continue
		}
		var seq struct {
			Nonce []byte `asn1:"tag:1,explicit"`
		}
		rest, err := asn1.Unmarshal(ext.Value, &seq)
		return err == nil && len(rest) == 0 && bytes.Equal(seq.Nonce, nonce)
	}
	return false
}

// decodeBase64 reads standard or URL-safe base64, padded or not.
func decodeBase64(s string) ([]byte, bool) {
	for _, enc := range []*base64.Encoding{base64.StdEncoding, base64.RawStdEncoding, base64.URLEncoding, base64.RawURLEncoding} {
		if b, err := enc.DecodeString(s); err == nil {
			return b, true
		}
	}
	return nil, false
}

// appleRootFingerprint is the SHA-256 of the embedded root, for tests and docs.
func appleRootFingerprint() [32]byte {
	block, _ := pem.Decode(appAttestRootPEM)
	return sha256.Sum256(block.Bytes)
}
