package handler

import (
	"net/http"
	"strings"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// Clients is GET /designer/clients?q=&sort=: the caller's client book.
func (h *Handlers) Clients(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	out, err := h.S.ListClients(r.Context(), principal(r), q.Get("q"), q.Get("sort"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

// CreateClient is POST /designer/clients.
func (h *Handlers) CreateClient(w http.ResponseWriter, r *http.Request) {
	var in service.ClientInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.CreateClient(r.Context(), principal(r), in)
	h.respond(w, r, http.StatusCreated, out, err)
}

// Client is GET /designer/clients/{id}.
func (h *Handlers) Client(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.Client(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

// UpdateClient is PATCH /designer/clients/{id}.
func (h *Handlers) UpdateClient(w http.ResponseWriter, r *http.Request) {
	var in service.ClientPatchInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.UpdateClient(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusOK, out, err)
}

// DeleteClient is DELETE /designer/clients/{id}.
func (h *Handlers) DeleteClient(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.DeleteClient(r.Context(), principal(r), r.PathValue("id")))
}

// CreateClientSession is POST /designer/clients/{id}/sessions: tape values
// typed by hand (measurements), or a capture on the client's behalf
// (input_height_cm, optional input_weight_kg) that answers an upload ticket.
func (h *Handlers) CreateClientSession(w http.ResponseWriter, r *http.Request) {
	if strings.HasPrefix(r.Header.Get("Content-Type"), "multipart/") {
		writeError(w, http.StatusUnprocessableEntity, "validation_failed",
			"Create the session with JSON, then upload the photos to /api/v1/uploads with its ticket", nil)
		return
	}
	var in service.ClientSessionInput
	if !decode(w, r, &in) {
		return
	}
	id, key := r.PathValue("id"), r.Header.Get("Idempotency-Key")
	if in.Method == "manual" || (in.InputHeightCM == nil && len(in.Measurements) > 0) {
		out, err := h.S.CreateClientManual(r.Context(), principal(r), id, in.Measurements, in.InputHeightCM, in.InputWeightKG, key)
		h.respond(w, r, http.StatusCreated, out, err)
		return
	}
	if in.InputHeightCM == nil {
		writeError(w, http.StatusUnprocessableEntity, "validation_failed", "input_height_cm (capture) or measurements (manual) is required", nil)
		return
	}
	out, err := h.S.CreateClientCapture(r.Context(), principal(r), id, *in.InputHeightCM, in.InputWeightKG, key)
	h.respond(w, r, http.StatusCreated, out, err)
}

// RequestClientShare is POST /designer/clients/{id}/share.
func (h *Handlers) RequestClientShare(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Username string `json:"username"`
	}
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.RequestShare(r.Context(), principal(r), r.PathValue("id"), in.Username)
	h.respond(w, r, http.StatusOK, out, err)
}

// StopClientShare is DELETE /designer/clients/{id}/share.
func (h *Handlers) StopClientShare(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.StopShare(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

// MyShares is GET /me/measurement-shares.
func (h *Handlers) MyShares(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.MyShares(r.Context(), principal(r), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

// ShareWith is POST /me/measurement-shares.
func (h *Handlers) ShareWith(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Designer string `json:"designer"`
	}
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.ShareWith(r.Context(), principal(r), in.Designer)
	h.respond(w, r, http.StatusCreated, out, err)
}

// AcceptShare is POST /me/measurement-shares/{id}/accept.
func (h *Handlers) AcceptShare(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.AcceptShare(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

// RevokeShare is DELETE /me/measurement-shares/{id}.
func (h *Handlers) RevokeShare(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.RevokeShare(r.Context(), principal(r), r.PathValue("id")))
}

// SendClientCopy is POST /designer/clients/{id}/copy: email or text the client their measurements.
func (h *Handlers) SendClientCopy(w http.ResponseWriter, r *http.Request) {
	var in service.ClientCopyInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.SendClientCopy(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusOK, out, err)
}

// ClientCopyOpen and ClientCopyOptOut are the client's page behind the emailed or texted link: open without a
// session (middleware.ClientCopyPath). The token travels in the body, never the path, so no request log records it.
func (h *Handlers) ClientCopyOpen(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	var in service.ClientCopyToken
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.OpenClientCopy(r.Context(), in.Token)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) ClientCopyOptOut(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	var in service.ClientCopyToken
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.OptOutOfClientCopies(r.Context(), in.Token)
	h.respond(w, r, http.StatusOK, out, err)
}

// RevokeClientCopies is DELETE /designer/clients/{id}/copy: stop every link already sent for the client.
func (h *Handlers) RevokeClientCopies(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.RevokeClientCopies(r.Context(), principal(r), r.PathValue("id")))
}

// AskClientConsent is POST /designer/clients/{id}/consent: email or text the client a consent link.
func (h *Handlers) AskClientConsent(w http.ResponseWriter, r *http.Request) {
	var in service.ClientConsentInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.AskClientConsent(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusOK, out, err)
}

// CancelClientConsent is DELETE /designer/clients/{id}/consent: stop a link nobody answered.
func (h *Handlers) CancelClientConsent(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.CancelClientConsent(r.Context(), principal(r), r.PathValue("id")))
}

// ClientConsentOpen and ClientConsentDecide are the shop customer's page behind the emailed or texted link: open
// without a session (middleware.ClientConsentPath). The token travels in the body, never the path, so no request log
// records it.
func (h *Handlers) ClientConsentOpen(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	var in service.ClientConsentToken
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.OpenClientConsent(r.Context(), in.Token)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) ClientConsentDecide(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	var in service.ClientConsentDecision
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.DecideClientConsent(r.Context(), in)
	h.respond(w, r, http.StatusOK, out, err)
}

// UpholdClientConsent is POST /moderation/consents/{id}/uphold (staff).
func (h *Handlers) UpholdClientConsent(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.UpholdClientConsent(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

// VoidClientConsent is POST /moderation/consents/{id}/void (staff).
func (h *Handlers) VoidClientConsent(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.VoidClientConsent(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}
