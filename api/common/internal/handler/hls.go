package handler

import (
	"errors"
	"net/http"

	"github.com/cuesoftinc/apparule/api/common/internal/hls"
)

// HLSPlaylist is GET /api/v1/hls/{post}/{token}/{file}: a playlist of a ready
// Reel whose token the API signed when it listed the Reel.
func (h *Handlers) HLSPlaylist(w http.ResponseWriter, r *http.Request) {
	if h.S.HLS == nil {
		writeError(w, http.StatusNotFound, "not_found", "No such playlist", nil)
		return
	}
	body, err := h.S.HLS.Playlist(r.Context(), r.PathValue("post"), r.PathValue("token"), r.PathValue("file"))
	switch {
	case errors.Is(err, hls.ErrDenied):
		writeError(w, http.StatusForbidden, "forbidden", "This playback link has expired", nil)
	case errors.Is(err, hls.ErrMissing):
		writeError(w, http.StatusNotFound, "not_found", "No such playlist", nil)
	case err != nil:
		fail(w, r, err)
	default:
		w.Header().Set("Content-Type", "application/vnd.apple.mpegurl")
		w.Header().Set("Cache-Control", "private, no-store")
		_, _ = w.Write(body)
	}
}
