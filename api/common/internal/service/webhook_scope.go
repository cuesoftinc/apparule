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
// Paystack id is ours when a payment here holds that id. Other events are not stored, forwarded or alerted on.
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
		if ref != "" {
			return ownCharge(ref), nil
		}
		if id == "" {
			return false, nil
		}
		_, err := repository.PaymentByProviderRef(ctx, tx, id, "")
		if errors.Is(err, repository.ErrNotFound) {
			return false, nil
		}
		return err == nil, err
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
		return err
	}
	if data.Reference != reference || data.Status != "success" {
		slog.WarnContext(ctx, "webhook charge not confirmed by Paystack; nothing settled", "step", "webhook",
			"reference", reference, "status", data.Status, "scheme", scheme)
		return nil
	}
	slog.InfoContext(ctx, "webhook event verified", "step", "webhook", "event", "charge.success", "scheme", scheme)
	if strings.HasPrefix(reference, "tkt_") {
		return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
			return s.settleTicketCharge(ctx, tx, reference, paystackSettledAmount(data.Amount, data.RequestedAmount, data.Fees), data.Currency)
		})
	}
	return s.enqueueVerified(ctx, data)
}
