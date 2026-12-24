package service

import (
	"context"
	"encoding/json"
	"errors"
	"strings"

	"log/slog"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// The Paystack account is shared with other Cuesoft products, and Paystack sends every live event to every
// webhook URL on the account. These are the references Apparule makes; anything else is someone else's money.
var ownChargePrefixes = []string{"apr_", "adc_", "tkt_"}

const ownTransferPrefix = "po_"

func ownCharge(reference string) bool {
	for _, p := range ownChargePrefixes {
		if strings.HasPrefix(reference, p) {
			return true
		}
	}
	return false
}

// paystackEventIsOurs says whether a signed Paystack event is about Apparule's own money: its charges, its
// transfers, and refunds and disputes of its own charges. A refund or dispute that names the charge only by its
// Paystack id is ours when a payment here holds that id, and a refund is ours when Apparule recorded its id. Other events are not stored, forwarded or alerted on.
func paystackEventIsOurs(ctx context.Context, tx pgx.Tx, event string, data json.RawMessage) (bool, error) {
	var d struct {
		Reference            string          `json:"reference"`
		TransactionReference string          `json:"transaction_reference"`
		Transaction          json.RawMessage `json:"transaction"`
	}
	_ = json.Unmarshal(data, &d)
	switch {
	case strings.HasPrefix(event, "charge.dispute."), strings.HasPrefix(event, "refund."):
		var t struct {
			ID        json.Number `json:"id"`
			Reference string      `json:"reference"`
		}
		var id string
		if len(d.Transaction) > 0 && d.Transaction[0] == '{' {
			_ = json.Unmarshal(d.Transaction, &t)
			id = t.ID.String()
		} else if len(d.Transaction) > 0 {
			var n json.Number
			if json.Unmarshal(d.Transaction, &n) == nil {
				id = n.String()
			}
		}
		ref := t.Reference
		if ref == "" {
			ref = d.TransactionReference
		}
		if ref != "" && ownCharge(ref) {
			return true, nil
		}
		if strings.HasPrefix(event, "refund.") {
			// Paystack's refund events carry the refund's own id and reference, often without the charge's: a
			// refund Apparule made is recorded under that id. One that lands before the record is left out, which
			// costs nothing: refunds are confirmed by commerce's own lookups, not by these events.
			var r struct {
				ID json.Number `json:"id"`
			}
			_ = json.Unmarshal(data, &r)
			if ok, err := repository.RefundIssued(ctx, tx, r.ID.String()); ok || err != nil {
				return ok, err
			}
		}
		// Paystack's own dispute samples carry a reference it made up, not the merchant's, so a reference that
		// isn't ours still falls through to the charge's id.
		if id == "" {
			return false, nil
		}
		known, err := repository.ChargeIDKnown(ctx, tx, id)
		if err == nil && !known && strings.HasPrefix(event, "charge.dispute.") {
			// A ticket's charge keeps no Paystack id, and other products' disputes reach this URL too, so an
			// unmatched dispute is logged for the record rather than raised.
			slog.WarnContext(ctx, "webhook dispute matches no charge here; ignored", "step", "webhook", "event", event, "transaction", id)
		}
		return known, err
	case strings.HasPrefix(event, "charge."):
		return ownCharge(d.Reference), nil
	case strings.HasPrefix(event, "transfer."):
		return strings.HasPrefix(d.Reference, ownTransferPrefix), nil
	}
	return false, nil
}

// settleVerifiedCharge handles a signed charge.success for one of Apparule's references: it asks Paystack for the
// transaction (GET /transaction/verify) and settles from that answer, through the same path as the customer's
// return, so the webhook and the return converge on one outcome keyed by the Paystack transaction id. A failed
// lookup returns an error, so Paystack delivers the event again.
func (s *Services) settleVerifiedCharge(ctx context.Context, reference, scheme string) error {
	data, err := s.verifyReference(ctx, reference)
	if err != nil {
		return s.lookupFailed(ctx, "charge.success", err)
	}
	if data.Reference != reference || data.Status != "success" {
		slog.WarnContext(ctx, "webhook charge not confirmed by Paystack; nothing settled", "step", "webhook",
			"reference", reference, "status", data.Status, "scheme", scheme)
		return nil
	}
	slog.InfoContext(ctx, "webhook event verified", "step", "webhook", "event", "charge.success", "scheme", scheme)
	if strings.HasPrefix(reference, "tkt_") {
		if err := s.sameMode(data); err != nil {
			return s.lookupFailed(ctx, "charge.success", err)
		}
		return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
			return s.settleTicketCharge(ctx, tx, reference, paystackSettledAmount(data.Amount, data.RequestedAmount, data.Fees), data.Currency)
		})
	}
	if err := s.enqueueVerified(ctx, data); errors.Is(err, errPaystackModeMismatch) {
		return s.lookupFailed(ctx, "charge.success", err)
	} else if errors.Is(err, repository.ErrNotFound) {
		// Paystack confirms money arrived for one of our references that no order, campaign or ticket here can take:
		// nothing a retry changes, so a person is told.
		slog.ErrorContext(ctx, "money needs attention", "step", "webhook", "kind", "charge_unmatched", "event", "charge.success",
			"reference", reference, "scheme", scheme)
		return nil
	} else if err != nil {
		return err
	}
	return nil
}

// lookupFailed answers a webhook whose Paystack lookup failed. An outage fails it, so Paystack delivers again; a
// refusal a retry cannot fix (a key missing a scope, the other mode's transaction, an unknown reference) is
// acknowledged and raised for a person, never retried for ever.
func (s *Services) lookupFailed(ctx context.Context, event string, err error) error {
	if !permanentLookupFailure(err) {
		return err
	}
	slog.ErrorContext(ctx, "money needs attention", "step", "webhook", "kind", "webhook_lookup_refused", "event", event, "error", err)
	return nil
}

// transferFinal says whether a Paystack transfer status is one it will not move on from, as far as event goes: a
// success can still be reversed, so for transfer.reversed only failed and reversed are final.
func transferFinal(event, status string) bool {
	if event == "transfer.reversed" {
		return status == "failed" || status == "reversed"
	}
	return status == "success" || status == "failed" || status == "reversed"
}

// errTransferNotYetConfirmed fails a webhook for one of our payouts whose status Paystack's lookup doesn't show
// yet, so Paystack delivers it again.
var errTransferNotYetConfirmed = errors.New("Paystack's lookup does not confirm the transfer event yet")

// transferConfirmed says whether Paystack's own status for a payout transfer agrees with the event that names it:
// a payout is marked paid, failed or reversed only on Paystack's answer, never on the event's body.
func (s *Services) transferConfirmed(ctx context.Context, event, reference, scheme string) (bool, error) {
	want := map[string]string{"transfer.success": "success", "transfer.failed": "failed", "transfer.reversed": "reversed"}[event]
	if want == "" {
		return false, nil // transfer.created and the rest change nothing here
	}
	status, found, err := s.paystackTransferStatus(ctx, reference)
	if err != nil {
		return false, s.lookupFailed(ctx, event, err)
	}
	if found && status == want {
		return true, nil
	}
	var ours bool
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		var err error
		ours, err = repository.PayoutReferenceKnown(ctx, tx, reference)
		return err
	}); err != nil {
		return false, err
	}
	slog.WarnContext(ctx, "webhook transfer not confirmed by Paystack; nothing changed", "step", "webhook",
		"event", event, "reference", reference, "found", found, "status", status, "ours", ours, "scheme", scheme)
	if ours && (!found || !transferFinal(event, status)) {
		// Paystack's lookup can lag its own event by seconds: fail it, so Paystack delivers again once they agree.
		// A different final status (a stale success after a reversal) never will, so that one is acknowledged.
		return false, errTransferNotYetConfirmed
	}
	return false, nil
}
