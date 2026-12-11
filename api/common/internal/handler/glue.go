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

func (h *Handlers) RequestParentConsent(w http.ResponseWriter, r *http.Request) {
	var in service.ParentConsentInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.RequestParentConsent(r.Context(), principal(r), in)
	h.respond(w, r, http.StatusOK, out, err)
}

// ParentConsentLink and DecideParentConsent are the parent's page: open
// without a session (middleware.ParentConsentPath). The link's token travels
// in the body, never the path, so no request log (ours, the load
// balancer's or the web host's) records it.
func (h *Handlers) ParentConsentLink(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	var in service.ConsentDecision
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.ParentConsentLink(r.Context(), principal(r), in.Token)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) DecideParentConsent(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	var in service.ConsentDecision
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.DecideParentConsent(r.Context(), principal(r), in.Token, in)
	h.respond(w, r, http.StatusOK, out, err)
}

// AwaitingParent wraps a route a 13 to 17 account may not use until a parent
// or guardian approves it: every route not in router.parentOpen.
func (h *Handlers) AwaitingParent(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if err := service.AwaitingParent(principal(r)); err != nil {
			h.respond(w, r, http.StatusOK, nil, err)
			return
		}
		next(w, r)
	}
}

// Refusing answers check's refusal before the route runs: the capability gate
// of router.CapabilityOf.
func (h *Handlers) Refusing(check func(*service.Principal) error, next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if p := principal(r); p != nil {
			if err := check(p); err != nil {
				h.respond(w, r, http.StatusOK, nil, err)
				return
			}
		}
		next(w, r)
	}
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
