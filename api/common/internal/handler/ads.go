package handler

import (
	"errors"
	"net/http"

	"github.com/cuesoftinc/apparule/api/common/internal/capability"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// The ads domain (docs/api.md §2.10): thin handlers, the rules are the service's.

func (h *Handlers) AdRateCard(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.RateCardFor(r.Context(), principal(r), r.URL.Query().Get("currency"), r.URL.Query().Get("region"), r.Header.Get(capability.StoreHeader))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) AdEstimate(w http.ResponseWriter, r *http.Request) {
	var in service.AdEstimateInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.EstimateAd(r.Context(), principal(r), in)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) AdAudienceSize(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Audience model.AdAudience `json:"audience"`
	}
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.AdAudienceSizeOf(r.Context(), principal(r), in.Audience)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) CreateAdCampaign(w http.ResponseWriter, r *http.Request) {
	var in service.AdCampaignInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.CreateAdCampaign(r.Context(), principal(r), in, r.Header.Get("Idempotency-Key"))
	h.respond(w, r, http.StatusCreated, out, err)
}

func (h *Handlers) AdCampaigns(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.AdCampaigns(r.Context(), principal(r), r.URL.Query().Get("status"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) AdCampaign(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.AdCampaign(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) PatchAdCampaign(w http.ResponseWriter, r *http.Request) {
	var in service.AdCampaignPatch
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.PatchAdCampaign(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) DeleteAdCampaign(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.DeleteAdCampaign(r.Context(), principal(r), r.PathValue("id")))
}

func (h *Handlers) SubmitAdCampaign(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.SubmitAdCampaign(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

// PayAdCampaign opens a campaign's checkout (its budget, or a top-up); a
// store build whose store may not sell promotion is refused before anything
// is charged or opened (503 capability_unavailable, buy_promotion).
func (h *Handlers) PayAdCampaign(w http.ResponseWriter, r *http.Request) {
	if err := h.S.RequireBuyingFor(r.Header.Get(capability.StoreHeader)); err != nil {
		fail(w, r, err)
		return
	}
	out, err := h.S.PayAdCampaignFor(r.Context(), principal(r), r.PathValue("id"), r.Header.Get("Idempotency-Key"), r.Header.Get(capability.StoreHeader))
	h.respond(w, r, http.StatusOK, out, err)
}

// AdIAPProducts lists the consumables an iOS build buys promotion with.
func (h *Handlers) AdIAPProducts(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.IAPProducts(r.Context(), principal(r))
	h.respond(w, r, http.StatusOK, out, err)
}

// AdCredit lists the promotion credit the account can spend.
func (h *Handlers) AdCredit(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.AdCredit(r.Context(), principal(r))
	h.respond(w, r, http.StatusOK, out, err)
}

// VerifyAppleTransaction takes the signed StoreKit 2 transaction of a purchase.
func (h *Handlers) VerifyAppleTransaction(w http.ResponseWriter, r *http.Request) {
	var in struct {
		SignedTransaction string `json:"signed_transaction"`
	}
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.VerifyAppleTransaction(r.Context(), principal(r), in.SignedTransaction)
	h.respond(w, r, http.StatusOK, out, err)
}

// AppleNotification is the App Store Server Notifications v2 endpoint: Apple
// POSTs {signedPayload}; no user token, the payload's own signature is checked.
func (h *Handlers) AppleNotification(w http.ResponseWriter, r *http.Request) {
	var in struct {
		SignedPayload string `json:"signedPayload"`
	}
	if !decode(w, r, &in) {
		return
	}
	err := h.S.ReceiveAppleNotification(r.Context(), in.SignedPayload)
	if errors.Is(err, service.ErrBadSignature) {
		writeError(w, http.StatusUnauthorized, "invalid_signature", "Signature mismatch", nil)
		return
	}
	if err != nil {
		fail(w, r, err)
		return
	}
	w.WriteHeader(http.StatusOK)
}

func (h *Handlers) VerifyAdPayment(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Reference string `json:"reference"`
	}
	if !decode(w, r, &in) {
		return
	}
	status, err := h.S.VerifyAdPayment(r.Context(), principal(r), r.PathValue("id"), in.Reference)
	h.respond(w, r, http.StatusOK, map[string]string{"status": status}, err)
}

func (h *Handlers) PauseAdCampaign(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.PauseAdCampaign(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) AppealAdCampaign(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.AppealAdCampaign(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) ResumeAdCampaign(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.ResumeAdCampaign(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) EndAdCampaign(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.EndAdCampaign(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) CancelAdCampaign(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.CancelAdCampaign(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) AdCampaignReport(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	out, err := h.S.AdCampaignReport(r.Context(), principal(r), r.PathValue("id"), q.Get("from"), q.Get("to"), q.Get("breakdown"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) AdReceipts(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.AdReceipts(r.Context(), principal(r), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) AdReceipt(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.AdReceipt(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

// AdEvents always answers 204: a forged, repeated or expired serve id counts nothing and is no error (D80).
func (h *Handlers) AdEvents(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Events []service.AdEvent `json:"events"`
	}
	if !decode(w, r, &in) {
		return
	}
	h.S.RecordAdEvents(r.Context(), principal(r), in.Events)
	w.WriteHeader(http.StatusNoContent)
}

func (h *Handlers) HideAd(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Reason *string `json:"reason"`
	}
	if r.ContentLength != 0 && !decode(w, r, &in) {
		return
	}
	noContent(w, r, h.S.HideAd(r.Context(), principal(r), r.PathValue("serve_id"), in.Reason))
}

func (h *Handlers) WhyAd(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.WhyAd(r.Context(), principal(r), r.PathValue("serve_id"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) DecideAd(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Outcome string `json:"outcome"`
		Reason  string `json:"reason"`
	}
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.DecideAd(r.Context(), principal(r), r.PathValue("creative_id"), in.Outcome, in.Reason)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) AdPreferences(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.AdPreferences(r.Context(), principal(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) SetAdPreferences(w http.ResponseWriter, r *http.Request) {
	var in struct {
		UseFollows  *bool `json:"use_follows"`
		UseLocation *bool `json:"use_location"`
	}
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.SetAdPreferences(r.Context(), principal(r), in.UseFollows, in.UseLocation)
	h.respond(w, r, http.StatusOK, out, err)
}
