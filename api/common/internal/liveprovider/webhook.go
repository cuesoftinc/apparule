package liveprovider

import (
	"crypto/hmac"
	"crypto/sha256"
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

// WebhookHandler serves the provider's webhook: a body whose signature does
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
		if !WebhookSignatureOK(secret, r.Header.Get("Webhook-Signature"), body, now()) {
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
