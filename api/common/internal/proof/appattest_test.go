package proof

import (
	"bytes"
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/base64"
	"encoding/binary"
	"errors"
	"math/big"
	"sync"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
)

const testAppID = "ABCDE12345.io.cuesoft.apparule"

// cborEnc writes the CBOR these fixtures need, independently of the decoder.
func cborHead(major byte, n int) []byte {
	switch {
	case n < 24:
		return []byte{major<<5 | byte(n)}
	case n < 256:
		return []byte{major<<5 | 24, byte(n)}
	default:
		return []byte{major<<5 | 25, byte(n >> 8), byte(n)}
	}
}

func cborBytes(b []byte) []byte { return append(cborHead(2, len(b)), b...) }
func cborText(s string) []byte  { return append(cborHead(3, len(s)), s...) }

func cborMap(pairs ...[]byte) []byte {
	out := cborHead(5, len(pairs)/2)
	for _, p := range pairs {
		out = append(out, p...)
	}
	return out
}

func cborArray(items ...[]byte) []byte {
	out := cborHead(4, len(items))
	for _, i := range items {
		out = append(out, i...)
	}
	return out
}

// pki is a stand-in for Apple's App Attestation CA: a P-384 root, a P-256
// intermediate and a leaf the device key signs, in Apple's shape.
type pki struct {
	rootCert  *x509.Certificate
	rootKey   *ecdsa.PrivateKey
	interCert *x509.Certificate
	interKey  *ecdsa.PrivateKey
	roots     *x509.CertPool
}

func newPKI(t *testing.T) *pki {
	t.Helper()
	rootKey, _ := ecdsa.GenerateKey(elliptic.P384(), rand.Reader)
	rootTmpl := &x509.Certificate{
		SerialNumber: big.NewInt(1), Subject: pkix.Name{CommonName: "Test App Attestation Root CA"},
		NotBefore: fixedNow.Add(-24 * time.Hour), NotAfter: fixedNow.Add(24 * time.Hour * 365),
		IsCA: true, BasicConstraintsValid: true, KeyUsage: x509.KeyUsageCertSign,
	}
	rootDER, err := x509.CreateCertificate(rand.Reader, rootTmpl, rootTmpl, &rootKey.PublicKey, rootKey)
	if err != nil {
		t.Fatal(err)
	}
	rootCert, _ := x509.ParseCertificate(rootDER)
	interKey, _ := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	interTmpl := &x509.Certificate{
		SerialNumber: big.NewInt(2), Subject: pkix.Name{CommonName: "Test App Attestation CA 1"},
		NotBefore: fixedNow.Add(-24 * time.Hour), NotAfter: fixedNow.Add(24 * time.Hour * 30),
		IsCA: true, BasicConstraintsValid: true, MaxPathLen: 0, MaxPathLenZero: true, KeyUsage: x509.KeyUsageCertSign,
	}
	interDER, err := x509.CreateCertificate(rand.Reader, interTmpl, rootCert, &interKey.PublicKey, rootKey)
	if err != nil {
		t.Fatal(err)
	}
	interCert, _ := x509.ParseCertificate(interDER)
	pool := x509.NewCertPool()
	pool.AddCert(rootCert)
	return &pki{rootCert: rootCert, rootKey: rootKey, interCert: interCert, interKey: interKey, roots: pool}
}

// device is one phone's App Attest key.
type device struct {
	key *ecdsa.PrivateKey
	id  string // base64 of SHA-256 of the uncompressed point
}

func newDevice(t *testing.T) *device {
	t.Helper()
	key, _ := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	ec, _ := key.PublicKey.ECDH()
	sum := sha256.Sum256(ec.Bytes())
	return &device{key: key, id: base64.StdEncoding.EncodeToString(sum[:])}
}

func (d *device) idBytes() []byte {
	b, _ := base64.StdEncoding.DecodeString(d.id)
	return b
}

// attestOpts break one thing about an attestation.
type attestOpts struct {
	appID      string
	counter    uint32
	aaguid     []byte
	format     string
	nonce      []byte // replaces the nonce the leaf carries
	credID     []byte // replaces the credential id
	otherChain *pki   // signs the chain instead of the trusted one
	notBefore  time.Time
	noNonceExt bool
}

func authData(appID string, flags byte, counter uint32, tail []byte) []byte {
	h := sha256.Sum256([]byte(appID))
	out := append([]byte(nil), h[:]...)
	out = append(out, flags)
	var c [4]byte
	binary.BigEndian.PutUint32(c[:], counter)
	out = append(out, c[:]...)
	return append(out, tail...)
}

func (p *pki) attestation(t *testing.T, d *device, clientDataHash []byte, o attestOpts) []byte {
	t.Helper()
	if o.appID == "" {
		o.appID = testAppID
	}
	if o.aaguid == nil {
		o.aaguid = productionAAGUID
	}
	if o.format == "" {
		o.format = "apple-appattest"
	}
	if o.credID == nil {
		o.credID = d.idBytes()
	}
	var cred [2]byte
	binary.BigEndian.PutUint16(cred[:], uint16(len(o.credID)))
	tail := append(append(append([]byte(nil), o.aaguid...), cred[:]...), o.credID...)
	tail = append(tail, 0xa0) // an empty COSE key: the verifier takes the key from the certificate
	ad := authData(o.appID, 0x40, o.counter, tail)
	nonce := sha256.Sum256(append(append([]byte(nil), ad...), clientDataHash...))
	nonceBytes := nonce[:]
	if o.nonce != nil {
		nonceBytes = o.nonce
	}
	signer := p
	if o.otherChain != nil {
		signer = o.otherChain
	}
	nb := fixedNow.Add(-time.Minute)
	if !o.notBefore.IsZero() {
		nb = o.notBefore
	}
	tmpl := &x509.Certificate{
		SerialNumber: big.NewInt(3), Subject: pkix.Name{CommonName: "0000000000000000000000000000000000000000"},
		NotBefore: nb, NotAfter: nb.Add(72 * time.Hour), KeyUsage: x509.KeyUsageDigitalSignature,
	}
	if !o.noNonceExt {
		// SEQUENCE { [1] EXPLICIT OCTET STRING nonce }, written by hand.
		value := append([]byte{0x30, byte(2 + 2 + len(nonceBytes)), 0xa1, byte(2 + len(nonceBytes)), 0x04, byte(len(nonceBytes))}, nonceBytes...)
		tmpl.ExtraExtensions = []pkix.Extension{{Id: nonceOID, Value: value}}
	}
	leafDER, err := x509.CreateCertificate(rand.Reader, tmpl, signer.interCert, &d.key.PublicKey, signer.interKey)
	if err != nil {
		t.Fatal(err)
	}
	return cborMap(
		cborText("fmt"), cborText(o.format),
		cborText("attStmt"), cborMap(
			cborText("x5c"), cborArray(cborBytes(leafDER), cborBytes(signer.interCert.Raw)),
			cborText("receipt"), cborBytes([]byte("receipt")),
		),
		cborText("authData"), cborBytes(ad),
	)
}

// assertion is what the device's key signs for one call.
func assertion(t *testing.T, d *device, appID string, counter uint32, clientDataHash []byte) []byte {
	t.Helper()
	ad := authData(appID, 0x40, counter, nil)
	nonce := sha256.Sum256(append(append([]byte(nil), ad...), clientDataHash...))
	digest := sha256.Sum256(nonce[:])
	sig, err := ecdsa.SignASN1(rand.Reader, d.key, digest[:])
	if err != nil {
		t.Fatal(err)
	}
	return cborMap(cborText("signature"), cborBytes(sig), cborText("authenticatorData"), cborBytes(ad))
}

type memKeys struct {
	mu   sync.Mutex
	keys map[string]*Key
}

func newMemKeys() *memKeys { return &memKeys{keys: map[string]*Key{}} }

func (m *memKeys) Get(_ context.Context, id string) (*Key, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	k, ok := m.keys[id]
	if !ok {
		return nil, ErrKeyUnknown
	}
	c := *k
	return &c, nil
}

func (m *memKeys) Register(_ context.Context, k Key) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	if _, ok := m.keys[k.ID]; ok {
		return ErrKeyExists
	}
	m.keys[k.ID] = &k
	return nil
}

func (m *memKeys) AdvanceCounter(_ context.Context, id string, counter uint32) (bool, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	k, ok := m.keys[id]
	if !ok || counter <= k.Counter {
		return false, nil
	}
	k.Counter = counter
	return true, nil
}

type attestEnv struct {
	pki   *pki
	keys  *memKeys
	store *ratelimit.MemorySSOStore
	check *AppAttest
	dev   *device
}

func newAttestEnv(t *testing.T) *attestEnv {
	t.Helper()
	p := newPKI(t)
	keys, store := newMemKeys(), ratelimit.NewMemorySSOStore()
	return &attestEnv{pki: p, keys: keys, store: store, dev: newDevice(t), check: &AppAttest{
		AppID: testAppID, Environment: config.AppAttestProduction, Roots: p.roots, Keys: keys, Challenges: store,
	}}
}

// challenge issues one the way the endpoint does.
func (e *attestEnv) challenge(t *testing.T) string {
	t.Helper()
	v := New(Options{IOSMode: "enforce", Challenges: e.store})
	c, err := v.IssueChallenge(context.Background(), "s")
	if err != nil {
		t.Fatal(err)
	}
	return c.Value
}

func (e *attestEnv) attestRequest(t *testing.T, o attestOpts) Request {
	t.Helper()
	ch := e.challenge(t)
	hash := AttestClientDataHash(ch)
	return Request{Platform: IOS, KeyID: e.dev.id, Challenge: ch,
		Attestation: base64.StdEncoding.EncodeToString(e.pki.attestation(t, e.dev, hash, o))}
}

func (e *attestEnv) assertRequest(t *testing.T, counter uint32) Request {
	t.Helper()
	ch := e.challenge(t)
	hash := ClientDataHash(Purpose, testBinding, ch)
	return Request{Platform: IOS, KeyID: e.dev.id, Challenge: ch, Binding: testBinding,
		Assertion: base64.StdEncoding.EncodeToString(assertion(t, e.dev, testAppID, counter, hash))}
}

// run registers a request that carries an attestation and checks any other.
func (e *attestEnv) run(t *testing.T, r Request) (string, error) {
	t.Helper()
	if r.Attestation != "" {
		return e.check.Register(context.Background(), r, fixedNow)
	}
	return e.check.Check(context.Background(), r, fixedNow)
}

func TestAttestationRegistersTheKeyThenAssertionsPass(t *testing.T) {
	e := newAttestEnv(t)
	if reason, err := e.run(t, e.attestRequest(t, attestOpts{})); reason != "" || err != nil {
		t.Fatalf("attestation: %q %v", reason, err)
	}
	k, err := e.keys.Get(context.Background(), e.dev.id)
	if err != nil || k.Counter != 0 || k.Environment != config.AppAttestProduction {
		t.Fatalf("stored key %+v %v", k, err)
	}
	for counter := uint32(1); counter <= 3; counter++ {
		if reason, err := e.run(t, e.assertRequest(t, counter)); reason != "" || err != nil {
			t.Fatalf("assertion %d: %q %v", counter, reason, err)
		}
	}
}

func TestAttestationRefusals(t *testing.T) {
	for name, tc := range map[string]struct {
		opts attestOpts
		want string
	}{
		"nonce that is not ours":      {attestOpts{nonce: bytes.Repeat([]byte{7}, 32)}, ReasonAttestationBad},
		"no nonce extension":          {attestOpts{noNonceExt: true}, ReasonAttestationBad},
		"another app":                 {attestOpts{appID: "ABCDE12345.com.evil.clone"}, ReasonAttestationBad},
		"a counter that is not zero":  {attestOpts{counter: 4}, ReasonAttestationBad},
		"the development environment": {attestOpts{aaguid: developmentAAGUID}, ReasonAttestationBad},
		"an unknown environment":      {attestOpts{aaguid: bytes.Repeat([]byte{1}, 16)}, ReasonAttestationBad},
		"another format":              {attestOpts{format: "packed"}, ReasonAttestationBad},
		"another credential id":       {attestOpts{credID: bytes.Repeat([]byte{9}, 32)}, ReasonAttestationBad},
		"a short credential id":       {attestOpts{credID: []byte{1, 2, 3}}, ReasonAttestationBad},
		"a certificate that expired":  {attestOpts{notBefore: fixedNow.Add(-100 * time.Hour)}, ReasonAttestationBad},
	} {
		t.Run(name, func(t *testing.T) {
			e := newAttestEnv(t)
			reason, err := e.run(t, e.attestRequest(t, tc.opts))
			if reason != tc.want || err != nil {
				t.Fatalf("%q %v, want %q", reason, err, tc.want)
			}
			if _, err := e.keys.Get(context.Background(), e.dev.id); !errors.Is(err, ErrKeyUnknown) {
				t.Fatalf("a refused attestation registered a key: %v", err)
			}
		})
	}
}

func TestAttestationFromAnotherCAIsRefused(t *testing.T) {
	e := newAttestEnv(t)
	forged := newPKI(t)
	reason, err := e.run(t, e.attestRequest(t, attestOpts{otherChain: forged}))
	if reason != ReasonAttestationBad || err != nil {
		t.Fatalf("%q %v", reason, err)
	}
}

func TestAttestationForAnotherKeyIdIsRefused(t *testing.T) {
	e := newAttestEnv(t)
	r := e.attestRequest(t, attestOpts{})
	r.KeyID = newDevice(t).id
	if reason, _ := e.run(t, r); reason != ReasonAttestationBad {
		t.Fatalf("%q", reason)
	}
}

func TestAttestationMadeUnderAnotherChallengeIsRefused(t *testing.T) {
	e := newAttestEnv(t)
	r := e.attestRequest(t, attestOpts{})
	r.Challenge = e.challenge(t) // a live challenge, but not the one the device attested under
	if reason, _ := e.run(t, r); reason != ReasonAttestationBad {
		t.Fatalf("%q", reason)
	}
}

func TestAttestationGarbageIsRefused(t *testing.T) {
	e := newAttestEnv(t)
	for name, payload := range map[string]string{
		"not base64": "***",
		"not cbor":   base64.StdEncoding.EncodeToString([]byte("hello")),
		"empty map":  base64.StdEncoding.EncodeToString([]byte{0xa0}),
		"an array":   base64.StdEncoding.EncodeToString([]byte{0x80}),
		"trailing":   base64.StdEncoding.EncodeToString([]byte{0xa0, 0x00}),
		"truncated":  base64.StdEncoding.EncodeToString([]byte{0xa1, 0x63, 'f', 'm'}),
		"indefinite": base64.StdEncoding.EncodeToString([]byte{0xbf, 0xff}),
	} {
		r := e.attestRequest(t, attestOpts{})
		r.Attestation = payload
		if reason, err := e.run(t, r); reason != ReasonAttestationBad || err != nil {
			t.Fatalf("%s: %q %v", name, reason, err)
		}
	}
}

func TestAttestationCannotRegisterAKeyTwice(t *testing.T) {
	e := newAttestEnv(t)
	if reason, _ := e.run(t, e.attestRequest(t, attestOpts{})); reason != "" {
		t.Fatalf("first: %q", reason)
	}
	if reason, err := e.run(t, e.attestRequest(t, attestOpts{})); reason != ReasonKeyExists || err != nil {
		t.Fatalf("second: %q %v", reason, err)
	}
}

func TestAChallengeIsSpentOnce(t *testing.T) {
	e := newAttestEnv(t)
	r := e.attestRequest(t, attestOpts{})
	if reason, _ := e.run(t, r); reason != "" {
		t.Fatalf("first: %q", reason)
	}
	// the same request again: the challenge is gone, whatever else is right
	e.keys.keys = map[string]*Key{}
	if reason, err := e.run(t, r); reason != ReasonChallengeStale || err != nil {
		t.Fatalf("replay: %q %v", reason, err)
	}
	r2 := e.attestRequest(t, attestOpts{})
	r2.Challenge = "never-issued"
	if reason, _ := e.run(t, r2); reason != ReasonChallengeStale {
		t.Fatalf("a challenge the server never issued: %q", reason)
	}
}

func TestAChallengeIsSpentEvenWhenTheProofFails(t *testing.T) {
	e := newAttestEnv(t)
	r := e.attestRequest(t, attestOpts{counter: 9})
	if reason, _ := e.run(t, r); reason != ReasonAttestationBad {
		t.Fatalf("%q", reason)
	}
	if reason, _ := e.run(t, r); reason != ReasonChallengeStale {
		t.Fatalf("a failed attempt left its challenge usable: %q", reason)
	}
}

func TestAnExpiredChallengeIsRefused(t *testing.T) {
	e := newAttestEnv(t)
	r := e.attestRequest(t, attestOpts{})
	// a store whose clock is past the challenge's life
	expired := ratelimit.NewMemorySSOStore()
	e.check.Challenges = expired
	if reason, _ := e.run(t, r); reason != ReasonChallengeStale {
		t.Fatalf("%q", reason)
	}
}

func TestAssertionCounterReplayIsRefused(t *testing.T) {
	e := newAttestEnv(t)
	e.run(t, e.attestRequest(t, attestOpts{}))
	if reason, _ := e.run(t, e.assertRequest(t, 5)); reason != "" {
		t.Fatalf("counter 5: %q", reason)
	}
	for _, counter := range []uint32{5, 4, 1, 0} {
		if reason, err := e.run(t, e.assertRequest(t, counter)); reason != ReasonCounterReplay || err != nil {
			t.Fatalf("counter %d after 5: %q %v", counter, reason, err)
		}
	}
	if reason, _ := e.run(t, e.assertRequest(t, 6)); reason != "" {
		t.Fatalf("counter 6: %q", reason)
	}
}

func TestTheSameAssertionTwiceIsRefused(t *testing.T) {
	e := newAttestEnv(t)
	e.run(t, e.attestRequest(t, attestOpts{}))
	r := e.assertRequest(t, 1)
	if reason, _ := e.run(t, r); reason != "" {
		t.Fatalf("first: %q", reason)
	}
	// the same assertion under a fresh challenge: the signature covered the old one
	r2 := r
	r2.Challenge = e.challenge(t)
	if reason, _ := e.run(t, r2); reason == "" {
		t.Fatal("an assertion replayed under a new challenge passed")
	}
}

func TestAssertionRefusals(t *testing.T) {
	e := newAttestEnv(t)
	e.run(t, e.attestRequest(t, attestOpts{}))

	other := newDevice(t)
	other.id = e.dev.id // another key's signature on this key's id
	ch := e.challenge(t)
	hash := ClientDataHash(Purpose, testBinding, ch)
	forged := Request{Platform: IOS, KeyID: e.dev.id, Challenge: ch, Binding: testBinding,
		Assertion: base64.StdEncoding.EncodeToString(assertion(t, other, testAppID, 1, hash))}
	if reason, _ := e.run(t, forged); reason != ReasonAssertionBad {
		t.Fatalf("a signature by another key: %q", reason)
	}

	r := e.assertRequest(t, 1)
	r.Binding = "another-binding-another-binding-another-1"
	if reason, _ := e.run(t, r); reason != ReasonAssertionBad {
		t.Fatalf("bound to another request: %q", reason)
	}

	ch = e.challenge(t)
	hash = ClientDataHash(Purpose, testBinding, ch)
	wrongApp := Request{Platform: IOS, KeyID: e.dev.id, Challenge: ch, Binding: testBinding,
		Assertion: base64.StdEncoding.EncodeToString(assertion(t, e.dev, "ABCDE12345.com.evil.clone", 1, hash))}
	if reason, _ := e.run(t, wrongApp); reason != ReasonAssertionBad {
		t.Fatalf("another app: %q", reason)
	}

	r = e.assertRequest(t, 1)
	r.Assertion = base64.StdEncoding.EncodeToString([]byte{0xa0})
	if reason, _ := e.run(t, r); reason != ReasonAssertionBad {
		t.Fatalf("an empty assertion: %q", reason)
	}
	if k, _ := e.keys.Get(context.Background(), e.dev.id); k.Counter != 0 {
		t.Fatalf("a refused assertion moved the counter to %d", k.Counter)
	}
}

func TestAssertionForAnUnknownKeyTellsTheClientToRegister(t *testing.T) {
	e := newAttestEnv(t)
	if reason, err := e.run(t, e.assertRequest(t, 1)); reason != ReasonKeyUnknown || err != nil {
		t.Fatalf("%q %v", reason, err)
	}
	v := New(Options{IOSMode: "enforce", IOS: e.check, Challenges: e.store})
	_, err := v.Check(context.Background(), e.assertRequest(t, 1))
	r := refusal(t, err)
	if r.Details["reason"] != ReasonKeyUnknown {
		t.Fatalf("the refusal does not tell the client why: %+v", r)
	}
}

func TestAnIPhoneProofNeedsAKeyAChallengeAndItsProof(t *testing.T) {
	e := newAttestEnv(t)
	e.run(t, e.attestRequest(t, attestOpts{}))
	for name, mutate := range map[string]func(*Request){
		"no key id":    func(r *Request) { r.KeyID = "" },
		"no challenge": func(r *Request) { r.Challenge = "" },
		"no assertion": func(r *Request) { r.Assertion = "" },
	} {
		r := e.assertRequest(t, 1)
		mutate(&r)
		if reason, _ := e.check.Check(context.Background(), r, fixedNow); reason != ReasonProofMissing {
			t.Fatalf("%s: %q", name, reason)
		}
	}
	for name, mutate := range map[string]func(*Request){
		"no key id":      func(r *Request) { r.KeyID = "" },
		"no challenge":   func(r *Request) { r.Challenge = "" },
		"no attestation": func(r *Request) { r.Attestation = "" },
	} {
		r := e.attestRequest(t, attestOpts{})
		mutate(&r)
		if reason, _ := e.check.Register(context.Background(), r, fixedNow); reason != ReasonProofMissing {
			t.Fatalf("register, %s: %q", name, reason)
		}
	}
}

func TestAKeyStoreOutageIsAnOutage(t *testing.T) {
	e := newAttestEnv(t)
	e.check.Keys = brokenKeys{}
	_, err := e.run(t, e.attestRequest(t, attestOpts{}))
	if !errors.Is(err, ErrUnavailable) {
		t.Fatalf("register: %v", err)
	}
	_, err = e.run(t, e.assertRequest(t, 1))
	if !errors.Is(err, ErrUnavailable) {
		t.Fatalf("get: %v", err)
	}
}

type brokenKeys struct{}

func (brokenKeys) Get(context.Context, string) (*Key, error) { return nil, errors.New("db down") }
func (brokenKeys) Register(context.Context, Key) error       { return errors.New("db down") }
func (brokenKeys) AdvanceCounter(context.Context, string, uint32) (bool, error) {
	return false, errors.New("db down")
}

func TestTheEmbeddedRootIsApplesAndParses(t *testing.T) {
	roots := AppleRoots()
	if len(roots.Subjects()) != 1 {
		t.Fatalf("%d roots", len(roots.Subjects()))
	}
	want := [32]byte{0x1c, 0xb9, 0x82, 0x3b, 0xa2, 0x8b, 0xa6, 0xad, 0x2d, 0x33, 0xa0, 0x06, 0x94, 0x1d, 0xe2, 0xae,
		0x4f, 0x51, 0x3e, 0xf1, 0xd4, 0xe8, 0x31, 0xb9, 0xf7, 0xe0, 0xfa, 0x7b, 0x62, 0x42, 0xc9, 0x32}
	if appleRootFingerprint() != want {
		t.Fatalf("root fingerprint %x", appleRootFingerprint())
	}
}

func TestDefaultRootsAreApples(t *testing.T) {
	e := newAttestEnv(t)
	e.check.Roots = nil // the real root: a test CA chain must not pass
	if reason, _ := e.run(t, e.attestRequest(t, attestOpts{})); reason != ReasonAttestationBad {
		t.Fatalf("a chain from a test CA passed Apple's root: %q", reason)
	}
}

func TestDevelopmentEnvironmentAcceptsOnlyDevelopmentKeys(t *testing.T) {
	e := newAttestEnv(t)
	e.check.Environment = config.AppAttestDevelopment
	if reason, _ := e.run(t, e.attestRequest(t, attestOpts{})); reason != ReasonAttestationBad {
		t.Fatalf("a production key in development: %q", reason)
	}
	e = newAttestEnv(t)
	e.check.Environment = config.AppAttestDevelopment
	if reason, err := e.run(t, e.attestRequest(t, attestOpts{aaguid: developmentAAGUID})); reason != "" || err != nil {
		t.Fatalf("a development key in development: %q %v", reason, err)
	}
}

func TestCBORDecoderRefusesWhatItShouldNot(t *testing.T) {
	deep := bytes.Repeat([]byte{0x81}, 20)
	deep = append(deep, 0x00)
	for name, in := range map[string][]byte{
		"too deep":         append([]byte{0xa1, 0x61, 'a'}, deep...),
		"duplicate key":    {0xa2, 0x61, 'a', 0x00, 0x61, 'a', 0x01},
		"integer key":      {0xa1, 0x01, 0x00},
		"float":            {0xa1, 0x61, 'a', 0xf9, 0x3c, 0x00},
		"huge byte string": {0xa1, 0x61, 'a', 0x5b, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff},
		"too many items":   append([]byte{0x98, 0xff}, make([]byte, 255)...),
	} {
		if _, err := decodeCBORMap(in); err == nil {
			t.Errorf("%s decoded", name)
		}
	}
	if m, err := decodeCBORMap([]byte{0xa1, 0x61, 'a', 0x82, 0x01, 0x20}); err != nil || m["a"] == nil {
		t.Fatalf("a plain map did not decode: %v %v", m, err)
	}
}

func TestAnAssertionSpendsItsChallengeWhateverTheOutcome(t *testing.T) {
	e := newAttestEnv(t)
	e.run(t, e.attestRequest(t, attestOpts{}))
	good := e.assertRequest(t, 1)
	if reason, _ := e.run(t, good); reason != "" {
		t.Fatalf("first: %q", reason)
	}
	again := good
	if reason, err := e.run(t, again); reason != ReasonChallengeStale || err != nil {
		t.Fatalf("the same challenge again: %q %v", reason, err)
	}
	bad := e.assertRequest(t, 2)
	bad.Binding = "another-binding-another-binding-another-1"
	if reason, _ := e.run(t, bad); reason != ReasonAssertionBad {
		t.Fatalf("a bad assertion: %q", reason)
	}
	bad.Binding = testBinding
	if reason, _ := e.run(t, bad); reason != ReasonChallengeStale {
		t.Fatalf("a failed assertion left its challenge usable: %q", reason)
	}
}

func TestAnAssertionIsRefusedWhenItsKeyWasRegisteredInAnotherEnvironment(t *testing.T) {
	e := newAttestEnv(t)
	e.run(t, e.attestRequest(t, attestOpts{}))
	e.check.Environment = config.AppAttestDevelopment
	if reason, err := e.run(t, e.assertRequest(t, 1)); reason != ReasonKeyUnknown || err != nil {
		t.Fatalf("a production key under a development server: %q %v", reason, err)
	}
	e.check.Environment = config.AppAttestProduction
	if reason, _ := e.run(t, e.assertRequest(t, 1)); reason != "" {
		t.Fatalf("the same key under its own environment: %q", reason)
	}
	if k, _ := e.keys.Get(context.Background(), e.dev.id); k.Counter != 1 {
		t.Fatalf("the refused assertion moved the counter: %d", k.Counter)
	}
}

func TestAnAssertionWithTooLittleAuthenticatorDataIsRefusedNotAPanic(t *testing.T) {
	e := newAttestEnv(t)
	e.run(t, e.attestRequest(t, attestOpts{}))
	for _, n := range []int{0, 1, 31, 32, 33, 36} {
		ch := e.challenge(t)
		short := authData(testAppID, 0x40, 1, nil)[:n]
		raw := cborMap(cborText("signature"), cborBytes([]byte{1, 2, 3}), cborText("authenticatorData"), cborBytes(short))
		r := Request{Platform: IOS, KeyID: e.dev.id, Challenge: ch, Binding: testBinding, Assertion: base64.StdEncoding.EncodeToString(raw)}
		if reason, err := e.run(t, r); reason != ReasonAssertionBad || err != nil {
			t.Fatalf("%d bytes of authenticator data: %q %v", n, reason, err)
		}
	}
	ch := e.challenge(t)
	ad := authData(testAppID, 0x40, 1, nil)
	raw := cborMap(cborText("signature"), cborBytes(nil), cborText("authenticatorData"), cborBytes(ad))
	r := Request{Platform: IOS, KeyID: e.dev.id, Challenge: ch, Binding: testBinding, Assertion: base64.StdEncoding.EncodeToString(raw)}
	if reason, _ := e.run(t, r); reason != ReasonAssertionBad {
		t.Fatalf("an empty signature: %q", reason)
	}
}

func TestAnAttestationOverTheWireIsBoundToItsChallengeByAFixedPurpose(t *testing.T) {
	e := newAttestEnv(t)
	r := e.attestRequest(t, attestOpts{})
	// made under the assertion's hash instead of the attestation's
	ch := e.challenge(t)
	wrong := base64.StdEncoding.EncodeToString(e.pki.attestation(t, e.dev, ClientDataHash(Purpose, "", ch), attestOpts{}))
	r2 := Request{Platform: IOS, KeyID: e.dev.id, Challenge: ch, Attestation: wrong}
	if reason, _ := e.run(t, r2); reason != ReasonAttestationBad {
		t.Fatalf("an attestation under another purpose: %q", reason)
	}
	if reason, _ := e.run(t, r); reason != "" {
		t.Fatalf("the right one: %q", reason)
	}
}
