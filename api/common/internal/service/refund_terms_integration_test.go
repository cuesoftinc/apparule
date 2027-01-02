package service_test

import (
	"context"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
)

// An order paid before the terms change is refunded in full, whenever its dispute is settled; one paid from that day on may be settled in
// part, and its refund note says Paystack's fee stays; one whose paid time nobody knows is never settled in part by itself.
func TestTheDayAnOrderWasPaidDecidesItsRefund(t *testing.T) {
	ctx := context.Background()
	when := func(at time.Time) *time.Time { return &at }
	from := time.Now().Add(-10 * 24 * time.Hour).UTC().Truncate(time.Second)
	for tag, c := range map[string]struct {
		paid, booked *time.Time
		refused      string
		feeNote      bool
	}{
		"tbefore":  {nil, when(from.Add(-time.Second)), "full_refund_only", false},
		"tlate":    {when(from.Add(-time.Second)), when(from.Add(time.Hour)), "full_refund_only", false},
		"tfrom":    {when(from), when(from.Add(time.Second)), "", true},
		"tunknown": {nil, when(from), "paid_time_unknown", false},
	} {
		t.Run(tag, func(t *testing.T) {
			r := heldOrder(t, tag, "shipped")
			r.e.s.Config.RefundTermsFrom = from
			r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
				if _, err := tx.Exec(ctx, `UPDATE payment SET paid_at = $2 WHERE request_id = $1`, r.id, c.paid); err != nil {
					return err
				}
				_, err := tx.Exec(ctx, `INSERT INTO payment_outcome (outcome_id, kind, request_id, payload, created_at) VALUES ($1, 'charge_settled', $2, '{}', $3)`,
					uuid.NewString(), r.id, c.booked)
				return err
			})
			if _, err := r.e.s.Dispute(ctx, r.customer, r.id, "size_wrong", nil); err != nil {
				t.Fatal(err)
			}
			if _, err := r.e.s.ResolveDisputeWith(ctx, r.staff, r.id, "partial_refund", 30_000); code(err) != c.refused {
				t.Fatalf("settled in part: %v, want %q", err, c.refused)
			}
			refund := map[string]any{"kind": "refund_issued", "provider_ref": "re_1", "reference": "apr_" + tag, "amount": money(30_000), "partial": true}
			cents := 30_000
			if c.refused != "" {
				if _, err := r.e.s.ResolveDispute(ctx, r.staff, r.id, "refunded"); err != nil {
					t.Fatalf("a full refund is always possible: %v", err)
				}
				cents, refund["amount"], refund["partial"] = 100_000, money(100_000), false
			}
			refund["ledger"] = []map[string]any{{"account": "escrow", "amount": -cents}, {"account": "refund", "amount": cents}}
			r.outcome(t, refund)
			var note string
			r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
				return tx.QueryRow(ctx, `SELECT text FROM notification WHERE account_id = $1 ORDER BY created_at DESC, id LIMIT 1`, r.customer.AccountID).Scan(&note)
			})
			if strings.Contains(note, "Paystack") != c.feeNote {
				t.Fatalf("the refund note: %q, fee line %v", note, c.feeNote)
			}
		})
	}
}

// The provider's paid time is stored with the charge. A message without one, or with one that can't be read, books the payment all the same.
func TestAChargeKeepsTheProvidersPaidTime(t *testing.T) {
	r := heldOrder(t, "paidat", "shipped")
	sent := time.Now().Add(-time.Hour).UTC().Truncate(time.Second)
	for ref, c := range map[string]struct {
		paidAt any // "" leaves the field out; nil sends null
		want   *time.Time
	}{"apr_pa_given": {sent.Format(time.RFC3339), &sent}, "apr_pa_none": {"", nil}, "apr_pa_null": {nil, nil}, "apr_pa_bad": {"soon", nil}} {
		id := insertPaymentOrder(t, r.e, r.customer, r.designer, ref, "pending", "quoted")
		m := map[string]any{"outcome_id": uuid.NewString(), "kind": "charge_settled", "request_id": id, "reference": ref, "provider_ref": "tx_" + ref,
			"amount": money(1000), "fee": money(100), "ledger": []map[string]any{{"account": "escrow", "amount": 1000}, {"account": "customer_funds", "amount": -1000}}}
		if c.paidAt != "" {
			m["paid_at"] = c.paidAt
		}
		r.e.deliverAs(t, kafka.EventPaymentsOutcome, "pay-"+ref, m, r.e.s.OnPaymentOutcome)
		again := map[string]any{}
		for k, v := range m {
			again[k] = v
		}
		again["paid_at"] = sent.Add(time.Minute).Format(time.RFC3339)
		r.e.deliverAs(t, kafka.EventPaymentsOutcome, "pay-"+ref, again, r.e.s.OnPaymentOutcome) // a repeat never moves it
		var state string
		var got *time.Time
		r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			return tx.QueryRow(ctx, `SELECT state, paid_at FROM payment WHERE request_id = $1`, id).Scan(&state, &got)
		})
		if state != "held" || (got == nil) != (c.want == nil) || (got != nil && !got.Equal(*c.want)) {
			t.Errorf("%s: %s, paid at %v, want held, %v", ref, state, got, c.want)
		}
	}
}
