package handler

import (
	"net/http"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// ── Staff: money outcomes and disputed orders ───────────────────────────

func (h *Handlers) MoneyOutcomes(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.MoneyOutcomes(r.Context(), principal(r), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) ResolveMoney(w http.ResponseWriter, r *http.Request) {
	var in service.ResolveMoneyInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.ResolveMoney(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusOK, out, err)
}
