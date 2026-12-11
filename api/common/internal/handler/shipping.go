package handler

import (
	"errors"
	"io"
	"log/slog"
	"net/http"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/shipping"
)

func (h *Handlers) ShipFrom(w http.ResponseWriter, r *http.Request) {
	a, err := h.S.ShipFrom(r.Context(), principal(r))
	h.respond(w, r, http.StatusOK, map[string]any{"ship_from": a}, err)
}

func (h *Handlers) SetShipFrom(w http.ResponseWriter, r *http.Request) {
	var in shipping.Address
	if !decode(w, r, &in) {
		return
	}
	a, err := h.S.SetShipFrom(r.Context(), principal(r), in)
	h.respond(w, r, http.StatusOK, map[string]any{"ship_from": a}, err)
}

func (h *Handlers) UpdateDelivery(w http.ResponseWriter, r *http.Request) {
	var in model.Delivery
	if !decode(w, r, &in) {
		return
	}
	o, err := h.S.UpdateDelivery(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusOK, o, err)
}

func (h *Handlers) ShippingQuotes(w http.ResponseWriter, r *http.Request) {
	o, err := h.S.ShippingQuotes(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, o, err)
}

func (h *Handlers) SelectShipping(w http.ResponseWriter, r *http.Request) {
	var in struct {
		RateID string `json:"rate_id"`
	}
	if !decode(w, r, &in) {
		return
	}
	o, err := h.S.SelectShipping(r.Context(), principal(r), r.PathValue("id"), in.RateID)
	h.respond(w, r, http.StatusOK, o, err)
}

func (h *Handlers) SetShippingParcel(w http.ResponseWriter, r *http.Request) {
	var in shipping.Parcel
	if !decode(w, r, &in) {
		return
	}
	o, err := h.S.SetShippingParcel(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusOK, o, err)
}

func (h *Handlers) SetShippingCustoms(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Items        []shipping.Item `json:"items"`
		ContentsType string          `json:"contents_type"`
		Incoterm     string          `json:"incoterm"`
	}
	if !decode(w, r, &in) {
		return
	}
	o, err := h.S.SetShippingDeclaration(r.Context(), principal(r), r.PathValue("id"), in.Items, in.ContentsType, in.Incoterm)
	h.respond(w, r, http.StatusOK, o, err)
}

// ShippingWebhook takes a carrier's tracking events; the carrier signs them in
// its own header. POST /webhooks/shipping/{carrier} names the adapter; the bare
// route reads the default adapter's header or X-Shipping-Signature.
func (h *Handlers) ShippingWebhook(w http.ResponseWriter, r *http.Request) {
	body, err := io.ReadAll(http.MaxBytesReader(w, r.Body, 1<<20))
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_body", "Body too large", nil)
		return
	}
	err = h.S.ReceiveShippingWebhookFor(r.Context(), r.PathValue("carrier"), body, r.Header)
	if errors.Is(err, service.ErrBadSignature) {
		slog.Warn("webhook rejected", "step", "webhook.shipping", "reason", "signature")
		writeError(w, http.StatusUnauthorized, "invalid_signature", "Signature mismatch", nil)
		return
	}
	if err != nil {
		fail(w, r, err)
		return
	}
	w.WriteHeader(http.StatusOK)
}

// ShippingVariance is staff reporting of label cost against shipping paid.
func (h *Handlers) ShippingVariance(w http.ResponseWriter, r *http.Request) {
	parse := func(name string) time.Time {
		t, _ := time.Parse("2006-01-02", r.URL.Query().Get(name))
		return t
	}
	rep, err := h.S.ShippingVariance(r.Context(), principal(r), parse("from"), parse("to"))
	h.respond(w, r, http.StatusOK, rep, err)
}

// ShippingGarments lists the garment types a parcel and a customs line can be
// made from, with the HS code of each by fibre: the picker's source.
func (h *Handlers) ShippingGarments(w http.ResponseWriter, r *http.Request) {
	h.respond(w, r, http.StatusOK, map[string]any{"items": shipping.Garments}, nil)
}
