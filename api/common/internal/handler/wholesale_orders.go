package handler

import (
	"net/http"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// optionalBody decodes a JSON body when the request has one.
func optionalBody[T any](w http.ResponseWriter, r *http.Request, in *T) bool {
	return r.ContentLength == 0 || decode(w, r, in)
}

func (h *Handlers) CreateWholesaleOrder(w http.ResponseWriter, r *http.Request) {
	var in service.OrderInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.CreateWholesaleOrder(r.Context(), principal(r), r.PathValue("username"), in)
	h.respond(w, r, http.StatusCreated, out, err)
}

func (h *Handlers) MyWholesaleOrders(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	out, err := h.S.MyWholesaleOrders(r.Context(), principal(r), q.Get("as"), q.Get("state"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) WholesaleOrder(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.WholesaleOrder(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) AcceptWholesaleOrder(w http.ResponseWriter, r *http.Request) {
	var in service.OrderAcceptInput
	if !optionalBody(w, r, &in) {
		return
	}
	out, err := h.S.AcceptWholesaleOrder(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) DeclineWholesaleOrder(w http.ResponseWriter, r *http.Request) {
	var in service.OrderNoteInput
	if !optionalBody(w, r, &in) {
		return
	}
	out, err := h.S.DeclineWholesaleOrder(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) CancelWholesaleOrder(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.CancelWholesaleOrder(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) FulfillWholesaleOrder(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.FulfillWholesaleOrder(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) RequestSample(w http.ResponseWriter, r *http.Request) {
	var in service.SampleInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.RequestSample(r.Context(), principal(r), r.PathValue("username"), in)
	h.respond(w, r, http.StatusCreated, out, err)
}

func (h *Handlers) MySampleRequests(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	out, err := h.S.MySampleRequests(r.Context(), principal(r), q.Get("as"), q.Get("state"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) ApproveSample(w http.ResponseWriter, r *http.Request) {
	var in service.OrderNoteInput
	if !optionalBody(w, r, &in) {
		return
	}
	out, err := h.S.ApproveSample(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) DeclineSample(w http.ResponseWriter, r *http.Request) {
	var in service.OrderNoteInput
	if !optionalBody(w, r, &in) {
		return
	}
	out, err := h.S.DeclineSample(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) ShipSample(w http.ResponseWriter, r *http.Request) {
	var in service.OrderNoteInput
	if !optionalBody(w, r, &in) {
		return
	}
	out, err := h.S.ShipSample(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) LineSheet(w http.ResponseWriter, r *http.Request) {
	body, err := h.S.LineSheetCSV(r.Context(), principal(r), r.PathValue("username"))
	if err != nil {
		fail(w, r, err)
		return
	}
	w.Header().Set("Content-Type", "text/csv; charset=utf-8")
	w.Header().Set("Content-Disposition", `attachment; filename="line-sheet.csv"`)
	_, _ = w.Write([]byte(body))
}
