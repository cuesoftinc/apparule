package storage

import (
	"testing"
	"time"
)

func TestCDNPrefixQueryMatchesCloudCDNSignature(t *testing.T) {
	key, err := ParseCDNKey("AAECAwQFBgcICQoLDA0ODw==")
	if err != nil || len(key) != 16 {
		t.Fatalf("key: %v len %d", err, len(key))
	}
	c := CDN{Host: "video.example.com", KeyName: "k1", Key: key}
	prefix := c.URL("apparule/prd/media/video/11111111-2222-3333-4444-555555555555/")
	got := c.PrefixQuery(prefix, time.Unix(1700000000, 0))
	// Computed independently with Python hmac over the string Cloud CDN documents.
	want := "URLPrefix=aHR0cHM6Ly92aWRlby5leGFtcGxlLmNvbS9hcHBhcnVsZS9wcmQvbWVkaWEvdmlkZW8vMTExMTExMTEtMjIyMi0zMzMzLTQ0NDQtNTU1NTU1NTU1NTU1Lw==" +
		"&Expires=1700000000&KeyName=k1&Signature=ZrntddbqmAd5sc8KfAATyIhF3BA="
	if got != want {
		t.Fatalf("query\n got %s\nwant %s", got, want)
	}
}

func TestCDNEnabledNeedsEverySetting(t *testing.T) {
	full := CDN{Host: "h", KeyName: "k", Key: []byte{1}}
	if !full.Enabled() {
		t.Fatal("full settings must enable the CDN")
	}
	for _, c := range []CDN{{KeyName: "k", Key: []byte{1}}, {Host: "h", Key: []byte{1}}, {Host: "h", KeyName: "k"}} {
		if c.Enabled() {
			t.Fatalf("%+v must not enable the CDN", c)
		}
	}
}
