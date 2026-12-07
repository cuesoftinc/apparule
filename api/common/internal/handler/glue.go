package handler

import (
	"net/http"
	"strconv"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// The safety-feed-glue routes (docs/social-contract.md §2): the age band, the
// blocked list and reposts. The feed, reports, blocks and the staff queue keep
// their handlers in handler.go.

func (h *Handlers) SetAgeBand(w http.ResponseWriter, r *http.Request) {
	var in service.AgeBandInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.SetAgeBand(r.Context(), principal(r), in)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) Blocks(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.BlockedAccounts(r.Context(), principal(r), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) Repost(on bool) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		out, err := h.S.SetRepost(r.Context(), principal(r), r.PathValue("id"), on)
		h.respond(w, r, http.StatusOK, out, err)
	}
}

func (h *Handlers) Reposts(w http.ResponseWriter, r *http.Request) {
	limit, err := strconv.Atoi(r.URL.Query().Get("limit"))
	if err != nil || limit <= 0 {
		limit = 50
	}
	out, err := h.S.Reposts(r.Context(), principal(r), r.PathValue("username"), r.URL.Query().Get("cursor"), min(limit, 100))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) UnderReview(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.UnderReview(r.Context(), principal(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) UnderReviewItem(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.UnderReviewItem(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) AskRestrictionReview(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.AskRestrictionReview(r.Context(), principal(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) Tagged(w http.ResponseWriter, r *http.Request) {
	limit, err := strconv.Atoi(r.URL.Query().Get("limit"))
	if err != nil || limit <= 0 {
		limit = 50
	}
	out, err := h.S.Tagged(r.Context(), principal(r), r.PathValue("username"), r.URL.Query().Get("cursor"), min(limit, 100))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) UntagSelf(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.UntagSelf(r.Context(), principal(r), r.PathValue("id")))
}
