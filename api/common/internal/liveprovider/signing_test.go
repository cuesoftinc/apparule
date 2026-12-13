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
	"strings"
	"testing"
	"time"
)

func testKey(t *testing.T) (*rsa.PrivateKey, string) {
	t.Helper()
	k, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	block := pem.EncodeToMemory(&pem.Block{Type: "RSA PRIVATE KEY", Bytes: x509.MarshalPKCS1PrivateKey(k)})
	return k, base64.StdEncoding.EncodeToString(block)
}

func TestSignerMintsAVerifiableTokenInPlaceOfTheUID(t *testing.T) {
	k, b64 := testKey(t)
	s, err := NewSigner("key-1", b64)
	if err != nil {
		t.Fatal(err)
	}
	now := time.Date(2026, 12, 11, 12, 0, 0, 0, time.UTC)
	out := s.SignManifest("https://customer-abc.cloudflarestream.com/in1/manifest/video.m3u8", now, 5*time.Hour)
	parts := strings.Split(strings.TrimPrefix(out, "https://customer-abc.cloudflarestream.com/"), "/")
	if len(parts) != 3 || parts[1] != "manifest" || parts[2] != "video.m3u8" || parts[0] == "in1" {
		t.Fatalf("manifest %q", out)
	}
	jwt := strings.Split(parts[0], ".")
	if len(jwt) != 3 {
		t.Fatalf("token %q", parts[0])
	}
	sig, _ := base64.RawURLEncoding.DecodeString(jwt[2])
	sum := sha256.Sum256([]byte(jwt[0] + "." + jwt[1]))
	if err := rsa.VerifyPKCS1v15(&k.PublicKey, crypto.SHA256, sum[:], sig); err != nil {
		t.Fatalf("signature: %v", err)
	}
	raw, _ := base64.RawURLEncoding.DecodeString(jwt[1])
	var c struct {
		Sub string `json:"sub"`
		Kid string `json:"kid"`
		Exp int64  `json:"exp"`
	}
	_ = json.Unmarshal(raw, &c)
	if c.Sub != "in1" || c.Kid != "key-1" || c.Exp != now.Add(5*time.Hour).Unix() {
		t.Fatalf("claims %+v", c)
	}
	if same := s.SignManifest("http://localhost:8888/live/abc/", now, time.Hour); same != "http://localhost:8888/live/abc/" {
		t.Fatalf("a non-Cloudflare address was changed: %q", same)
	}
}

func TestSignerRefusesAnUnreadableKey(t *testing.T) {
	for name, pemText := range map[string]string{"empty": "", "garbage": "not a key", "no block": base64.StdEncoding.EncodeToString([]byte("hello"))} {
		if _, err := NewSigner("k", pemText); err == nil {
			t.Errorf("%s accepted", name)
		}
	}
	if _, err := NewSigner("", "x"); err == nil {
		t.Error("an empty key id accepted")
	}
}
