package handler

import (
	"net/http"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// StaffInstanceRequests is GET /moderation/instance-requests (staff only).
func (h *Handlers) StaffInstanceRequests(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.StaffInstanceRequests(r.Context(), principal(r), r.URL.Query().Get("status"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

// SetInstanceRequestStatus is POST /moderation/instance-requests/{id}/status (staff only).
func (h *Handlers) SetInstanceRequestStatus(w http.ResponseWriter, r *http.Request) {
	var in service.InstanceStatusInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.SetInstanceRequestStatus(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusOK, out, err)
}
