package handler

import (
	"net/http"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// ── Live at scale: access, running order, moderation and highlights ─────

func (h *Handlers) LiveSettings(w http.ResponseWriter, r *http.Request) {
	var in service.LiveSettingsInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.LiveSettings(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) LiveLooks(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.LiveLooks(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, map[string]any{"items": out}, err)
}

func (h *Handlers) SetLiveLooks(w http.ResponseWriter, r *http.Request) {
	var in struct {
		PostIDs []string `json:"post_ids"`
	}
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.SetLiveLooks(r.Context(), principal(r), r.PathValue("id"), in.PostIDs)
	h.respond(w, r, http.StatusOK, map[string]any{"items": out}, err)
}

func (h *Handlers) ShowLiveLook(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.ShowLiveLook(r.Context(), principal(r), r.PathValue("id"), r.PathValue("look")))
}

func (h *Handlers) HideLiveComment(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.HideLiveComment(r.Context(), principal(r), r.PathValue("id"), r.PathValue("cid")))
}

func (h *Handlers) MuteLiveViewer(w http.ResponseWriter, r *http.Request) {
	var in struct {
		AccountID string `json:"account_id"`
	}
	if !decode(w, r, &in) {
		return
	}
	noContent(w, r, h.S.MuteLiveViewer(r.Context(), principal(r), r.PathValue("id"), in.AccountID))
}

func (h *Handlers) UnmuteLiveViewer(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.UnmuteLiveViewer(r.Context(), principal(r), r.PathValue("id"), r.PathValue("account")))
}

func (h *Handlers) LiveHighlights(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.LiveHighlights(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, map[string]any{"items": out}, err)
}

func (h *Handlers) CreateHighlight(w http.ResponseWriter, r *http.Request) {
	var in struct {
		StartS  int    `json:"start_s"`
		EndS    int    `json:"end_s"`
		Caption string `json:"caption"`
	}
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.CreateHighlight(r.Context(), principal(r), r.PathValue("id"), in.StartS, in.EndS, in.Caption)
	h.respond(w, r, http.StatusAccepted, out, err)
}

func (h *Handlers) PostHighlight(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Caption string `json:"caption"`
	}
	if r.ContentLength != 0 && !decode(w, r, &in) {
		return
	}
	out, err := h.S.PostHighlight(r.Context(), principal(r), r.PathValue("id"), r.PathValue("hid"), in.Caption)
	h.respond(w, r, http.StatusAccepted, out, err)
}

func (h *Handlers) DiscardHighlight(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.DiscardHighlight(r.Context(), principal(r), r.PathValue("id"), r.PathValue("hid")))
}
