package service

import (
	"crypto/hmac"
	"crypto/sha512"
	"encoding/hex"
	"errors"
	"fmt"
	"net/http"
	"strconv"
	"strings"
	"time"
)

// signatureTolerance is how far the Paystack-Signature timestamp may be from this server's clock (Paystack's own
// verifiers use 300 s).
const signatureTolerance = 5 * time.Minute

// Webhook signature schemes, logged with each verified event so the move off the secret key can be proved.
const (
	schemeSigningSecret = "signing_secret"
	schemeSecretKey     = "secret_key"
)

// verifyPaystackSignature checks the Paystack-Signature header, `t=<unix seconds>,v1=<key id>:<hex>[,v1=...]`:
// each hex is HMAC-SHA512 over `<t>.<raw body>` keyed with the whole whsec_ secret, and during a rotation Paystack
// sends one v1 per live secret; a v1 without its key id is ignored. It passes when any v1 matches any of secrets within the tolerance.
func verifyPaystackSignature(body []byte, header string, secrets []string, now time.Time) bool {
	if header == "" || len(secrets) == 0 {
		return false
	}
	var ts string
	var sigs [][]byte
	for _, part := range strings.Split(header, ",") {
		key, value, ok := strings.Cut(strings.TrimSpace(part), "=")
		if !ok {
			continue
		}
		switch key {
		case "t":
			if ts != "" {
				return false
			}
			ts = value
		case "v1":
			i := strings.LastIndexByte(value, ':')
			if i <= 0 {
				continue // every signature names its key id: <kid>:<hex>
			}
			value = value[i+1:]
			if b, err := hex.DecodeString(strings.ToLower(value)); err == nil && len(b) == sha512.Size {
				sigs = append(sigs, b)
			}
		}
	}
	t, err := strconv.ParseInt(ts, 10, 64)
	if err != nil || t < 0 || len(sigs) == 0 {
		return false
	}
	if d := now.Sub(time.Unix(t, 0)); d > signatureTolerance || d < -signatureTolerance {
		return false
	}
	for _, secret := range secrets {
		mac := hmac.New(sha512.New, []byte(secret))
		mac.Write([]byte(ts + "."))
		mac.Write(body)
		want := mac.Sum(nil)
		for _, sig := range sigs {
			if hmac.Equal(want, sig) {
				return true
			}
		}
	}
	return false
}

// verifyLegacySignature checks X-Paystack-Signature, HMAC-SHA512 of the body with the secret key. Paystack never
// signs with a restricted key, so only an sk_ key can verify it.
func verifyLegacySignature(body []byte, header, secretKey string) bool {
	if header == "" || !strings.HasPrefix(secretKey, "sk_") {
		return false
	}
	mac := hmac.New(sha512.New, []byte(secretKey))
	mac.Write(body)
	return hmac.Equal([]byte(hex.EncodeToString(mac.Sum(nil))), []byte(strings.ToLower(header)))
}

// testKey says whether a Paystack API key is a test-mode secret or restricted key.
func testKey(key string) bool {
	key = strings.TrimSpace(key)
	return strings.HasPrefix(key, "sk_test_") || strings.HasPrefix(key, "rk_test_")
}

// liveKey says whether a Paystack API key is a live-mode secret or restricted key.
func liveKey(key string) bool {
	key = strings.TrimSpace(key)
	return strings.HasPrefix(key, "sk_live_") || strings.HasPrefix(key, "rk_live_")
}

// paystackHTTPError is a Paystack answer outside 2xx. A 4xx other than 429 will not change on a retry (a key
// missing a scope, an unknown reference), so a webhook acknowledges it and raises it instead of failing.
type paystackHTTPError struct {
	What string
	Code int
}

func (e *paystackHTTPError) Error() string {
	return fmt.Sprintf("Paystack %s returned HTTP %d", e.What, e.Code)
}

// errPaystackModeMismatch is a transaction from the other mode (test or live) than the configured key's.
var errPaystackModeMismatch = errors.New("Paystack transaction environment does not match configured key")

// permanentLookupFailure says whether a Paystack lookup failed in a way a retry cannot fix.
func permanentLookupFailure(err error) bool {
	var h *paystackHTTPError
	if errors.As(err, &h) {
		switch h.Code {
		case http.StatusRequestTimeout, http.StatusLocked, http.StatusTooEarly, http.StatusTooManyRequests:
			return false // worth another delivery
		}
		return h.Code >= 400 && h.Code < 500
	}
	return errors.Is(err, errPaystackModeMismatch)
}
