package handler

import (
	"encoding/json"
	"net/http"
	"strconv"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// ── Roles ───────────────────────────────────────────────────────────────

func (h *Handlers) SetRole(on bool) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		out, err := h.S.SetRole(r.Context(), principal(r), r.PathValue("role"), on)
		h.respond(w, r, http.StatusOK, out, err)
	}
}

// ── Ticketing ───────────────────────────────────────────────────────────

func decodeTier(w http.ResponseWriter, r *http.Request) (service.TierInput, bool) {
	in := service.TierInput{Has: map[string]bool{}}
	ok := decodeKeys(w, r, func(k string, v json.RawMessage) error {
		var err error
		switch k {
		case "name":
			err = json.Unmarshal(v, &in.Name)
		case "price_minor":
			err = json.Unmarshal(v, &in.PriceMinor)
		case "currency":
			err = json.Unmarshal(v, &in.Currency)
		case "quantity":
			err = json.Unmarshal(v, &in.Quantity)
		default:
			return nil
		}
		in.Has[k] = err == nil
		return err
	})
	return in, ok
}

func (h *Handlers) TicketTiers(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.TicketTiers(r.Context(), principal(r), r.PathValue("id"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) CreateTicketTier(w http.ResponseWriter, r *http.Request) {
	in, ok := decodeTier(w, r)
	if !ok {
		return
	}
	out, err := h.S.CreateTicketTier(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusCreated, out, err)
}

func (h *Handlers) UpdateTicketTier(w http.ResponseWriter, r *http.Request) {
	in, ok := decodeTier(w, r)
	if !ok {
		return
	}
	out, err := h.S.UpdateTicketTier(r.Context(), principal(r), r.PathValue("tid"), in)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) DeleteTicketTier(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.DeleteTicketTier(r.Context(), principal(r), r.PathValue("tid")))
}

func (h *Handlers) CheckoutTickets(w http.ResponseWriter, r *http.Request) {
	var in service.CheckoutInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.CheckoutTickets(r.Context(), principal(r), r.PathValue("id"), r.Header.Get("Idempotency-Key"), in)
	h.respond(w, r, http.StatusCreated, out, err)
}

func (h *Handlers) VerifyTicketPayment(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Reference string `json:"reference"`
	}
	if r.ContentLength != 0 && !decode(w, r, &in) {
		return
	}
	out, err := h.S.VerifyTicketPayment(r.Context(), principal(r), r.PathValue("id"), in.Reference)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) MyTickets(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.MyTickets(r.Context(), principal(r), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) EventSales(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.EventSales(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

// ── Invites ─────────────────────────────────────────────────────────────

func (h *Handlers) InviteDesigner(w http.ResponseWriter, r *http.Request) {
	var in service.InviteInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.InviteDesigner(r.Context(), principal(r), r.PathValue("id"), r.Header.Get("Idempotency-Key"), in)
	h.respond(w, r, http.StatusCreated, out, err)
}

func (h *Handlers) EventInvites(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.EventInvites(r.Context(), principal(r), r.PathValue("id"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) WithdrawInvite(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.WithdrawInvite(r.Context(), principal(r), r.PathValue("id")))
}

func (h *Handlers) MyEventInvites(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.MyEventInvites(r.Context(), principal(r), r.URL.Query().Get("state"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) RespondInvite(accept bool) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		out, err := h.S.RespondInvite(r.Context(), principal(r), r.PathValue("id"), accept)
		h.respond(w, r, http.StatusOK, out, err)
	}
}

// ── Models ──────────────────────────────────────────────────────────────

func (h *Handlers) MyModelProfile(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.MyModelProfile(r.Context(), principal(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) SaveModelProfile(w http.ResponseWriter, r *http.Request) {
	var in service.ModelProfileInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.SaveModelProfile(r.Context(), principal(r), in)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) AddPortfolioItem(w http.ResponseWriter, r *http.Request) {
	var in service.PortfolioInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.AddPortfolioItem(r.Context(), principal(r), in)
	h.respond(w, r, http.StatusCreated, out, err)
}

func (h *Handlers) DeletePortfolioItem(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.DeletePortfolioItem(r.Context(), principal(r), r.PathValue("id")))
}

func (h *Handlers) Models(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	out, err := h.S.Models(r.Context(), principal(r), q.Get("city"), q.Get("q"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) ModelPage(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.ModelPage(r.Context(), principal(r), r.PathValue("username"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) ModelTaggedPosts(w http.ResponseWriter, r *http.Request) {
	limit, err := strconv.Atoi(r.URL.Query().Get("limit"))
	if err != nil || limit <= 0 {
		limit = 50
	}
	out, err := h.S.ModelTaggedPosts(r.Context(), principal(r), r.PathValue("username"), r.URL.Query().Get("cursor"), min(limit, 100))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) SetModelTags(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Usernames []string `json:"usernames"`
	}
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.SetModelTags(r.Context(), principal(r), r.PathValue("id"), in.Usernames)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) UntagModelSelf(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.UntagModelSelf(r.Context(), principal(r), r.PathValue("id")))
}

// ── Bookings ────────────────────────────────────────────────────────────

func (h *Handlers) BookModel(w http.ResponseWriter, r *http.Request) {
	var in service.BookingInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.BookModel(r.Context(), principal(r), r.PathValue("username"), r.Header.Get("Idempotency-Key"), in)
	h.respond(w, r, http.StatusCreated, out, err)
}

func (h *Handlers) MyBookings(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	out, err := h.S.MyBookings(r.Context(), principal(r), q.Get("as"), q.Get("state"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) RespondBooking(action string) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		out, err := h.S.RespondBooking(r.Context(), principal(r), r.PathValue("id"), action)
		h.respond(w, r, http.StatusOK, out, err)
	}
}
