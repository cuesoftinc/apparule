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

// Secrets are the two credentials the webhook route accepts: Stream is the
// HMAC key of Stream's own webhooks (Webhook-Signature), Notification the
// shared secret Cloudflare Notifications send in Cf-Webhook-Auth (they carry
// live_input.connected, disconnected and errored). An empty one is never met.
type Secrets struct {
	Stream       string
	Notification string
}

// Any reports whether the route has a credential to check at all.
func (s Secrets) Any() bool { return s.Stream != "" || s.Notification != "" }

// WebhookAuthOK accepts either credential, each against its own secret.
func WebhookAuthOK(s Secrets, h http.Header, body []byte, now time.Time) bool {
	if v := h.Get("Cf-Webhook-Auth"); v != "" && s.Notification != "" &&
		subtle.ConstantTimeCompare([]byte(v), []byte(s.Notification)) == 1 {
		return true
	}
	return s.Stream != "" && WebhookSignatureOK(s.Stream, h.Get("Webhook-Signature"), body, now)
}

// WebhookHandler serves the provider's webhook: a body whose credential does
// not check is refused before anything reads it.
func WebhookHandler(g *Gateway, secrets Secrets, now func() time.Time) http.Handler {
	if now == nil {
		now = time.Now
	}
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, err := io.ReadAll(io.LimitReader(r.Body, 1<<16))
		if err != nil {
			http.Error(w, "unreadable", http.StatusBadRequest)
			return
		}
		if !WebhookAuthOK(secrets, r.Header, body, now()) {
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
