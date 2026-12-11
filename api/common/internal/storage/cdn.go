package storage

import (
	"crypto/hmac"
	"crypto/sha1" //nolint:gosec // Cloud CDN signs with HMAC-SHA1.
	"encoding/base64"
	"strconv"
	"strings"
	"time"
)

// CDN signs Cloud CDN URL prefixes: one signature covers every URL under a
// prefix, so a manifest's segments share it.
type CDN struct {
	Host    string
	KeyName string
	// Key is the raw 128-bit signing key.
	Key []byte
}

// Enabled reports whether the host, key name and key are all set.
func (c CDN) Enabled() bool { return c.Host != "" && c.KeyName != "" && len(c.Key) > 0 }

// URL is the public URL of an object key on the CDN host.
func (c CDN) URL(key string) string { return "https://" + c.Host + "/" + strings.TrimLeft(key, "/") }

// PrefixQuery is the signed query (URLPrefix, Expires, KeyName, Signature) that
// authorises every URL starting with prefix until expires.
func (c CDN) PrefixQuery(prefix string, expires time.Time) string {
	signed := "URLPrefix=" + base64.URLEncoding.EncodeToString([]byte(prefix)) +
		"&Expires=" + strconv.FormatInt(expires.Unix(), 10) +
		"&KeyName=" + c.KeyName
	mac := hmac.New(sha1.New, c.Key)
	mac.Write([]byte(signed))
	return signed + "&Signature=" + base64.URLEncoding.EncodeToString(mac.Sum(nil))
}

// ParseCDNKey decodes the base64url key Cloud CDN stores.
func ParseCDNKey(s string) ([]byte, error) {
	s = strings.TrimSpace(s)
	b, err := base64.URLEncoding.DecodeString(s)
	if err != nil {
		b, err = base64.RawURLEncoding.DecodeString(s)
	}
	return b, err
}
