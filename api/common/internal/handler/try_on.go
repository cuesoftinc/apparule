package handler

import (
	"net/http"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// TryOn is GET /posts/{id}/try-on.
func (h *Handlers) TryOn(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.TryOn(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

// SetTryOnGarment is PUT /posts/{id}/try-on: the post's designer describes
// its garment.
func (h *Handlers) SetTryOnGarment(w http.ResponseWriter, r *http.Request) {
	var in model.TryOnGarment
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.SetTryOnGarment(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusOK, out, err)
}

// SaveTryOnChoice is PUT /posts/{id}/try-on/choice.
func (h *Handlers) SaveTryOnChoice(w http.ResponseWriter, r *http.Request) {
	var in struct {
		FabricID *string `json:"fabric_id"`
		ColourID *string `json:"colour_id"`
	}
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.SaveTryOnChoice(r.Context(), principal(r), r.PathValue("id"), in.FabricID, in.ColourID)
	h.respond(w, r, http.StatusOK, out, err)
}

// Countries is GET /countries.
func (h *Handlers) Countries(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, max-age=86400")
	h.respond(w, r, http.StatusOK, model.Page[model.Country]{Items: service.Countries()}, nil)
}

// FxRates is GET /fx-rates.
func (h *Handlers) FxRates(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.FxRates(r.Context(), principal(r))
	h.respond(w, r, http.StatusOK, out, err)
}

// PayoutBanks is GET /designer/banks: the banks of the designer's own
// country.
func (h *Handlers) PayoutBanks(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.PayoutBanks(r.Context(), principal(r))
	h.respond(w, r, http.StatusOK, out, err)
}

// BodyModel is GET /me/body: the caller's 3D body, fitted to their newest saved measurements.
func (h *Handlers) BodyModel(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.BodyModel(r.Context(), principal(r))
	h.respond(w, r, http.StatusOK, out, err)
}
