package handler

import "net/http"

// Capabilities is GET /api/v1/capabilities: which optional parts this
// deployment runs (uploads_images, uploads_video, reels, live, ads_media,
// realtime), as booleans only, derived from its settings at start. Public and
// cacheable for a minute, so a client can hide an entry point before sign-in.
func (h *Handlers) Capabilities(w http.ResponseWriter, _ *http.Request) {
	w.Header().Set("Cache-Control", providersCacheControl)
	writeJSON(w, http.StatusOK, h.S.CapabilityReport())
}
