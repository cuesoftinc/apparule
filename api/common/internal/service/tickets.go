package service

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/currency"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

const (
	maxTiersPerEvent   = 10
	maxTierQuantity    = 100000
	ticketHold         = 30 * time.Minute
	maxTicketsPerOrder = 6
)

// hostedEvent reads an event the caller may see and checks they host it (or are staff).
func (s *Services) hostedEvent(ctx context.Context, tx pgx.Tx, p *Principal, id string, lock bool) (*model.Event, error) {
	e, err := s.loadEvent(ctx, tx, p, id, lock)
	if err != nil {
		return nil, err
	}
	if !ownsEvent(e, p) && !p.IsStaff {
		return nil, repository.ErrNotFound
	}
	return e, nil
}

// ── Tiers ───────────────────────────────────────────────────────────────

// TierInput is the body of POST and PATCH tiers; Has lists the keys it carried.
type TierInput struct {
	Name       string `json:"name"`
	PriceMinor int64  `json:"price_minor"`
	Currency   string `json:"currency"`
	Quantity   int    `json:"quantity"`
	Has        map[string]bool
}

func (s *Services) TicketTiers(ctx context.Context, p *Principal, eventID string, pg Paging) (any, error) {
	var list []model.TicketTier
	err := s.readTx(ctx, p, func(tx pgx.Tx) error {
		e, err := s.loadEvent(ctx, tx, p, eventID, false)
		if err != nil {
			return err
		}
		list, err = repository.TiersOfEvent(ctx, tx, e.ID)
		return err
	})
	if err != nil {
		return nil, err
	}
	return page(list, pg), nil
}

func validTier(w *repository.TierWrite) error {
	w.Name = strings.TrimSpace(w.Name)
	w.Currency = strings.ToUpper(strings.TrimSpace(w.Currency))
	if n := utf8.RuneCountInString(w.Name); n < 1 || n > 60 {
		return invalid("Name must be 1-60 characters")
	}
	if hasControl(w.Name, false) {
		return invalid("Name can't hold control characters")
	}
	if w.PriceMinor < 0 {
		return invalid("price_minor can't be negative")
	}
	if !currency.Known(w.Currency) {
		return invalid("currency must be a supported currency")
	}
	if w.Quantity < 1 || w.Quantity > maxTierQuantity {
		return invalid("quantity must be 1-100000")
	}
	return nil
}

func (s *Services) CreateTicketTier(ctx context.Context, p *Principal, eventID string, in TierInput) (*model.TicketTier, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if in.PriceMinor > 0 { // selling tickets is selling
		if err := s.refuseReviewSignUp(p, reviewSignUpSell); err != nil {
			return nil, err
		}
	}
	for _, k := range []string{"name", "price_minor", "currency", "quantity"} {
		if !in.Has[k] {
			return nil, invalid(k + " is required")
		}
	}
	w := repository.TierWrite{Name: in.Name, PriceMinor: in.PriceMinor, Currency: in.Currency, Quantity: in.Quantity}
	if err := validTier(&w); err != nil {
		return nil, err
	}
	var out *model.TicketTier
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		e, err := s.hostedEvent(ctx, tx, p, eventID, true)
		if err != nil {
			return err
		}
		if e.Status == "cancelled" {
			return conflict("event_cancelled", "This event was cancelled")
		}
		tiers, err := repository.TiersOfEvent(ctx, tx, e.ID)
		if err != nil {
			return err
		}
		if len(tiers) >= maxTiersPerEvent {
			return conflict("too_many_tiers", "An event has at most 10 ticket tiers")
		}
		id, err := repository.InsertTier(ctx, tx, e.ID, w)
		if err != nil {
			return err
		}
		out, err = repository.TierByID(ctx, tx, id, false)
		return err
	})
	return out, err
}

// tierOfHost reads a tier and checks the caller hosts its event.
func (s *Services) tierOfHost(ctx context.Context, tx pgx.Tx, p *Principal, id string) (*model.TicketTier, *model.Event, error) {
	if !validUUID(id) {
		return nil, nil, repository.ErrNotFound
	}
	t, err := repository.TierByID(ctx, tx, id, true)
	if err != nil {
		return nil, nil, err
	}
	e, err := s.hostedEvent(ctx, tx, p, t.EventID, false)
	return t, e, err
}

func (s *Services) UpdateTicketTier(ctx context.Context, p *Principal, id string, in TierInput) (*model.TicketTier, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if in.Has["price_minor"] && in.PriceMinor > 0 {
		if err := s.refuseReviewSignUp(p, reviewSignUpSell); err != nil {
			return nil, err
		}
	}
	var out *model.TicketTier
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		t, _, err := s.tierOfHost(ctx, tx, p, id)
		if err != nil {
			return err
		}
		w := repository.TierWrite{Name: t.Name, PriceMinor: t.PriceMinor, Currency: t.Currency, Quantity: t.Quantity}
		if in.Has["name"] {
			w.Name = in.Name
		}
		if in.Has["price_minor"] {
			w.PriceMinor = in.PriceMinor
		}
		if in.Has["currency"] {
			w.Currency = in.Currency
		}
		if in.Has["quantity"] {
			w.Quantity = in.Quantity
		}
		if err := validTier(&w); err != nil {
			return err
		}
		if t.Sold > 0 && (w.PriceMinor != t.PriceMinor || w.Currency != t.Currency) {
			return conflict("tier_sold", "The price can't change once tickets sold")
		}
		if w.Quantity < t.Sold {
			return conflict("tier_sold", "The quantity can't go below the tickets sold")
		}
		if err := repository.UpdateTier(ctx, tx, t.ID, w); err != nil {
			return err
		}
		out, err = repository.TierByID(ctx, tx, t.ID, false)
		return err
	})
	return out, err
}

func (s *Services) DeleteTicketTier(ctx context.Context, p *Principal, id string) error {
	return s.as(ctx, p, func(tx pgx.Tx) error {
		t, _, err := s.tierOfHost(ctx, tx, p, id)
		if err != nil {
			return err
		}
		if t.Sold > 0 {
			return conflict("tier_sold", "A tier with tickets sold can't be deleted")
		}
		return repository.DeleteTier(ctx, tx, t.ID)
	})
}

// ── Checkout ────────────────────────────────────────────────────────────

// CheckoutInput is the body of POST /events/{id}/tickets/checkout.
type CheckoutInput struct {
	TierID   string `json:"tier_id"`
	Quantity int    `json:"quantity"`
}

func ticketReference() string {
	b := make([]byte, 12)
	_, _ = rand.Read(b)
	return "tkt_" + hex.EncodeToString(b)
}

func (s *Services) CheckoutTickets(ctx context.Context, p *Principal, eventID, key string, in CheckoutInput) (*model.TicketCheckoutResult, error) {
	return Idempotent(ctx, s, p, "tickets.checkout:"+eventID, key, in, func() (*model.TicketCheckoutResult, error) {
		return s.checkoutTickets(ctx, p, eventID, in)
	})
}

func (s *Services) checkoutTickets(ctx context.Context, p *Principal, eventID string, in CheckoutInput) (*model.TicketCheckoutResult, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if !validUUID(in.TierID) {
		return nil, invalid("tier_id must be a ticket tier of this event")
	}
	if in.Quantity < 1 || in.Quantity > maxTicketsPerOrder {
		return nil, invalid("quantity must be 1-6")
	}
	var order *repository.TicketOrderRow
	var tier *model.TicketTier
	var event *model.Event
	var tickets []model.TicketCode
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		e, err := s.loadEvent(ctx, tx, p, eventID, false)
		if err != nil {
			return err
		}
		switch {
		case e.Status == "cancelled":
			return conflict("event_cancelled", "This event was cancelled")
		case e.Status != "published":
			return repository.ErrNotFound
		case !e.EndsAt.After(s.Now()):
			return conflict("event_ended", "This event has ended")
		}
		event = e
		t, err := repository.TierByID(ctx, tx, in.TierID, true)
		if err != nil {
			return err
		}
		if t.EventID != e.ID {
			return invalid("tier_id must be a ticket tier of this event")
		}
		if t.PriceMinor > 0 { // a free ticket is no money; a paid one is
			if err := s.refuseReviewSignUp(p, reviewSignUpBuy); err != nil {
				return err
			}
		}
		if err := repository.ReleaseStaleTicketOrders(ctx, tx, t.ID, s.Now().Add(-ticketHold)); err != nil {
			return err
		}
		ok, err := repository.ReserveTier(ctx, tx, t.ID, in.Quantity)
		if err != nil {
			return err
		}
		if !ok {
			return conflict("sold_out", "Not enough tickets are left")
		}
		if tier, err = repository.TierByID(ctx, tx, t.ID, false); err != nil {
			return err
		}
		provider := s.orderProvider(t.Currency)
		if t.PriceMinor > 0 && provider == "" {
			return newErr(http.StatusServiceUnavailable, "provider_unavailable", "Payments are not configured")
		}
		row := repository.TicketOrderRow{TierID: t.ID, BuyerID: p.AccountID, Provider: provider}
		row.Reference, row.Quantity, row.AmountMinor, row.Currency, row.EventID = ticketReference(), in.Quantity, t.PriceMinor*int64(in.Quantity), t.Currency, e.ID
		if t.PriceMinor == 0 {
			row.Provider = "free"
		}
		if order, err = repository.InsertTicketOrder(ctx, tx, row); err != nil {
			return err
		}
		if t.PriceMinor == 0 {
			if tickets, err = repository.SettleTicketOrder(ctx, tx, order.ID); err != nil {
				return err
			}
			if order, err = repository.TicketOrderByID(ctx, tx, order.ID, false); err != nil {
				return err
			}
			return s.notifyTicketsReady(ctx, tx, order.BuyerID, event)
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	out := &model.TicketCheckoutResult{Order: order.TicketOrder, Checkout: model.TicketCheckout{Provider: order.Provider}, Tickets: []model.TicketCode{}}
	out.Order.Tier = tier
	if order.Provider == "free" {
		out.Tickets = tickets
		return out, nil
	}
	if p.Email == "" {
		s.failTicketOrder(ctx, p, order.ID)
		return nil, invalid("An email address is needed to pay")
	}
	page, session, err := s.startTicketCheckout(ctx, p, order, tier.Name)
	if err != nil {
		slog.WarnContext(ctx, "ticket checkout could not start", "step", "tickets.checkout", "provider", order.Provider, "error", err)
		s.failTicketOrder(ctx, p, order.ID)
		return nil, newErr(http.StatusBadGateway, "provider_unavailable", "Payment is not available right now. Try again.")
	}
	if err := s.as(ctx, p, func(tx pgx.Tx) error { return repository.SetTicketCheckout(ctx, tx, order.ID, page, session) }); err != nil {
		return nil, err
	}
	out.Checkout.URL = &page
	out.Checkout.Provider = order.Provider // Stripe, when Paystack turned the currency down
	return out, nil
}

// startTicketCheckout opens the hosted page of a paid order at its provider and answers its address and session.
func (s *Services) startTicketCheckout(ctx context.Context, p *Principal, o *repository.TicketOrderRow, tier string) (page, session string, err error) {
	back := s.Config.Ads.PublicWebURL + "/dashboard/tickets"
	if o.Provider == "stripe" {
		se, err := s.createStripeCheckoutTo(ctx, o.Reference, p.Email, "Apparule tickets: "+tier, o.Currency, o.AmountMinor, back+"?order="+o.ID, back)
		if err != nil {
			return "", "", err
		}
		return se.URL, se.ID, nil
	}
	page, err = s.paystackInitialize(ctx, p.Email, o.AmountMinor, o.Currency, o.Reference, back)
	if refusedCurrency(err) && s.Config.Ads.Stripe.Enabled() {
		// Paystack's account does not take this currency and created nothing: the order
		// moves to Stripe, which takes it, under the same reference.
		slog.WarnContext(ctx, "Paystack refused the currency; ticket order moves to Stripe", "step", "tickets.checkout", "reference", o.Reference, "currency", o.Currency)
		if err := s.as(ctx, p, func(tx pgx.Tx) error { return repository.SetTicketOrderProvider(ctx, tx, o.ID, "stripe") }); err != nil {
			return "", "", err
		}
		o.Provider = "stripe"
		se, err := s.createStripeCheckoutTo(ctx, o.Reference, p.Email, "Apparule tickets: "+tier, o.Currency, o.AmountMinor, back+"?order="+o.ID, back)
		if err != nil {
			return "", "", err
		}
		return se.URL, se.ID, nil
	}
	return page, o.Reference, err
}

// failTicketOrder gives a checkout that could not start its seats back.
func (s *Services) failTicketOrder(ctx context.Context, p *Principal, id string) {
	_ = s.as(ctx, p, func(tx pgx.Tx) error {
		_, err := repository.FailTicketOrder(ctx, tx, id)
		return err
	})
}

func (s *Services) notifyTicketsReady(ctx context.Context, tx pgx.Tx, buyerID string, e *model.Event) error {
	return notify(ctx, tx, note{To: buyerID, Kind: "ticket_paid", PayloadRef: e.ID, RefKind: "event", Msg: say("n.ticket_ready", "event", e.Title)})
}

// orderOut reads an order's tier into the response.
func orderWithTier(ctx context.Context, tx pgx.Tx, o *repository.TicketOrderRow) (model.TicketOrder, error) {
	t, err := repository.TierByID(ctx, tx, o.TierID, false)
	if err != nil && !errors.Is(err, repository.ErrNotFound) {
		return o.TicketOrder, err
	}
	out := o.TicketOrder
	out.Tier = t
	return out, nil
}

// settleTicketPayment marks a verified charge's order paid and issues its tickets, once. The amount and
// currency must be the order's.
func (s *Services) settleTicketPayment(ctx context.Context, tx pgx.Tx, reference string, amount int64, cur string) ([]model.TicketCode, *repository.TicketOrderRow, error) {
	o, err := repository.TicketOrderByReference(ctx, tx, reference, true)
	if err != nil {
		return nil, nil, err
	}
	if o.Status == "paid" {
		t, err := repository.TicketsOfOrder(ctx, tx, o.ID)
		return t, o, err
	}
	if o.Status != "pending" {
		return nil, nil, conflict("payment_not_pending", "This payment is not pending")
	}
	if amount != o.AmountMinor || !strings.EqualFold(cur, o.Currency) {
		return nil, nil, conflict("payment_amount_mismatch", "Payment amount did not match")
	}
	tickets, err := repository.SettleTicketOrder(ctx, tx, o.ID)
	if err != nil {
		return nil, nil, err
	}
	if o, err = repository.TicketOrderByID(ctx, tx, o.ID, false); err != nil {
		return nil, nil, err
	}
	e, err := repository.EventByID(ctx, tx, "", o.EventID, false)
	if err != nil {
		return nil, nil, err
	}
	return tickets, o, s.notifyTicketsReady(ctx, tx, o.BuyerID, e)
}

// ticketChargeOf asks the order's provider whether its charge was paid, and for how much.
func (s *Services) ticketChargeOf(ctx context.Context, p *Principal, o *repository.TicketOrderRow) (amount int64, cur string, paid bool, err error) {
	failed := newErr(http.StatusBadGateway, "provider_unavailable", "Payment status could not be confirmed")
	switch o.Provider {
	case "stripe":
		var session string
		if err := s.as(ctx, p, func(tx pgx.Tx) (err error) { session, err = repository.TicketOrderSession(ctx, tx, o.ID); return err }); err != nil {
			return 0, "", false, err
		}
		if session == "" {
			return 0, "", false, conflict("payment_not_pending", "This payment is not pending")
		}
		se, err := s.stripeSessionByID(ctx, session)
		if err != nil {
			slog.WarnContext(ctx, "ticket payment verification failed", "reference", o.Reference, "error", err)
			return 0, "", false, failed
		}
		if se.ClientReference != o.Reference {
			return 0, "", false, conflict("payment_reference_mismatch", "Payment reference did not match")
		}
		return se.AmountTotal, se.Currency, se.PaymentStatus == "paid", nil
	case "paystack":
		data, err := s.verifyReference(ctx, o.Reference)
		if err != nil {
			slog.WarnContext(ctx, "ticket payment verification failed", "reference", o.Reference, "error", err)
			return 0, "", false, failed
		}
		if data.Reference != o.Reference {
			return 0, "", false, conflict("payment_reference_mismatch", "Payment reference did not match")
		}
		return paystackSettledAmount(data.Amount, data.RequestedAmount, data.Fees), data.Currency, data.Status == "success", nil
	}
	return 0, "", false, nil
}

// VerifyTicketPayment is POST /ticket-orders/{id}/verify-payment: the buyer's return is checked with the
// order's provider from here, and a paid charge issues the tickets.
func (s *Services) VerifyTicketPayment(ctx context.Context, p *Principal, id, reference string) (*model.TicketVerified, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if !validUUID(id) {
		return nil, repository.ErrNotFound
	}
	var o *repository.TicketOrderRow
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		o, err = repository.TicketOrderByID(ctx, tx, id, false)
		return err
	})
	if err != nil {
		return nil, err
	}
	if o.BuyerID != p.AccountID {
		return nil, repository.ErrNotFound
	}
	if reference != "" && reference != o.Reference {
		return nil, conflict("payment_reference_mismatch", "Payment reference did not match")
	}
	out := &model.TicketVerified{Tickets: []model.TicketCode{}}
	finish := func(o *repository.TicketOrderRow, t []model.TicketCode) (*model.TicketVerified, error) {
		if t != nil {
			out.Tickets = t
		}
		err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
			out.Order, err = orderWithTier(ctx, tx, o)
			return err
		})
		return out, err
	}
	switch o.Status {
	case "paid":
		var t []model.TicketCode
		if err := s.as(ctx, p, func(tx pgx.Tx) (err error) { t, err = repository.TicketsOfOrder(ctx, tx, o.ID); return err }); err != nil {
			return nil, err
		}
		return finish(o, t)
	case "pending":
	default:
		return nil, conflict("payment_not_pending", "This payment is not pending")
	}
	amount, cur, paid, err := s.ticketChargeOf(ctx, p, o)
	if err != nil {
		return nil, err
	}
	if !paid {
		return finish(o, nil)
	}
	var tickets []model.TicketCode
	var settled *repository.TicketOrderRow
	err = s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		tickets, settled, err = s.settleTicketPayment(ctx, tx, o.Reference, amount, cur)
		return err
	})
	if err != nil {
		return nil, err
	}
	return finish(settled, tickets)
}

// ── Reading ─────────────────────────────────────────────────────────────

func (s *Services) MyTickets(ctx context.Context, p *Principal, pg Paging) (any, error) {
	var list []model.MyTicket
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		list, err = repository.MyTickets(ctx, tx, p.AccountID, pg.Offset, pg.Limit+1)
		return err
	})
	for i := range list {
		list[i].Event.CoverURL = s.thumb(ctx, list[i].Event.CoverKey)
	}
	return page(list, pg), err
}

// EventSales is GET /events/{id}/sales: the host's totals, read as the system once the host is known.
func (s *Services) EventSales(ctx context.Context, p *Principal, id string) (*model.EventSales, error) {
	var e *model.Event
	if err := s.as(ctx, p, func(tx pgx.Tx) (err error) { e, err = s.hostedEvent(ctx, tx, p, id, false); return err }); err != nil {
		return nil, err
	}
	var out *model.EventSales
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		out, err = repository.EventSalesOf(ctx, tx, e.ID)
		return err
	})
	return out, err
}

// settleTicketWebhook settles the ticket order a signed Paystack charge.success names.
func (s *Services) settleTicketWebhook(ctx context.Context, tx pgx.Tx, raw json.RawMessage) error {
	var d struct {
		Reference string      `json:"reference"`
		Amount    json.Number `json:"amount"`
		Requested json.Number `json:"requested_amount"`
		Fees      json.Number `json:"fees"`
		Currency  string      `json:"currency"`
	}
	if err := json.Unmarshal(raw, &d); err != nil {
		return nil
	}
	if _, err := d.Amount.Int64(); err != nil {
		return nil
	}
	return s.settleTicketCharge(ctx, tx, d.Reference, paystackSettledAmount(d.Amount, d.Requested, d.Fees), d.Currency)
}

// settleTicketCharge settles a signed provider charge; one that does not fit its order is logged, never retried.
func (s *Services) settleTicketCharge(ctx context.Context, tx pgx.Tx, reference string, amount int64, cur string) error {
	if _, _, err := s.settleTicketPayment(ctx, tx, reference, amount, cur); err != nil {
		var refused *Error
		if errors.Is(err, repository.ErrNotFound) || errors.As(err, &refused) {
			slog.WarnContext(ctx, "ticket charge not settled", "reference", reference, "error", err)
			return nil
		}
		return err
	}
	return nil
}
