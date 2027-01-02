package service

import (
	"context"
	"log/slog"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// RefundTerms are the terms an order was paid under. From Config.RefundTermsFrom on, a dispute may be settled in part and a full refund
// leaves out Paystack's processing fee; an order paid before it is refunded in full.
type RefundTerms int

const (
	// RefundTermsUnknown is an order whose paid time nobody knows: a person decides, it is never guessed.
	RefundTermsUnknown RefundTerms = iota
	RefundTermsBefore
	RefundTermsFrom
)

// paidAtSlack is how far the provider's clock may run ahead of ours.
const paidAtSlack = 5 * time.Minute

// refundTermsOf compares when the order was paid with the day the terms change. A payment is never booked before it is paid, so one booked
// before that day was paid before it; one booked later needs the provider's own time.
func refundTermsOf(from time.Time, paidAt, bookedAt *time.Time) RefundTerms {
	switch {
	case from.IsZero():
		return RefundTermsFrom
	case paidAt != nil && paidAt.Before(from), bookedAt != nil && bookedAt.Before(from):
		return RefundTermsBefore
	case paidAt != nil:
		return RefundTermsFrom
	}
	return RefundTermsUnknown
}

// refundTerms reads them for an order; tx runs as the system.
func (s *Services) refundTerms(ctx context.Context, tx pgx.Tx, orderID string) (RefundTerms, error) {
	paidAt, bookedAt, err := repository.PaidAndBookedAt(ctx, tx, orderID)
	return refundTermsOf(s.Config.RefundTermsFrom, paidAt, bookedAt), err
}

// refundNote ends an order's refund note with the fee rule only where the order was paid under it.
func (s *Services) refundNote(ctx context.Context, tx pgx.Tx, o *repository.OrderRow, msg func(string) string) (func(string) string, error) {
	terms, err := s.refundTerms(ctx, tx, o.ID)
	if err != nil || terms != RefundTermsFrom {
		return msg, err
	}
	return withFeeNote(msg, paidProvider(o)), nil
}

// providerPaidAt reads the paid time of a charge as commerce sent it. Missing, unreadable or later than now: empty. The payment is booked
// all the same.
func providerPaidAt(ctx context.Context, raw *string, now time.Time) *time.Time {
	if raw == nil {
		return nil
	}
	at, err := time.Parse(time.RFC3339Nano, *raw)
	if err != nil || at.After(now.Add(paidAtSlack)) {
		slog.WarnContext(ctx, "paid time of a charge left out", "step", "payments.outcome", "unreadable", err != nil)
		return nil
	}
	return &at
}
