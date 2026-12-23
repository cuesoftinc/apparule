package handler

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"

	"github.com/cuesoftinc/apparule/api/common/internal/capability"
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

// FitTryOn is POST /posts/{id}/try-on/fit: 200 with the fitted 3D body, or
// 202 while it is still being made.
func (h *Handlers) FitTryOn(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.FitTryOn(r.Context(), principal(r), r.PathValue("id"))
	status := http.StatusOK
	if out != nil && out.Status == "processing" {
		status = http.StatusAccepted
	}
	h.respond(w, r, status, out, err)
}

// RenderTryOn is POST /posts/{id}/try-on/render: 200 with the caller's
// picture once it is ready, or 202 while it is being made. The body is
// optional: {fabric_id, colour_id}.
func (h *Handlers) RenderTryOn(w http.ResponseWriter, r *http.Request) {
	var in service.RenderInput
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1<<20)).Decode(&in); err != nil && !errors.Is(err, io.EOF) {
		writeError(w, http.StatusUnprocessableEntity, "validation_failed", "Body must be JSON for this endpoint", nil)
		return
	}
	out, err := h.S.RenderTryOn(r.Context(), principal(r), r.PathValue("id"), in)
	status := http.StatusOK
	if out != nil && out.Status == "rendering" {
		status = http.StatusAccepted
	}
	h.respond(w, r, status, out, err)
}

// DeleteTryOnRender is DELETE /posts/{id}/try-on/render: the caller's own
// pictures of the post, rows and files.
func (h *Handlers) DeleteTryOnRender(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.DeleteTryOnRender(r.Context(), principal(r), r.PathValue("id")))
}

// RenderPortrait is POST /me/measure/portrait: 200 once the picture is
// ready, 202 while it is being made. Only a client whose X-Apparule-Handles
// lists body_choice_required is asked which body to show (409).
func (h *Handlers) RenderPortrait(w http.ResponseWriter, r *http.Request) {
	asks := capability.Handles(r.Header.Get(capability.HandlesHeader), capability.AnswerBodyChoiceRequired)
	out, err := h.S.RenderPortrait(r.Context(), principal(r), asks)
	status := http.StatusOK
	if out != nil && out.Status == "rendering" {
		status = http.StatusAccepted
	}
	h.respond(w, r, status, out, err)
}

// Portrait is GET /me/measure/portrait: the latest portrait or null.
func (h *Handlers) Portrait(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.Portrait(r.Context(), principal(r))
	if err == nil && out == nil {
		writeJSON(w, http.StatusOK, nil)
		return
	}
	h.respond(w, r, http.StatusOK, out, err)
}

// DeletePortrait is DELETE /me/measure/portrait.
func (h *Handlers) DeletePortrait(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.DeletePortrait(r.Context(), principal(r)))
}

// TryOnConsent is GET /me/try-on-consent.
func (h *Handlers) TryOnConsent(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.TryOnConsent(r.Context(), principal(r))
	h.respond(w, r, http.StatusOK, out, err)
}

// SetTryOnConsent is PUT /me/try-on-consent: {try_on_photo_consent: bool}.
func (h *Handlers) SetTryOnConsent(w http.ResponseWriter, r *http.Request) {
	var in struct {
		TryOnPhotoConsent *bool `json:"try_on_photo_consent"`
	}
	if !decode(w, r, &in) {
		return
	}
	if in.TryOnPhotoConsent == nil {
		writeError(w, http.StatusUnprocessableEntity, "validation_failed", "try_on_photo_consent is true or false", nil)
		return
	}
	out, err := h.S.SetTryOnConsent(r.Context(), principal(r), *in.TryOnPhotoConsent)
	h.respond(w, r, http.StatusOK, out, err)
}

// AttachGarment3D is POST /posts/{id}/garment-3d: the post's designer makes
// a ready sketch the post's 3D garment.
func (h *Handlers) AttachGarment3D(w http.ResponseWriter, r *http.Request) {
	var in struct {
		SketchID string `json:"sketch_id"`
	}
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.AttachGarment3D(r.Context(), principal(r), r.PathValue("id"), in.SketchID)
	h.respond(w, r, http.StatusOK, out, err)
}

// CreateGarmentSketch is POST /designer/garment-sketches.
func (h *Handlers) CreateGarmentSketch(w http.ResponseWriter, r *http.Request) {
	var in service.SketchInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.CreateGarmentSketch(r.Context(), principal(r), in)
	h.respond(w, r, http.StatusCreated, out, err)
}

// GarmentSketches is GET /designer/garment-sketches.
func (h *Handlers) GarmentSketches(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.GarmentSketches(r.Context(), principal(r))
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

// BodyLook is GET /me/body/look: the look the 3D body wears, with no build started.
func (h *Handlers) BodyLook(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.BodyLook(r.Context(), principal(r))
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
