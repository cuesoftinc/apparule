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

// SetBodyLook is PUT /me/body/look: the hair, hair colour and skin tone the 3D body wears.
func (h *Handlers) SetBodyLook(w http.ResponseWriter, r *http.Request) {
	var in model.BodyLookInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.SetBodyLook(r.Context(), principal(r), in)
	h.respond(w, r, http.StatusOK, out, err)
}

// MyCuepriseStore is GET /designer/cueprise-store.
func (h *Handlers) MyCuepriseStore(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.MyCuepriseStore(r.Context(), principal(r))
	h.respond(w, r, http.StatusOK, out, err)
}

// ConnectCuepriseStore is PUT /designer/cueprise-store.
func (h *Handlers) ConnectCuepriseStore(w http.ResponseWriter, r *http.Request) {
	var in struct {
		APIURL        string `json:"api_url"`
		StorefrontURL string `json:"storefront_url"`
	}
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.ConnectCuepriseStore(r.Context(), principal(r), in.APIURL, in.StorefrontURL)
	h.respond(w, r, http.StatusOK, out, err)
}

// DisconnectCuepriseStore is DELETE /designer/cueprise-store.
func (h *Handlers) DisconnectCuepriseStore(w http.ResponseWriter, r *http.Request) {
	err := h.S.DisconnectCuepriseStore(r.Context(), principal(r))
	h.respond(w, r, http.StatusNoContent, nil, err)
}

// Shop is GET /profiles/{username}/shop.
func (h *Handlers) Shop(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.Shop(r.Context(), principal(r), r.PathValue("username"))
	h.respond(w, r, http.StatusOK, out, err)
}
