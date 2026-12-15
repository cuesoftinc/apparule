package handler

import (
	"net/http"
	"strings"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// ── Live (api.md §2.9) ──────────────────────────────────────────────────

func (h *Handlers) LiveList(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.LiveList(r.Context(), principal(r), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) CreateLive(w http.ResponseWriter, r *http.Request) {
	var in service.LiveInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.CreateLive(r.Context(), principal(r), r.Header.Get("Idempotency-Key"), in)
	h.respond(w, r, http.StatusCreated, out, err)
}

// LiveIngest answers 202 with Retry-After while api/media opens the channel.
func (h *Handlers) LiveIngest(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.LiveIngest(r.Context(), principal(r), r.PathValue("id"))
	if err == nil && out == nil {
		w.Header().Set("Retry-After", "2")
		w.WriteHeader(http.StatusAccepted)
		return
	}
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) StartLive(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.StartLive(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) EndLive(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.EndLive(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) Live(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.Live(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) LiveSummary(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.LiveSummary(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) JoinLive(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.JoinLive(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) LiveComments(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.LiveComments(r.Context(), principal(r), r.PathValue("id"), r.URL.Query().Get("after"), paging(r).Limit)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) PostLiveComment(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Body string `json:"body"`
	}
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.PostLiveComment(r.Context(), principal(r), r.PathValue("id"), in.Body)
	h.respond(w, r, http.StatusCreated, out, err)
}

func (h *Handlers) LiveReact(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Kind  string `json:"kind"`
		Count int    `json:"count"`
	}
	if !decode(w, r, &in) {
		return
	}
	if in.Count == 0 {
		in.Count = 1
	}
	noContent(w, r, h.S.LiveReact(r.Context(), principal(r), r.PathValue("id"), in.Kind, in.Count))
}

func (h *Handlers) PinLiveComment(w http.ResponseWriter, r *http.Request) {
	var in struct {
		CommentID string `json:"comment_id"`
	}
	if !decode(w, r, &in) {
		return
	}
	noContent(w, r, h.S.PinLiveComment(r.Context(), principal(r), r.PathValue("id"), in.CommentID))
}

func (h *Handlers) LiveSlowMode(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Seconds *int `json:"seconds"`
	}
	if !decode(w, r, &in) {
		return
	}
	if in.Seconds == nil {
		writeError(w, http.StatusUnprocessableEntity, "validation_failed", "seconds is required", nil)
		return
	}
	noContent(w, r, h.S.SetSlowMode(r.Context(), principal(r), r.PathValue("id"), *in.Seconds))
}

func (h *Handlers) PublishReplay(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Caption string `json:"caption"`
	}
	if r.ContentLength != 0 && !decode(w, r, &in) {
		return
	}
	out, err := h.S.PublishReplay(r.Context(), principal(r), r.PathValue("id"), in.Caption)
	h.respond(w, r, http.StatusAccepted, out, err)
}

func (h *Handlers) CutLive(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Reason string `json:"reason"`
	}
	if r.ContentLength != 0 && !decode(w, r, &in) {
		return
	}
	noContent(w, r, h.S.CutLive(r.Context(), principal(r), r.PathValue("id"), in.Reason))
}

// icsSuffix splits "<id>.ics" from the {id} segment of /events/{id}.
func icsSuffix(id string) (string, bool) { return strings.CutSuffix(id, ".ics") }

func (h *Handlers) SetReplayHidden(w http.ResponseWriter, r *http.Request) {
	var in service.ReplayHiddenInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.SetReplayHidden(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusOK, out, err)
}
