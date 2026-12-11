package liveprovider

import (
	"crypto/hmac"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/hex"
	"io"
	"net/http"
	"time"
)

func hmacHex(secret, msg string) string {
	m := hmac.New(sha256.New, []byte(secret))
	_, _ = m.Write([]byte(msg))
	return hex.EncodeToString(m.Sum(nil))
}

// WebhookAuthOK accepts either credential Cloudflare uses: the shared secret
// in Cf-Webhook-Auth (Notifications, which carry live_input.connected,
// disconnected and errored) or the Webhook-Signature HMAC (Stream's own
// webhooks).
func WebhookAuthOK(secret string, h http.Header, body []byte, now time.Time) bool {
	if secret == "" {
		return false
	}
	if v := h.Get("Cf-Webhook-Auth"); v != "" && subtle.ConstantTimeCompare([]byte(v), []byte(secret)) == 1 {
		return true
	}
	return WebhookSignatureOK(secret, h.Get("Webhook-Signature"), body, now)
}

// WebhookHandler serves the provider's webhook: a body whose credential does
// not check is refused before anything reads it.
func WebhookHandler(g *Gateway, secret string, now func() time.Time) http.Handler {
	if now == nil {
		now = time.Now
	}
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, err := io.ReadAll(io.LimitReader(r.Body, 1<<16))
		if err != nil {
			http.Error(w, "unreadable", http.StatusBadRequest)
			return
		}
		if !WebhookAuthOK(secret, r.Header, body, now()) {
			http.Error(w, "bad signature", http.StatusUnauthorized)
			return
		}
		if err := g.HandleWebhook(r.Context(), body); err != nil {
			http.Error(w, "not handled", http.StatusInternalServerError)
			return
		}
		w.WriteHeader(http.StatusNoContent)
	})
}

// WebhookOff is the route where no webhook secret is set: it refuses every
// request, and the gateway polls instead.
func WebhookOff() http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		http.Error(w, "webhook not enabled", http.StatusForbidden)
	})
}
