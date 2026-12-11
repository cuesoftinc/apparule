package handler

import (
	"net/http"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// ── Press ───────────────────────────────────────────────────────────────

func (h *Handlers) MyPress(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.MyPress(r.Context(), principal(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) SavePress(w http.ResponseWriter, r *http.Request) {
	var in service.PressInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.SavePress(r.Context(), principal(r), in)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) LeavePress(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.LeavePress(r.Context(), principal(r)))
}

func (h *Handlers) RequestPressVerification(w http.ResponseWriter, r *http.Request) {
	var in service.VerificationInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.RequestPressVerification(r.Context(), principal(r), in)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) PublicPress(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.PublicPress(r.Context(), principal(r), r.PathValue("username"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) VerificationQueue(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	out, err := h.S.VerificationQueue(r.Context(), principal(r), q.Get("kind"), q.Get("state"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) DecideVerification(w http.ResponseWriter, r *http.Request) {
	var in service.DecisionInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.DecideVerification(r.Context(), principal(r), r.PathValue("kind"), r.PathValue("username"), in)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) RequestAccreditation(w http.ResponseWriter, r *http.Request) {
	var in service.AccreditationInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.RequestAccreditation(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusCreated, out, err)
}

func (h *Handlers) EventAccreditations(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.EventAccreditations(r.Context(), principal(r), r.PathValue("id"), r.URL.Query().Get("state"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) DecideAccreditation(approve bool) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		var in service.DecisionInput
		if r.ContentLength != 0 && !decode(w, r, &in) {
			return
		}
		out, err := h.S.DecideAccreditation(r.Context(), principal(r), r.PathValue("id"), approve, in)
		h.respond(w, r, http.StatusOK, out, err)
	}
}

func (h *Handlers) WithdrawAccreditation(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.WithdrawAccreditation(r.Context(), principal(r), r.PathValue("id")))
}

func (h *Handlers) MyAccreditations(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.MyAccreditations(r.Context(), principal(r), r.URL.Query().Get("state"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) SetPressEarlyAccess(w http.ResponseWriter, r *http.Request) {
	var in service.EarlyAccessInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.SetPressEarlyAccess(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) PressReplays(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.PressReplays(r.Context(), principal(r), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

// ── Press kits ──────────────────────────────────────────────────────────

func (h *Handlers) DesignerPressKit(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.DesignerPressKit(r.Context(), principal(r), r.PathValue("username"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) SaveDesignerPressKit(w http.ResponseWriter, r *http.Request) {
	var in service.KitInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.SaveDesignerPressKit(r.Context(), principal(r), in)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) EventPressKit(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.EventPressKit(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) SaveEventPressKit(w http.ResponseWriter, r *http.Request) {
	var in service.KitInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.SaveEventPressKit(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) AddKitImage(w http.ResponseWriter, r *http.Request) {
	var in service.KitImageInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.AddKitImage(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusCreated, out, err)
}

func (h *Handlers) DeleteKitImage(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.DeleteKitImage(r.Context(), principal(r), r.PathValue("id"), r.PathValue("image")))
}

// ── Buyers and wholesale ────────────────────────────────────────────────

func (h *Handlers) MyBuyer(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.MyBuyer(r.Context(), principal(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) SaveBuyer(w http.ResponseWriter, r *http.Request) {
	var in service.BuyerInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.SaveBuyer(r.Context(), principal(r), in)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) LeaveBuyer(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.LeaveBuyer(r.Context(), principal(r)))
}

func (h *Handlers) RequestBuyerVerification(w http.ResponseWriter, r *http.Request) {
	var in service.VerificationInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.RequestBuyerVerification(r.Context(), principal(r), in)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) MyWholesale(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.MyWholesale(r.Context(), principal(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) SaveWholesale(w http.ResponseWriter, r *http.Request) {
	var in service.WholesaleInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.SaveWholesale(r.Context(), principal(r), in)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) SaveLookWholesale(w http.ResponseWriter, r *http.Request) {
	var in service.LookWholesaleInput
	if !decode(w, r, &in) {
		return
	}
	noContent(w, r, h.S.SaveLookWholesale(r.Context(), principal(r), r.PathValue("post_id"), in))
}

func (h *Handlers) DeleteLookWholesale(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.DeleteLookWholesale(r.Context(), principal(r), r.PathValue("post_id")))
}

func (h *Handlers) DesignerWholesale(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.DesignerWholesale(r.Context(), principal(r), r.PathValue("username"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) StartInquiry(w http.ResponseWriter, r *http.Request) {
	var in service.InquiryInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.StartInquiry(r.Context(), principal(r), r.PathValue("username"), in)
	h.respond(w, r, http.StatusCreated, out, err)
}

func (h *Handlers) MyInquiries(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.MyInquiries(r.Context(), principal(r), r.URL.Query().Get("state"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) Inquiry(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.Inquiry(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) ReplyInquiry(w http.ResponseWriter, r *http.Request) {
	var in service.ReplyInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.ReplyInquiry(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusCreated, out, err)
}

func (h *Handlers) CloseInquiry(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.CloseInquiry(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) PressLiveAccess(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.PressLiveAccess(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) KitDownloads(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.KitDownloads(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) KitDownload(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.KitDownload(r.Context(), principal(r), r.PathValue("id"), r.PathValue("file"))
	h.respond(w, r, http.StatusOK, out, err)
}
