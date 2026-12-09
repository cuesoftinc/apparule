package handler

import (
	"io"
	"log/slog"
	"net/http"
)

// LiveWebhook is POST /webhooks/live: the channel provider's (Cloudflare
// Stream) events, passed with their signature to the live provider service,
// whose answer is returned. No signature is a 401 before anything is sent.
func (h *Handlers) LiveWebhook(w http.ResponseWriter, r *http.Request) {
	body, err := io.ReadAll(http.MaxBytesReader(w, r.Body, 64<<10))
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_body", "Body too large", nil)
		return
	}
	sig := r.Header.Get("Webhook-Signature")
	if sig == "" {
		writeError(w, http.StatusUnauthorized, "invalid_signature", "Signature missing", nil)
		return
	}
	if h.S.LiveWebhook == nil {
		writeError(w, http.StatusServiceUnavailable, "live_unavailable", "Live isn't available on this site yet", nil)
		return
	}
	answer, err := h.S.LiveWebhook(r.Context(), body, sig)
	if err != nil {
		slog.Warn("live webhook not delivered", "step", "webhook", "error", err)
		writeError(w, http.StatusBadGateway, "live_unreachable", "The live provider did not answer", nil)
		return
	}
	if answer.ContentType != "" {
		w.Header().Set("Content-Type", answer.ContentType)
	}
	w.WriteHeader(answer.Status)
	_, _ = w.Write(answer.Body)
}
