package handler

import (
	"net/http"

	"github.com/cuesoftinc/apparule/api/common/internal/capability"
)

// Capabilities is GET /api/v1/capabilities: which optional parts this
// deployment runs (uploads_images, uploads_video, reels, live, ads_media,
// realtime, buy_promotion), as booleans only, derived from its settings at
// start; a store build's X-Apparule-Store can only turn buy_promotion off.
// Public and cacheable for a minute, so a client can hide an entry point
// before sign-in.
func (h *Handlers) Capabilities(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", providersCacheControl)
	w.Header().Add("Vary", capability.StoreHeader)
	writeJSON(w, http.StatusOK, h.S.CapabilityReportFor(r.Header.Get(capability.StoreHeader)))
}
