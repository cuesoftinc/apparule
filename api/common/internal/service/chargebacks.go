package service

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/currency"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// Card disputes (chargebacks), from Stripe's charge.dispute.created and
// charge.dispute.closed and Paystack's charge.dispute.create and
// charge.dispute.resolve. While one is open the payment is frozen and its
// payout (or refund) is held back; won clears it and sends the held payout;
// lost means the provider took the money back, so the escrow is drawn down
// into the refund account and the order refunded without a second refund.

var chargebackNamespace = uuid.MustParse("b3c5d1e0-4a7f-4c2e-9d18-6f0a2c8e5b17")

// chargeback is one dispute event, whichever provider sent it.
type chargeback struct {
	Provider    string
	DisputeID   string
	Kind        string // opened | won | lost
	ProviderRef string // the transaction or payment intent the dispute is on
	Reference   string // a checkout reference, when the event names one
	// LostCents is how much of the charge the provider took back when it ruled
	// against the payment; 0 or the whole charge is a full loss.
	LostCents int64
	// Currency is the event's own currency; ChargeCents the transaction amount it
	// carries (Paystack's data.transaction.amount), 0 when the event has none. Both
	// are checked against the payment before any money moves.
	Currency, TransactionCurrency string
	ChargeCents                   int64
}

// onChargeback applies one dispute event inside a system transaction; an
// event already applied, or one for a payment that is not an order's, is a no-op.
func (s *Services) onChargeback(ctx context.Context, tx pgx.Tx, c chargeback) error {
	requestID, err := repository.PaymentByProviderRef(ctx, tx, c.ProviderRef, c.Reference)
	if errors.Is(err, repository.ErrNotFound) {
		return nil // an ad charge, a ticket, or a payment this ledger never held
	}
	if err != nil {
		return err
	}
	outcome := uuid.NewSHA1(chargebackNamespace, []byte(c.Provider+":"+c.DisputeID+":"+c.Kind)).String()
	reason := "chargeback_" + c.Kind
	payload, _ := json.Marshal(map[string]string{"provider": c.Provider, "dispute": c.DisputeID, "kind": c.Kind})
	fresh, err := repository.RecordOutcome(ctx, tx, outcome, "chargeback_"+c.Kind, &requestID, nil, &reason, payload)
	if err != nil || !fresh {
		return err
	}
	o, err := repository.LockOrder(ctx, tx, requestID)
	if err != nil {
		return err
	}
	if o.Payment == nil {
		return nil
	}
	if c.Kind == "lost" || c.Kind == "won" {
		// Money moves on these two, so the event must describe this payment, in its unit.
		if reason := checkChargeback(c, o.Payment); reason != "" {
			slog.ErrorContext(ctx, "dispute event does not match the payment; nothing released", "step", "payments.chargeback",
				"request_id", requestID, "dispute", c.DisputeID, "reason", reason)
			return repository.FlagOutcomeAs(ctx, tx, outcome, "not_applied", reason)
		}
	}
	switch c.Kind {
	case "review":
		// The dispute stays as it was; the stored outcome is flagged for a human.
		slog.ErrorContext(ctx, "dispute resolved with a resolution this ledger does not know", "step", "payments.chargeback",
			"request_id", requestID, "dispute", c.DisputeID)
		return repository.FlagOutcomeAs(ctx, tx, outcome, "not_applied", "unknown_dispute_resolution")
	case "opened":
		if o.Payment.Chargeback == "lost" {
			return nil
		}
		if err := repository.SetChargeback(ctx, tx, o.ID, "open"); err != nil {
			return err
		}
		text := say("n.chargeback_opened", "order", o.OrderNumber)
		for _, to := range []string{o.DesignerAccountID, o.CustomerAccountID} {
			if err := s.partyNote(ctx, tx, o, to, "status_change", text, nil); err != nil {
				return err
			}
		}
		return nil
	case "won":
		if err := repository.SetChargeback(ctx, tx, o.ID, "won"); err != nil {
			return err
		}
		o.Payment.Chargeback = "won"
		// What was held back goes out now: the payout of a delivered order, or the refund of a refunded one.
		if o.Payment.State == "held" && (o.Status == "delivered" || o.Status == "refunded") {
			eventID, at, err := repository.AddOrderEvent(ctx, tx, o.ID, "payout_retry", "system")
			if err != nil {
				return err
			}
			return s.publishTransition(ctx, tx, o, o.Status, o.Status, "system", eventID, at)
		}
		return nil
	case "lost":
		return s.chargebackLost(ctx, tx, o, outcome, c.LostCents)
	}
	return nil
}

// checkChargeback says why an event cannot be trusted to move this payment's
// money, or "" when it can. Paystack and Stripe both state amounts in the
// currency's minor unit, which is ours, so the amounts compare directly; what
// is checked is that the event names the same currency, that Paystack's
// transaction amount is the amount we charged, that the currency is one whose
// minor unit the provider and we share (Paystack: two decimals), and that a
// loss is more than nothing and no more than the charge.
func checkChargeback(c chargeback, p *model.Payment) string {
	if c.Currency == "" || !strings.EqualFold(c.Currency, p.Currency) {
		return "chargeback_currency_mismatch"
	}
	if c.TransactionCurrency != "" && !strings.EqualFold(c.TransactionCurrency, p.Currency) {
		return "chargeback_currency_mismatch"
	}
	if !currency.Known(p.Currency) {
		return "chargeback_unknown_currency"
	}
	if c.Provider == "paystack" {
		if currency.Exponent(p.Currency) != 2 {
			return "chargeback_unit_mismatch"
		}
		if c.ChargeCents != p.AmountCents {
			return "chargeback_amount_mismatch"
		}
	}
	if c.LostCents < 0 || c.LostCents > p.AmountCents {
		return "chargeback_amount_mismatch"
	}
	if c.Kind == "lost" && c.LostCents == 0 {
		return "chargeback_amount_missing"
	}
	return ""
}

// chargebackLost books the money the provider took back: out of escrow when
// it was still held, and out of the platform's own pocket when it had already
// been paid out (the designer keeps what was sent).
func (s *Services) chargebackLost(ctx context.Context, tx pgx.Tx, o *repository.OrderRow, outcome string, lost int64) error {
	amount := o.Payment.AmountCents - o.Payment.RefundedCents
	if lost > 0 && lost < amount {
		return s.chargebackLostInPart(ctx, tx, o, outcome, lost)
	}
	lines := []repository.LedgerLine{{Account: "escrow", Amount: -amount}, {Account: "refund", Amount: amount}}
	if o.Payment.State != "held" {
		lines = []repository.LedgerLine{{Account: "refund", Amount: amount}, {Account: "platform_fee", Amount: -amount}}
		slog.ErrorContext(ctx, "chargeback lost after the money left escrow; the platform bears it", "step", "payments.chargeback",
			"request_id", o.ID, "amount_cents", amount)
	}
	if err := repository.AppendLedger(ctx, tx, outcome, o.ID, o.Payment.Currency, lines); err != nil {
		return err
	}
	if err := repository.SetChargeback(ctx, tx, o.ID, "lost"); err != nil {
		return err
	}
	o.Payment.Chargeback = "lost"
	if o.Payment.State == "held" {
		if err := repository.SetPaymentState(ctx, tx, o.ID, "refunded", nil, nil); err != nil {
			return err
		}
		// An order still in flight ends refunded (through disputed, the one way
		// the lifecycle reaches refunded from work in progress); the guard in
		// publishTransition sends no second refund to the provider.
		switch o.Status {
		case "paid", "in_progress", "shipped":
			reasonOther := "other"
			if err := s.move(ctx, tx, o, "disputed", "system", repository.OrderChange{DisputeReason: &reasonOther}); err != nil {
				return err
			}
			fallthrough
		case "disputed":
			if err := s.move(ctx, tx, o, "refunded", "system", repository.OrderChange{}); err != nil {
				return err
			}
		}
	}
	text := say("n.chargeback_lost", "order", o.OrderNumber)
	for _, to := range []string{o.DesignerAccountID, o.CustomerAccountID} {
		if err := s.partyNote(ctx, tx, o, to, "status_change", text, nil); err != nil {
			return err
		}
	}
	return nil
}

// chargebackLostInPart books a loss smaller than the charge: the provider took
// back `lost`, which counts as a refund of that part, and the rest is released
// as it would be after a dispute settled in part (commerce is told the part
// already refunded, so it refunds nothing and pays out the rest less its fee).
func (s *Services) chargebackLostInPart(ctx context.Context, tx pgx.Tx, o *repository.OrderRow, outcome string, lost int64) error {
	lines := []repository.LedgerLine{{Account: "escrow", Amount: -lost}, {Account: "refund", Amount: lost}}
	if o.Payment.State != "held" {
		lines = []repository.LedgerLine{{Account: "refund", Amount: lost}, {Account: "platform_fee", Amount: -lost}}
		slog.ErrorContext(ctx, "chargeback lost in part after the payout; the platform bears it", "step", "payments.chargeback",
			"request_id", o.ID, "amount_cents", lost)
	}
	if err := repository.AppendLedger(ctx, tx, outcome, o.ID, o.Payment.Currency, lines); err != nil {
		return err
	}
	// Settled: nothing is frozen any more, and what the rest of the order does is its own.
	if err := repository.SetChargeback(ctx, tx, o.ID, "won"); err != nil {
		return err
	}
	o.Payment.Chargeback = "won"
	if o.Payment.State == "held" {
		// Still to be paid out or refunded: the part taken back counts as already
		// refunded. The agreed refund (request.refund_cents) is left as support
		// set it; publishTransition sends the larger of the two as the refund
		// and this as already refunded, so commerce refunds only what is left
		// of the agreed amount and pays out the rest less its fee.
		if err := repository.AddPaymentRefund(ctx, tx, o.ID, lost); err != nil {
			return err
		}
		o.Payment.RefundedCents += lost
	}
	text := say("n.chargeback_partial", "order", o.OrderNumber)
	for _, to := range []string{o.DesignerAccountID, o.CustomerAccountID} {
		if err := s.partyNote(ctx, tx, o, to, "status_change", text, nil); err != nil {
			return err
		}
	}
	// An order that already asked for its money (delivered: the payout; refunded:
	// the refund) asks again now that nothing holds it. One still in flight, or
	// disputed, sends it when it moves on.
	if o.Payment.State == "held" && (o.Status == "delivered" || o.Status == "refunded") {
		eventID, at, err := repository.AddOrderEvent(ctx, tx, o.ID, "payout_retry", "system")
		if err != nil {
			return err
		}
		return s.publishTransition(ctx, tx, o, o.Status, o.Status, "system", eventID, at)
	}
	return nil
}

// stripeChargeback reads a Stripe dispute event; ok is false for one that is not a dispute's open or close.
func stripeChargeback(eventType string, object json.RawMessage) (chargeback, bool) {
	var d struct {
		ID            string `json:"id"`
		PaymentIntent string `json:"payment_intent"`
		Status        string `json:"status"`
		Amount        int64  `json:"amount"`
		Currency      string `json:"currency"`
	}
	if json.Unmarshal(object, &d) != nil || d.ID == "" || d.PaymentIntent == "" {
		return chargeback{}, false
	}
	c := chargeback{Provider: "stripe", DisputeID: d.ID, ProviderRef: d.PaymentIntent, Currency: strings.ToUpper(d.Currency)}
	switch eventType {
	case "charge.dispute.created":
		c.Kind = "opened"
	case "charge.dispute.closed":
		// Stripe closes a dispute won, lost, or (an inquiry that never became one) warning_closed.
		if d.Status == "lost" {
			c.Kind = "lost"
			c.LostCents = d.Amount
		} else {
			c.Kind = "won"
			c.LostCents = d.Amount // only checked against the payment, never booked
		}
	default:
		return chargeback{}, false
	}
	return c, true
}

// paystackChargeback reads a Paystack dispute event.
//
// Sources: Paystack's own webhook samples, github.com/PaystackOSS/doc-code-snippets
// at src/doc/payments/webhooks/events/ (charge-dispute-create.json,
// charge-dispute-remind.json, charge-dispute-resolve.json), which name the events
// charge.dispute.create, charge.dispute.remind and charge.dispute.resolve and give
// the payload: data.id, data.refund_amount, data.currency, data.status,
// data.resolution, data.transaction.{id,reference,amount}. The resolve sample
// carries resolution "auto-accepted" (the merchant did not respond in time). The
// dispute API reference, https://paystack.com/docs/api/dispute/ (source:
// github.com/PaystackOSS/openapi, components/schemas/DisputeResolve.yaml), names
// the resolutions a merchant submits: merchant-accepted and declined.
// merchant-accepted and auto-accepted are a loss, declined a win; any other
// resolution leaves the dispute open and flagged for staff. refund_amount is what
// Paystack takes back: less than the charge is a partial loss. charge.dispute.remind
// changes nothing.
func paystackChargeback(eventType string, data json.RawMessage) (chargeback, bool) {
	var d struct {
		ID           json.Number `json:"id"`
		Resolution   string      `json:"resolution"`
		RefundAmount int64       `json:"refund_amount"`
		Currency     string      `json:"currency"`
		Transaction  struct {
			ID        json.Number `json:"id"`
			Reference string      `json:"reference"`
			Amount    json.Number `json:"amount"`
			// A charge whose fees the customer bore states what was requested.
			Requested json.Number `json:"requested_amount"`
			Fees      json.Number `json:"fees"`
			Currency  string      `json:"currency"`
		} `json:"transaction"`
	}
	if json.Unmarshal(data, &d) != nil || (d.Transaction.ID == "" && d.Transaction.Reference == "") {
		return chargeback{}, false
	}
	c := chargeback{Provider: "paystack", DisputeID: d.ID.String(), ProviderRef: d.Transaction.ID.String(), Reference: d.Transaction.Reference,
		Currency: strings.ToUpper(d.Currency), TransactionCurrency: strings.ToUpper(d.Transaction.Currency), ChargeCents: chargedCents(d.Transaction.Amount, d.Transaction.Requested, d.Transaction.Fees)}
	switch eventType {
	case "charge.dispute.create":
		c.Kind = "opened"
	case "charge.dispute.resolve":
		switch strings.ToLower(d.Resolution) {
		case "merchant-accepted", "auto-accepted":
			c.Kind = "lost"
			c.LostCents = d.RefundAmount
		case "declined":
			c.Kind = "won"
			c.LostCents = d.RefundAmount
		default:
			c.Kind = "review" // a resolution the docs do not name: staff decide
		}
	default:
		return chargeback{}, false
	}
	return c, true
}

// chargedCents is the transaction amount a dispute carries as the amount we
// charged: 0 when it has none, -1 when it does not fit its requested amount and fees.
func chargedCents(amount, requested, fees json.Number) int64 {
	if amount == "" {
		return 0
	}
	return paystackSettledAmount(amount, requested, fees)
}
