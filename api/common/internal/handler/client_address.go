package handler

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"net/http"
	"strconv"
	"strings"
	"time"
)

// ClientAddressHeader carries the caller's address as the web app's /api/v1
// proxy read it: "<ip>;<unix seconds>;<hex HMAC-SHA256 of "<ip>;<unix seconds>">",
// keyed with CLIENT_ADDRESS_SECRET. The proxy reaches common through its own
// egress, so X-Forwarded-For alone names the proxy; a signed value names the
// person behind it, and nobody without the secret can write one.
const ClientAddressHeader = "X-Apparule-Client"

// clientAddressSkew is how far a signed value's time may be from now.
const clientAddressSkew = 2 * time.Minute

// SignClientAddress is the value the web proxy sends in ClientAddressHeader.
func SignClientAddress(secret, ip string, now time.Time) string {
	payload := ip + ";" + strconv.FormatInt(now.Unix(), 10)
	return payload + ";" + clientAddressMAC(secret, payload)
}

func clientAddressMAC(secret, payload string) string {
	m := hmac.New(sha256.New, []byte(secret))
	m.Write([]byte(payload))
	return hex.EncodeToString(m.Sum(nil))
}

// signedClientIP reads the address ClientAddressHeader carries when its
// signature is valid and fresh; any other value, or none, is not an address.
func signedClientIP(r *http.Request, secret string, now time.Time) (string, bool) {
	if secret == "" {
		return "", false
	}
	parts := strings.Split(r.Header.Get(ClientAddressHeader), ";")
	if len(parts) != 3 {
		return "", false
	}
	payload := parts[0] + ";" + parts[1]
	if !hmac.Equal([]byte(parts[2]), []byte(clientAddressMAC(secret, payload))) {
		return "", false
	}
	sec, err := strconv.ParseInt(parts[1], 10, 64)
	if err != nil {
		return "", false
	}
	if age := now.Sub(time.Unix(sec, 0)); age > clientAddressSkew || age < -clientAddressSkew {
		return "", false
	}
	ip, ok := parseIP(parts[0])
	if !ok {
		return "", false
	}
	return ip.String(), true
}
