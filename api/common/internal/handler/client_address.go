package handler

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"log/slog"
	"net/http"
	"strconv"
	"strings"
	"sync/atomic"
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

// unverifiedAddressLogGap is the least time between two warnings that a call
// carried an address that did not verify.
const unverifiedAddressLogGap = time.Minute

// lastUnverifiedAddressLog is when the last such warning was written, in Unix
// nanoseconds.
var lastUnverifiedAddressLog atomic.Int64

// warnUnverifiedClientAddress says that a call carried ClientAddressHeader but
// its value did not verify, at most once a minute so a flood of forged headers
// cannot fill the log. The web app is the only honest sender, so this is what a
// secret that differs from the web app's, or a clock too far off, shows as.
func warnUnverifiedClientAddress(ctx context.Context, now time.Time) {
	last := lastUnverifiedAddressLog.Load()
	if now.UnixNano()-last < int64(unverifiedAddressLogGap) || !lastUnverifiedAddressLog.CompareAndSwap(last, now.UnixNano()) {
		return
	}
	slog.WarnContext(ctx, "client address not verified: the web app's CLIENT_ADDRESS_SECRET must equal common's and the two clocks must agree within "+
		clientAddressSkew.String()+"; every web caller shares one sign-in source until they do")
}
