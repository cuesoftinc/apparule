package handler

import (
	"net/http"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// ── Stories (docs/api.md §2.6) ──────────────────────────────────────────

func (h *Handlers) CreateStory(w http.ResponseWriter, r *http.Request) {
	var in service.StoryInput
	if !decode(w, r, &in) {
		return
	}
	p := principal(r)
	out, err := service.Idempotent(r.Context(), h.S, p, "POST /stories", r.Header.Get("Idempotency-Key"), in,
		func() (*model.Story, error) { return h.S.CreateStory(r.Context(), p, in) })
	h.respond(w, r, http.StatusCreated, out, err)
}

func (h *Handlers) StoryTray(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.StoryTray(r.Context(), principal(r), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) ProfileStories(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.ProfileStories(r.Context(), principal(r), r.PathValue("username"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) StoryViews(w http.ResponseWriter, r *http.Request) {
	var in struct {
		IDs []string `json:"ids"`
	}
	if !decode(w, r, &in) {
		return
	}
	noContent(w, r, h.S.MarkStoriesSeen(r.Context(), principal(r), in.IDs))
}

func (h *Handlers) StoryViewers(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.StoryViewers(r.Context(), principal(r), r.PathValue("id"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) DeleteStory(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.DeleteStory(r.Context(), principal(r), r.PathValue("id")))
}

func (h *Handlers) ReplyToStory(w http.ResponseWriter, r *http.Request) {
	var in service.StoryReplyInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.ReplyToStory(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusCreated, out, err)
}

// ── Reels (docs/api.md §2.7) ────────────────────────────────────────────

func (h *Handlers) ForYouReels(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.ForYouReels(r.Context(), principal(r), r.URL.Query().Get("cursor"), paging(r).Limit)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) FollowingReels(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.FollowingReels(r.Context(), principal(r), r.URL.Query().Get("cursor"), paging(r).Limit)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) ProfileReels(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.ProfileReels(r.Context(), principal(r), r.PathValue("username"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

// ReelViews always answers 204, so a client never learns the counting rule (D68).
func (h *Handlers) ReelViews(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Views []service.ViewInput `json:"views"`
	}
	if decodeQuiet(r, &in) {
		h.S.ReelViews(r.Context(), principal(r), r.PathValue("id"), in.Views)
	}
	w.WriteHeader(http.StatusNoContent)
}
