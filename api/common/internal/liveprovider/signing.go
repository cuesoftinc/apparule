package liveprovider

import (
	"crypto"
	"crypto/rand"
	"crypto/rsa"
	"crypto/sha256"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"encoding/pem"
	"errors"
	"net/url"
	"strings"
	"time"
)

// Signer mints Cloudflare Stream playback tokens (RS256 JWTs) from a signing
// key made by POST /stream/keys: one token per viewer, signed here with no call
// to Cloudflare, so a show of any size costs nothing extra to admit.
type Signer struct {
	keyID string
	key   *rsa.PrivateKey
}

// NewSigner reads the key's PEM, either raw or base64 encoded as Cloudflare returns it.
func NewSigner(keyID, keyPEM string) (*Signer, error) {
	if keyID == "" || keyPEM == "" {
		return nil, errors.New("liveprovider: no signing key")
	}
	raw := []byte(keyPEM)
	if !strings.Contains(keyPEM, "-----BEGIN") {
		dec, err := base64.StdEncoding.DecodeString(keyPEM)
		if err != nil {
			return nil, errors.New("liveprovider: signing key is neither PEM nor base64 PEM")
		}
		raw = dec
	}
	block, _ := pem.Decode(raw)
	if block == nil {
		return nil, errors.New("liveprovider: signing key holds no PEM block")
	}
	if k, err := x509.ParsePKCS1PrivateKey(block.Bytes); err == nil {
		return &Signer{keyID: keyID, key: k}, nil
	}
	parsed, err := x509.ParsePKCS8PrivateKey(block.Bytes)
	if err != nil {
		return nil, errors.New("liveprovider: signing key is not an RSA private key")
	}
	k, ok := parsed.(*rsa.PrivateKey)
	if !ok {
		return nil, errors.New("liveprovider: signing key is not RSA")
	}
	return &Signer{keyID: keyID, key: k}, nil
}

// Token is a playback token for the video or live input uid, valid for ttl.
func (s *Signer) Token(uid string, now time.Time, ttl time.Duration) (string, error) {
	enc := base64.RawURLEncoding
	header, _ := json.Marshal(map[string]string{"alg": "RS256", "kid": s.keyID, "typ": "JWT"})
	claims, _ := json.Marshal(map[string]any{"sub": uid, "kid": s.keyID, "nbf": now.Add(-time.Minute).Unix(), "exp": now.Add(ttl).Unix()})
	signing := enc.EncodeToString(header) + "." + enc.EncodeToString(claims)
	sum := sha256.Sum256([]byte(signing))
	sig, err := rsa.SignPKCS1v15(rand.Reader, s.key, crypto.SHA256, sum[:])
	if err != nil {
		return "", err
	}
	return signing + "." + enc.EncodeToString(sig), nil
}

// SignManifest puts a token in place of the uid in a Cloudflare playback URL
// (https://customer-xxxx.cloudflarestream.com/<uid>/manifest/video.m3u8); any
// other address is returned as it was.
func (s *Signer) SignManifest(manifest string, now time.Time, ttl time.Duration) string {
	u, err := url.Parse(manifest)
	if err != nil || !strings.HasSuffix(u.Hostname(), ".cloudflarestream.com") {
		return manifest
	}
	parts := strings.SplitN(strings.TrimPrefix(u.Path, "/"), "/", 2)
	if len(parts) != 2 || parts[0] == "" {
		return manifest
	}
	token, err := s.Token(parts[0], now, ttl)
	if err != nil {
		return manifest
	}
	u.Path = "/" + token + "/" + parts[1]
	return u.String()
}
