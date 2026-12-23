package service

import (
	"context"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"strings"
	"sync"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/i18n"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/shipping"
)

// Cross-border shipping (R48): the shopper chooses a carrier rate before
// paying, the designer's label is bought when the order ships, and tracking
// that reaches delivered starts the 14-day clock after which the payout is
// released, unless the shopper confirms the parcel sooner.

func fieldsInvalid(code, message string, errs []shipping.FieldError) *Error {
	return &Error{Status: http.StatusUnprocessableEntity, Code: code, Message: message, Details: map[string]any{"fields": errs}}
}

var errShippingOff = newErr(http.StatusNotFound, "shipping_unavailable", "Shipping quotes are not available yet")

func addressOf(d model.Delivery) shipping.Address {
	return shipping.Address{Name: d.RecipientName, Phone: d.Phone, Line1: d.Line1, Line2: d.Line2, City: d.City, State: d.State, PostalCode: d.PostalCode, Country: d.Country}
}

// checkoutHold is how long a started checkout holds the rate, the address and
// the quote before the shopper may change them again.
const checkoutHold = 30 * time.Minute

// checkoutLocked says a checkout is in flight: started within the hold and not
// reported failed or expired by the provider. An abandoned one releases its
// hold, and paying again takes it back.
func (s *Services) checkoutLocked(o *repository.OrderRow) bool {
	return o.Payment != nil && o.Payment.State == "pending" && !o.PaymentAbandoned &&
		o.PaymentUpdatedAt != nil && s.Now().Sub(*o.PaymentUpdatedAt) < checkoutHold
}

// releaseHold lets a change to the quote, the rate or the address go ahead
// while a checkout is pending. A checkout started within the hold blocks it.
// One the provider reported final (an expired session, a failed or reversed
// charge) cannot be paid and changes nothing. Any other older one could still
// be paid at the old amount, so its reference is rotated: a late charge on it
// reads as a stale checkout and goes to a human to refund.
func (s *Services) releaseHold(ctx context.Context, tx pgx.Tx, o *repository.OrderRow) error {
	if o.Payment == nil || o.Payment.State != "pending" {
		return nil
	}
	if s.checkoutLocked(o) {
		return conflict("payment_in_progress", "You have started paying this order, so it can't change now")
	}
	if o.PaymentAbandoned {
		return nil
	}
	return repository.RotatePaymentReference(ctx, tx, o.ID)
}

// checkoutFingerprint is what a checkout is started for: the price, where it
// goes and the rate chosen. A charge settles only while the order still reads
// the same.
func checkoutFingerprint(o *repository.OrderRow, rate *shipping.Rate) string {
	raw, _ := json.Marshal(struct {
		Quote    *int64
		Currency string
		Delivery model.Delivery
		Rate     *shipping.Rate
	}{o.QuoteCents, o.Currency, o.Delivery, rate})
	sum := sha256.Sum256(raw)
	return hex.EncodeToString(sum[:])
}

// checkoutDrift says why a charge no longer fits its order, or "" when it does:
// the amount must be the current quote plus the shipping the checkout carried,
// and the rate, the address and the price must be what the checkout started with.
func (s *Services) checkoutDrift(ctx context.Context, tx pgx.Tx, o *repository.OrderRow, m outcomeMsg) (string, error) {
	if o.QuoteCents == nil || m.Amount == nil || m.Reference == nil {
		return "amount_changed", nil
	}
	var shippingPaid int64
	if o.Payment != nil {
		shippingPaid = o.Payment.ShippingCents
	}
	if m.Amount.Amount != *o.QuoteCents+shippingPaid || m.Amount.Currency != o.Currency {
		return "amount_changed", nil
	}
	sh, err := repository.GetShipment(ctx, tx, o.ID)
	if err != nil {
		return "", err
	}
	var rate *shipping.Rate
	if sh != nil {
		rate = sh.Selected
	}
	if rate != nil && rate.Total() != shippingPaid {
		return "shipping_changed", nil
	}
	fp, err := repository.AttemptFingerprint(ctx, tx, *m.Reference)
	if err != nil {
		return "", err
	}
	if fp != "" && fp != checkoutFingerprint(o, rate) {
		return "checkout_changed", nil
	}
	return "", nil
}

// ShipFrom is the designer's pickup address.
func (s *Services) ShipFrom(ctx context.Context, p *Principal) (*shipping.Address, error) {
	if p.DesignerID == nil {
		return nil, ErrForbidden
	}
	var a *shipping.Address
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		a, err = repository.ShipFrom(ctx, tx, *p.DesignerID)
		return err
	})
	return a, err
}

func (s *Services) SetShipFrom(ctx context.Context, p *Principal, a shipping.Address) (*shipping.Address, error) {
	if p.DesignerID == nil {
		return nil, ErrForbidden
	}
	a.Name, a.City, a.State, a.Line1, a.Country = strings.TrimSpace(a.Name), strings.TrimSpace(a.City), strings.TrimSpace(a.State), strings.TrimSpace(a.Line1), strings.ToUpper(strings.TrimSpace(a.Country))
	a.Email, a.Company, a.TaxID = strings.TrimSpace(a.Email), strings.TrimSpace(a.Company), strings.TrimSpace(a.TaxID)
	if errs := shipping.Validate(a); len(errs) > 0 {
		return nil, fieldsInvalid("address_invalid", "The ship-from address needs fixing", errs)
	}
	return &a, s.as(ctx, p, func(tx pgx.Tx) error { return repository.SetShipFrom(ctx, tx, p.AccountID, a) })
}

// UpdateDelivery changes where an order ships until it is paid; a quote made
// for the old address is dropped.
func (s *Services) UpdateDelivery(ctx context.Context, p *Principal, id string, d model.Delivery) (*model.Order, error) {
	d.Country = strings.ToUpper(strings.TrimSpace(d.Country))
	if errs := shipping.Validate(addressOf(d)); len(errs) > 0 {
		return nil, fieldsInvalid("address_invalid", "The delivery address needs fixing", errs)
	}
	return s.orderAction(ctx, p, id, "customer", func(tx pgx.Tx, o *repository.OrderRow) error {
		if o.Status != "requested" && o.Status != "quoted" {
			return conflict("invalid_transition", "The delivery address can't change after payment")
		}
		if err := s.releaseHold(ctx, tx, o); err != nil {
			return err
		}
		if err := repository.UpdateDelivery(ctx, tx, o.ID, d); err != nil {
			return err
		}
		return repository.ResetShipment(ctx, tx, o.ID)
	})
}

// customerOrder reads an order the caller placed.
func (s *Services) customerOrder(ctx context.Context, p *Principal, id string) (*repository.OrderRow, *model.Shipment, *shipping.Address, error) {
	var row *repository.OrderRow
	var sh *model.Shipment
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		if row, err = repository.GetOrder(ctx, tx, id); err != nil {
			return err
		}
		if row.CustomerAccountID != p.AccountID {
			return repository.ErrNotFound
		}
		sh, err = repository.GetShipment(ctx, tx, id)
		return err
	})
	if err != nil {
		return nil, nil, nil, err
	}
	var from *shipping.Address
	err = s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		from, err = repository.ShipFromOfOrder(ctx, tx, id)
		return err
	})
	return row, sh, from, err
}

// defaultCustoms is the declaration made from the order: one line, the look,
// at the price the shopper pays the designer.
func defaultCustoms(o *repository.OrderRow, garment, originCountry string) []shipping.Item {
	title, _, _ := strings.Cut(o.Post.Caption, " — ")
	if t := strings.TrimSpace(title); t != "" {
		title = t
	} else {
		title = "Made to measure garment"
	}
	declared := int64(0)
	if o.QuoteCents != nil {
		declared = *o.QuoteCents
	}
	return []shipping.Item{{Description: title, HSCode: shipping.HSCode(garment, o.Fabric), OriginCountry: originCountry, Quantity: 1, DeclaredCents: declared}}
}

// ShippingQuotes asks the carrier for rates for a quoted order, in the
// order's currency, and keeps them for the shopper to choose from.
func (s *Services) ShippingQuotes(ctx context.Context, p *Principal, id string) (*model.Order, error) {
	if s.Shipping == nil {
		return nil, errShippingOff
	}
	o, existing, from, err := s.customerOrder(ctx, p, id)
	if err != nil {
		return nil, err
	}
	if o.Status != "quoted" || o.QuoteCents == nil {
		return nil, conflict("invalid_transition", "Shipping is quoted once the designer has priced the order")
	}
	if s.checkoutLocked(o) {
		return nil, conflict("payment_in_progress", "You have started paying this order, so shipping can't change now")
	}
	if from == nil {
		return nil, conflict("ship_from_missing", "The designer hasn't added a ship-from address yet")
	}
	if errs := shipping.Validate(*from); len(errs) > 0 {
		return nil, fieldsInvalid("ship_from_invalid", "The designer's ship-from address needs fixing", errs)
	}
	to := addressOf(o.Delivery)
	if errs := shipping.Validate(to); len(errs) > 0 {
		return nil, fieldsInvalid("address_invalid", "Your delivery address needs fixing before shipping can be quoted", errs)
	}
	// The carrier is given the shopper's account email as the receiver's; the shipment keeps the address without it.
	quoteTo := to
	quoteTo.Email = s.receiverEmail(ctx, o.CustomerAccountID)
	international := from.Country != to.Country
	parcel := shipping.DefaultParcel(shipping.GuessGarment(o.Post.Caption))
	var customs []shipping.Item
	if existing != nil {
		parcel = existing.Parcel
		customs = existing.Customs
	}
	if international && len(customs) == 0 {
		customs = defaultCustoms(o, parcel.GarmentType, from.Country)
	}
	if !international {
		customs = []shipping.Item{}
	}
	// Every parcel is insured at its declared value (R58): the customs total, or the price of the garment at home.
	// It is never more than the price of the order, however much was declared.
	insured := *o.QuoteCents
	if international {
		if total, ok := shipping.CustomsTotal(customs); ok && total < insured {
			insured = total
		}
	}
	contentsType, incoterm := "merchandise", "DAP"
	if existing != nil {
		contentsType, incoterm = existing.ContentsType, existing.Incoterm
	}
	rates, err := s.Shipping.Quote(ctx, shipping.QuoteRequest{From: *from, To: quoteTo, Parcel: parcel, Customs: customs, Currency: o.Currency, International: international, InsuredCents: insured,
		ContentsType: contentsType, Incoterm: incoterm})
	if err != nil {
		return nil, shippingFailure(ctx, "quote", err)
	}
	usable := rates[:0]
	for _, r := range rates {
		// A rate that cannot insure the parcel at its declared value is no rate (R58).
		if r.Currency == o.Currency && r.AmountCents > 0 && r.InsuredCents == insured && r.InsuranceCents >= 0 {
			usable = append(usable, r)
		}
	}
	if len(usable) == 0 {
		return nil, shippingFailure(ctx, "quote", shipping.ErrNoRates)
	}
	sh := &model.Shipment{ShipFrom: *from, ShipTo: to, Parcel: parcel, Customs: customs, International: international, Currency: o.Currency, Rates: usable, ContentsType: contentsType, Incoterm: incoterm}
	return s.orderAction(ctx, p, id, "customer", func(tx pgx.Tx, o *repository.OrderRow) error {
		if o.Status != "quoted" {
			return conflict("invalid_transition", "Shipping is quoted once the designer has priced the order")
		}
		if err := s.releaseHold(ctx, tx, o); err != nil {
			return err
		}
		if err := repository.QuoteShipment(ctx, tx, o.ID, sh); err != nil {
			if errors.Is(err, repository.ErrConflict) {
				return conflict("shipping_locked", "This order's label is already bought")
			}
			return err
		}
		return nil
	})
}

func shippingFailure(ctx context.Context, step string, err error) *Error {
	var already *Error // an answer the service chose itself, such as label_in_progress, goes out as it is
	if errors.As(err, &already) {
		return already
	}
	if errors.Is(err, shipping.ErrNoRates) {
		return &Error{Status: http.StatusUnprocessableEntity, Code: "no_rates", Message: "No carrier ships this parcel on this route"}
	}
	if errors.Is(err, shipping.ErrRateGone) {
		slog.WarnContext(ctx, "quoted rate gone", "step", "shipping."+step, "error", err)
		return conflict("shipping_rate_gone", "The carrier's price for this parcel has changed, so the label could not be bought. Check the parcel and try again")
	}
	slog.WarnContext(ctx, "carrier call failed", "step", "shipping."+step, "error", err)
	return newErr(http.StatusBadGateway, "shipping_unavailable", "The carrier could not be reached; try again shortly")
}

// labelFailure answers a label the carrier did not sell. A rate it no longer holds still asks the
// designer to check the parcel. Anything else (a refusal, such as an empty carrier wallet, or no
// answer) is ours to sort out: the designer is told so in plain words, and the "label not bought"
// error line alerts the team. The order stays where it was, so a later try may buy.
func labelFailure(ctx context.Context, orderID, carrier string, err error) *Error {
	var already *Error
	// Only the carrier's answer (or its silence) is a label it did not sell; our own failures, such as
	// the database, keep the logged cause and the generic answer.
	if errors.As(err, &already) || errors.Is(err, shipping.ErrRateGone) || errors.Is(err, shipping.ErrNoRates) ||
		!errors.Is(err, shipping.ErrUnavailable) {
		return shippingFailure(ctx, "label", err)
	}
	slog.ErrorContext(ctx, "label not bought", "step", "shipping.label", "order_id", orderID, "carrier", carrier,
		"refused", shipping.Definite(err), "reason", shipping.Reason(err))
	return errLabelUnavailable
}

var errLabelUnavailable = newErr(http.StatusServiceUnavailable, "label_unavailable",
	"We can't book delivery right now. We've been told and will sort it out; please try again later.")

// SelectShipping fixes the rate the shopper pays with their order.
func (s *Services) SelectShipping(ctx context.Context, p *Principal, id, rateID string) (*model.Order, error) {
	if s.Shipping == nil {
		return nil, errShippingOff
	}
	return s.orderAction(ctx, p, id, "customer", func(tx pgx.Tx, o *repository.OrderRow) error {
		if o.Status != "quoted" {
			return conflict("invalid_transition", "Shipping can be chosen while the order is quoted")
		}
		if err := s.releaseHold(ctx, tx, o); err != nil {
			return err
		}
		sh, err := repository.GetShipment(ctx, tx, o.ID)
		if err != nil {
			return err
		}
		if sh == nil {
			return conflict("shipping_not_quoted", "Ask for shipping quotes first")
		}
		for _, r := range sh.Rates {
			if r.ID != rateID {
				continue
			}
			if !s.Now().Before(r.ExpiresAt) {
				return conflict("shipping_expired", "That shipping price has expired; get new quotes")
			}
			return repository.SelectRate(ctx, tx, o.ID, r)
		}
		return invalid("Unknown shipping rate")
	})
}

// repriceBefore is called as the designer changes what a quote was priced for:
// while the order still waits for payment the rates and the shopper's choice
// are dropped, so they are quoted again for the new parcel and insured value;
// a checkout in flight blocks the change.
func (s *Services) repriceBefore(ctx context.Context, tx pgx.Tx, o *repository.OrderRow) error {
	if o.Status != "quoted" {
		return nil
	}
	if err := s.releaseHold(ctx, tx, o); err != nil {
		return err
	}
	return repository.InvalidateRates(ctx, tx, o.ID)
}

// SetShippingParcel lets the designer correct the parcel the estimate guessed.
func (s *Services) SetShippingParcel(ctx context.Context, p *Principal, id string, parcel shipping.Parcel) (*model.Order, error) {
	if errs := shipping.ValidateParcel(parcel); len(errs) > 0 {
		return nil, fieldsInvalid("parcel_invalid", "The parcel needs fixing", errs)
	}
	return s.orderAction(ctx, p, id, "designer", func(tx pgx.Tx, o *repository.OrderRow) error {
		if err := s.repriceBefore(ctx, tx, o); err != nil {
			return err
		}
		return repository.SetParcel(ctx, tx, o.ID, parcel)
	})
}

// SetShippingCustoms lets the designer confirm the HS code, description and
// declared value of what ships.
func (s *Services) SetShippingCustoms(ctx context.Context, p *Principal, id string, items []shipping.Item) (*model.Order, error) {
	return s.SetShippingDeclaration(ctx, p, id, items, "", "")
}

// SetShippingDeclaration is SetShippingCustoms with the contents type and the
// incoterm of the declaration; an empty one keeps what the shipment has.
func (s *Services) SetShippingDeclaration(ctx context.Context, p *Principal, id string, items []shipping.Item, contentsType, incoterm string) (*model.Order, error) {
	var bad []shipping.FieldError
	if !shipping.ValidContents(contentsType) {
		bad = append(bad, shipping.FieldError{Field: "contents_type", Message: "Use one of " + strings.Join(shipping.ContentsTypes, ", ")})
	}
	if !shipping.ValidIncoterm(incoterm) {
		bad = append(bad, shipping.FieldError{Field: "incoterm", Message: "Use " + strings.Join(shipping.Incoterms, ", ")})
	}
	if len(bad) > 0 {
		return nil, fieldsInvalid("customs_invalid", "The customs declaration needs fixing", bad)
	}
	return s.orderAction(ctx, p, id, "designer", func(tx pgx.Tx, o *repository.OrderRow) error {
		var ceiling int64 // no quote, no declaration
		if o.QuoteCents != nil {
			ceiling = *o.QuoteCents
		}
		checked, errs := shipping.ValidateCustoms(items, ceiling)
		if len(errs) > 0 {
			return fieldsInvalid("customs_invalid", "The customs declaration needs fixing", errs)
		}
		items = checked
		sh, err := repository.GetShipment(ctx, tx, o.ID)
		if err != nil {
			return err
		}
		if sh == nil {
			return conflict("shipping_not_quoted", "The shopper has not asked for shipping yet")
		}
		if err := s.repriceBefore(ctx, tx, o); err != nil {
			return err
		}
		return repository.SetCustoms(ctx, tx, o.ID, items, contentsType, incoterm)
	})
}

// shippedWithLabel buys the label for an order about to ship and returns the
// tracking number; an order with no chosen rate ships as before.
func (s *Services) buyLabel(ctx context.Context, p *Principal, id string, parcel *shipping.Parcel) (*shipping.Label, error) {
	if s.Shipping == nil {
		return nil, nil
	}
	var o *repository.OrderRow
	var sh *model.Shipment
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		if o, err = repository.GetOrder(ctx, tx, id); err != nil {
			return err
		}
		if o.DesignerAccountID != p.AccountID {
			return repository.ErrNotFound
		}
		sh, err = repository.GetShipment(ctx, tx, id)
		return err
	})
	if err != nil {
		return nil, err
	}
	if sh == nil || sh.Selected == nil {
		return nil, nil
	}
	if !canTransition(o.Status, "shipped") {
		return nil, invalidTransition(o.Status, "shipped")
	}
	// The label is only bought for the rate the shopper paid for.
	if o.Payment == nil || o.Payment.State == "pending" || sh.Selected.Total() != o.Payment.ShippingCents {
		return nil, conflict("shipping_mismatch", "The chosen shipping does not match what was paid")
	}
	if sh.TrackingNumber != nil { // a label bought on an earlier try
		return &shipping.Label{Carrier: deref(sh.Carrier), TrackingNumber: *sh.TrackingNumber}, nil
	}
	if parcel != nil {
		if errs := shipping.ValidateParcel(*parcel); len(errs) > 0 {
			return nil, fieldsInvalid("parcel_invalid", "The parcel needs fixing", errs)
		}
		sh.Parcel = *parcel
	}
	// The carrier is not asked to ship goods whose declaration it would refuse: an HS code that is not a code,
	// a line with no value, a total above the order's price.
	if sh.International {
		var ceiling int64
		if o.QuoteCents != nil {
			ceiling = *o.QuoteCents
		}
		checked, errs := shipping.ValidateCustoms(sh.Customs, ceiling)
		if len(errs) > 0 {
			return nil, fieldsInvalid("customs_invalid", "The customs declaration needs fixing before the label can be bought", errs)
		}
		sh.Customs = checked
	}
	to := sh.ShipTo
	to.Email = s.receiverEmail(ctx, o.CustomerAccountID)
	label, err := s.purchaseLabel(ctx, shipping.LabelRequest{Reference: id, Rate: *sh.Selected, From: sh.ShipFrom, To: to,
		Parcel: sh.Parcel, Customs: sh.Customs, International: sh.International, ContentsType: sh.ContentsType, Incoterm: sh.Incoterm})
	if err != nil {
		return nil, labelFailure(ctx, id, sh.Selected.Carrier, err)
	}
	label.LabelURL = s.keepDocument(ctx, id, "label", label.LabelURL, label.LabelFormat)
	label.InvoiceURL = s.keepDocument(ctx, id, "invoice", label.InvoiceURL, "PDF")
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		if parcel != nil {
			if err := repository.SetParcel(ctx, tx, id, *parcel); err != nil {
				return err
			}
		}
		return repository.RecordLabel(ctx, tx, id, label)
	})
	if err != nil {
		return &label, err
	}
	// A label that costs other than the rate paid books the difference.
	if variance := label.CostCents - sh.Selected.Total(); variance != 0 {
		err = s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
			return repository.BookShippingVariance(ctx, tx, id, o.Currency, variance)
		})
	}
	return &label, err
}

// labelLease is how long a try that wrote its purchase down is presumed alive; after it, the try is presumed
// dead and a lookup at the carrier decides whether the label was bought.
const labelLease = 5 * time.Minute

var (
	errLabelInProgress  = newErr(http.StatusConflict, "label_in_progress", "The label is being bought; try again in a moment")
	errLabelUnconfirmed = newErr(http.StatusConflict, "label_unconfirmed", "The carrier could not confirm whether the label was bought, so it was not bought again. Support has been told")
)

// purchaseLabel buys the label once. The purchase is written down before the carrier is asked, with a stable
// key; a repeat of it (after a crash, a lost answer, a second click) looks the purchase up at the carrier and
// records what it finds instead of buying again. Only an intent the carrier confirmed was never bought, or one
// that failed for certain, buys again.
func (s *Services) purchaseLabel(ctx context.Context, req shipping.LabelRequest) (shipping.Label, error) {
	adapter := ""
	if r, ok := s.Shipping.(interface{ AdapterOf(string) (string, bool) }); ok {
		adapter, _ = r.AdapterOf(req.Rate.ID)
	}
	id := req.Reference
	req.Key = "apparule-label-" + id
	var intent *repository.LabelIntent
	var claimed bool
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		intent, claimed, err = repository.ClaimLabelIntent(ctx, tx, id, req.Key, adapter, req.Rate.ID, labelLease)
		return err
	}); err != nil {
		return shipping.Label{}, err
	}
	// The drafts this purchase has used: kept in the intent and in memory, so a lookup in this very call covers them.
	tried := &triedDrafts{refs: append([]string(nil), intent.Tried...)}
	req.Tried = tried.list()
	req.Progress = func(ref string) error {
		if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error { return repository.AddTriedDraft(ctx, tx, id, ref) }); err != nil {
			// Not kept, so a lookup after a crash could not cover it: the purchase does not go ahead.
			slog.ErrorContext(ctx, "label draft not kept", "step", "shipping.intent", "request_id", id, "error", err)
			return err
		}
		tried.add(ref)
		return nil
	}
	mark := func(fn func(tx pgx.Tx) error) {
		if err := s.DB.AsSystem(ctx, fn); err != nil {
			slog.ErrorContext(ctx, "label intent not updated", "step", "shipping.intent", "request_id", id, "error", err)
		}
	}
	bought := func(l shipping.Label) shipping.Label {
		mark(func(tx pgx.Tx) error { return repository.MarkLabelBought(ctx, tx, id, l) })
		return l
	}

	switch {
	case intent.State == "bought" && intent.Label != nil: // bought on an earlier try, never recorded
		return *intent.Label, nil
	case claimed:
		return s.buyClaimed(ctx, req, tried, bought, mark)
	}

	// Another try wrote the purchase down and did not finish it: ask the carrier what happened to it.
	req.Tried = tried.list()
	found, err := shipping.FindLabelWith(ctx, s.Shipping, req)
	switch {
	case err == nil && found != nil:
		return bought(*found), nil
	case err != nil:
		if errors.Is(err, shipping.ErrNoLookup) && intent.Stale {
			slog.ErrorContext(ctx, "label purchase unconfirmed", "step", "shipping.intent", "request_id", id, "adapter", adapter)
		}
		if intent.Stale || errors.Is(err, shipping.ErrNoLookup) {
			return shipping.Label{}, errLabelUnconfirmed
		}
		return shipping.Label{}, errLabelInProgress
	case !intent.Stale:
		return shipping.Label{}, errLabelInProgress // the carrier has nothing yet, and the try may still be running
	}
	var took bool
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		took, err = repository.ReclaimLabelIntent(ctx, tx, id, labelLease)
		return err
	}); err != nil {
		return shipping.Label{}, err
	}
	if !took {
		return shipping.Label{}, errLabelInProgress
	}
	return s.buyClaimed(ctx, req, tried, bought, mark)
}

// triedDrafts is the carrier's ids of the drafts a purchase has used so far.
type triedDrafts struct {
	mu   sync.Mutex
	refs []string
}

func (t *triedDrafts) add(ref string) {
	t.mu.Lock()
	defer t.mu.Unlock()
	t.refs = append(t.refs, ref)
}

func (t *triedDrafts) list() []string {
	t.mu.Lock()
	defer t.mu.Unlock()
	return append([]string(nil), t.refs...)
}

// buyClaimed asks the carrier to sell the label for an intent this call owns, and settles the intent by what
// came back: bought, failed for certain, or looked up when the answer is unknown.
func (s *Services) buyClaimed(ctx context.Context, req shipping.LabelRequest, tried *triedDrafts, bought func(shipping.Label) shipping.Label, mark func(func(pgx.Tx) error)) (shipping.Label, error) {
	label, err := s.Shipping.BuyLabel(ctx, req)
	if err == nil {
		return bought(label), nil
	}
	if shipping.Definite(err) {
		mark(func(tx pgx.Tx) error { return repository.MarkLabelFailed(ctx, tx, req.Reference) })
		return shipping.Label{}, err
	}
	// The answer is unknown: the carrier may have sold the label before the failure. The lookup covers every
	// draft this call used, and an intent is marked failed only when it came back empty over all of them.
	req.Tried = tried.list()
	found, ferr := shipping.FindLabelWith(ctx, s.Shipping, req)
	switch {
	case ferr == nil && found != nil:
		return bought(*found), nil
	case ferr == nil:
		mark(func(tx pgx.Tx) error { return repository.MarkLabelFailed(ctx, tx, req.Reference) })
	}
	return shipping.Label{}, err // unknown stays pending: the next try looks it up before buying
}

// receiverEmail is the email the carrier may write to about a parcel: the shopper's account email, when it is
// well formed. It is read for the carrier's request and never stored on the shipment or shown to the designer.
func (s *Services) receiverEmail(ctx context.Context, accountID string) string {
	var email string
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		email, err = repository.AccountEmail(ctx, tx, accountID)
		return err
	}); err != nil || !shipping.ValidEmail(email) {
		return ""
	}
	return strings.TrimSpace(email)
}

// storedPrefix marks a document kept in our own storage: the order shows it
// through a signed link, so a client never has to open a data URL.
const storedPrefix = "store:"

// keepDocument turns a document the carrier returned inline (a data URL) into
// an object in storage and returns its marker; a link the carrier hosts is kept
// as it is. A document that cannot be stored stays inline and is never shown.
func (s *Services) keepDocument(ctx context.Context, requestID, name, url, format string) string {
	if !strings.HasPrefix(url, "data:") || s.Store == nil {
		return url
	}
	head, payload, ok := strings.Cut(strings.TrimPrefix(url, "data:"), ",")
	mime, _, _ := strings.Cut(head, ";")
	raw, err := base64.StdEncoding.DecodeString(payload)
	if !ok || err != nil || len(raw) == 0 {
		slog.WarnContext(ctx, "shipping document unreadable", "step", "shipping.document", "request_id", requestID, "name", name)
		return url
	}
	ext := strings.ToLower(format)
	if ext == "" {
		ext = "pdf"
	}
	key := fmt.Sprintf("shipping/%s/%s.%s", requestID, name, ext)
	if err := s.Store.Put(ctx, key, raw, mime); err != nil {
		slog.ErrorContext(ctx, "shipping document not stored", "step", "shipping.document", "request_id", requestID, "name", name, "error", err)
		return url
	}
	return storedPrefix + key
}

// documentLink is the link a client opens for a kept document: a signed link for
// ours, the carrier's own link as it is, nothing for anything else.
func (s *Services) documentLink(ctx context.Context, url *string) *string {
	if url == nil || *url == "" {
		return nil
	}
	switch {
	case strings.HasPrefix(*url, storedPrefix):
		if s.Store == nil {
			return nil
		}
		signed, err := s.Store.SignedURL(ctx, strings.TrimPrefix(*url, storedPrefix), time.Hour)
		if err != nil {
			return nil
		}
		return &signed
	case strings.HasPrefix(*url, "https://"), strings.HasPrefix(*url, "http://"):
		return url
	}
	return nil
}

// ApplyTracking stores carrier events for a tracking number and acts on them:
// the shopper hears of each step, and a delivery starts the 14-day clock after
// which a shipped order's payment is released; it does not release it.
func (s *Services) ApplyTracking(ctx context.Context, tracking string, events []shipping.Event) error {
	if len(events) == 0 {
		return nil
	}
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		id, err := repository.RequestByTracking(ctx, tx, tracking)
		if errors.Is(err, repository.ErrNotFound) {
			return nil // not ours
		}
		if err != nil {
			return err
		}
		o, err := repository.LockOrder(ctx, tx, id)
		if err != nil {
			return err
		}
		status, changed, err := repository.AddShipmentEvents(ctx, tx, id, events)
		if err != nil || !changed {
			return err
		}
		// A carrier's delivery starts the 14-day auto-release clock; the payment
		// stays held until the shopper confirms or the clock runs out.
		deliveredAt := latestDelivery(events)
		text := trackingText(o.OrderNumber, status)
		if status == shipping.StatusDelivered && o.Status == "shipped" && !deliveredAt.IsZero() {
			releaseOn := deliveredAt.Add(AutoReleaseAfter)
			text = func(lang string) string {
				return i18n.T(lang, "n.tracking_delivered_confirm", "order", o.OrderNumber, "date", shortDate(lang, releaseOn))
			}
		}
		if text != nil {
			if err := s.partyNote(ctx, tx, o, o.CustomerAccountID, "status_change", text, nil); err != nil {
				return err
			}
			if status == shipping.StatusException || status == shipping.StatusReturned {
				if err := s.partyNote(ctx, tx, o, o.DesignerAccountID, "status_change", text, nil); err != nil {
					return err
				}
			}
		}
		if status == shipping.StatusDelivered && o.Status == "shipped" && !deliveredAt.IsZero() {
			return s.OnCarrierDelivered(ctx, tx, id, deliveredAt)
		}
		return nil
	})
}

// latestDelivery is when the carrier says the parcel arrived: its newest
// delivered event; zero when none of them is.
func latestDelivery(events []shipping.Event) time.Time {
	var at time.Time
	for _, e := range events {
		if e.Status == shipping.StatusDelivered && e.OccurredAt.After(at) {
			at = e.OccurredAt
		}
	}
	return at
}

func trackingText(number, status string) func(string) string {
	switch status {
	case shipping.StatusInTransit:
		return say("n.tracking_in_transit", "order", number)
	case shipping.StatusOutForDelivery:
		return say("n.tracking_out_for_delivery", "order", number)
	case shipping.StatusDelivered:
		return say("n.tracking_delivered", "order", number)
	case shipping.StatusException:
		return say("n.tracking_exception", "order", number)
	case shipping.StatusReturned:
		return say("n.tracking_returned", "order", number)
	}
	return nil
}

// ReceiveShippingWebhook verifies a webhook the default carrier signed in the
// legacy header and applies its events.
func (s *Services) ReceiveShippingWebhook(ctx context.Context, body []byte, signature string) error {
	if s.Shipping == nil {
		return ErrBadSignature
	}
	tracking, events, err := s.Shipping.ParseWebhook(body, signature)
	return s.applyWebhook(ctx, tracking, events, err)
}

// ReceiveShippingWebhookFor verifies a push from the named adapter ("" is the
// default one) against the signature header that adapter signs in.
func (s *Services) ReceiveShippingWebhookFor(ctx context.Context, adapter string, body []byte, h http.Header) error {
	if s.Shipping == nil {
		return ErrBadSignature
	}
	tracking, events, err := shipping.WebhookWith(s.Shipping, adapter, body, h)
	return s.applyWebhook(ctx, tracking, events, err)
}

func (s *Services) applyWebhook(ctx context.Context, tracking string, events []shipping.Event, err error) error {
	if errors.Is(err, shipping.ErrBadSignature) {
		return ErrBadSignature
	}
	if err != nil {
		return invalid("Unreadable shipping event")
	}
	return s.ApplyTracking(ctx, tracking, events)
}

// pollBatch is how many shipments one poll asks about: the ones polled longest ago.
const pollBatch = 50

// ShippingPoll asks the carrier that issued each shipment still travelling
// about it, the backstop for a webhook that never came.
func (s *Services) ShippingPoll(ctx context.Context) error {
	if s.Shipping == nil {
		return nil
	}
	var open []repository.TrackedShipment
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		open, err = repository.OpenShipments(ctx, tx, pollBatch, 20*time.Minute)
		return err
	}); err != nil {
		return err
	}
	var failed int
	for _, t := range open {
		events, err := shipping.TrackWith(ctx, s.Shipping, t.Adapter, t.Tracking, t.CarrierRef)
		if err == nil {
			err = s.ApplyTracking(ctx, t.Tracking, events)
		}
		if err != nil {
			failed++
			slog.WarnContext(ctx, "tracking poll failed", "step", "shipping.poll", "request_id", t.RequestID, "error", err)
		}
		_ = s.DB.AsSystem(ctx, func(tx pgx.Tx) error { return repository.TouchShipment(ctx, tx, t.RequestID) })
	}
	slog.InfoContext(ctx, "shipping poll", "step", "shipping.poll", "open", len(open), "failed", failed)
	if now := s.now(); now.Minute() < 15 { // the poll runs every 15 minutes: read wallets once an hour
		s.readWallets(ctx)
	}
	return nil
}

// walletReadTimeout keeps the hourly wallet read from stretching a poll past its scheduler deadline.
const walletReadTimeout = 5 * time.Second

// readWallets logs what each carrier wallet holds, and "carrier wallet low" under the deployment's
// threshold (or once it is empty), which alerts the team before a label is refused.
func (s *Services) readWallets(ctx context.Context) {
	ctx, cancel := context.WithTimeout(ctx, walletReadTimeout)
	defer cancel()
	balances, err := shipping.BalancesWith(ctx, s.Shipping)
	if err != nil {
		slog.WarnContext(ctx, "carrier wallet unreadable", "step", "shipping.balance", "reason", shipping.Reason(err))
	}
	for _, b := range balances {
		slog.InfoContext(ctx, "carrier wallet", "step", "shipping.balance", "carrier", b.Carrier, "amount", b.Amount, "currency", b.Currency)
		if b.Amount <= 0 || b.Amount < s.Config.Shipping.WalletLowBelow {
			slog.ErrorContext(ctx, "carrier wallet low", "step", "shipping.balance", "carrier", b.Carrier, "amount", b.Amount,
				"currency", b.Currency, "below", s.Config.Shipping.WalletLowBelow)
		}
	}
}

// shipView attaches the order's shipment for the viewer: a shopper never gets
// the label or the designer's street.
func shipView(o *repository.OrderRow, sh *model.Shipment, viewer string) {
	if sh == nil {
		return
	}
	if viewer == o.CustomerAccountID {
		sh.LabelURL, sh.InvoiceURL, sh.LabelFormat = nil, nil, nil
		sh.ShipFrom = shipping.Address{City: sh.ShipFrom.City, State: sh.ShipFrom.State, Country: sh.ShipFrom.Country}
	}
	sh.DutiesPayer, sh.DutiesNote = shipping.Duties(sh.International, sh.ShipTo.Country, sh.Selected != nil && sh.Selected.DutiesIncluded)
	o.Shipping = sh
}

// ShippingVarianceReport is staff reporting of labels whose cost differed
// from the shipping the shopper paid, with the net per currency.
type ShippingVarianceReport struct {
	Items []repository.ShippingVariance `json:"items"`
	// Totals is the platform's net cost (positive) or saving (negative) by currency.
	Totals map[string]int64 `json:"totals"`
}

func (s *Services) ShippingVariance(ctx context.Context, p *Principal, from, to time.Time) (*ShippingVarianceReport, error) {
	if !p.IsStaff {
		return nil, newErr(http.StatusForbidden, "forbidden", "Reporting is staff-only")
	}
	if from.IsZero() {
		from = s.Now().AddDate(0, -1, 0)
	}
	if to.IsZero() {
		to = s.Now().Add(time.Hour)
	}
	out := &ShippingVarianceReport{Totals: map[string]int64{}}
	// Staff are not parties to the orders: the report reads as the system.
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		out.Items, err = repository.ShippingVariances(ctx, tx, from, to, 500)
		return err
	})
	for _, v := range out.Items {
		out.Totals[v.Currency] += v.Variance
	}
	return out, err
}

// releaseCheckout is the provider saying the order's current checkout failed
// or expired: the shopper may change the rate and the address again.
func (s *Services) releaseCheckout(ctx context.Context, reference string) {
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		_, err := repository.MarkPaymentAbandoned(ctx, tx, reference)
		return err
	})
	if err != nil {
		slog.WarnContext(ctx, "checkout release failed", "step", "payment.abandoned", "reference", reference, "error", err)
	}
}
