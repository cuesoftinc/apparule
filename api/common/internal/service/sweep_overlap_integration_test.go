package service_test

import (
	"context"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/sweep"
)

// unpaidDelivery is a delivered order whose payout failed 73 hours ago, so the Orders sweep retries it.
func unpaidDelivery(t *testing.T, tag string) heldRig {
	t.Helper()
	r := heldOrder(t, tag, "delivered")
	r.outcome(t, map[string]any{"kind": "payout_failed", "reason": "no_recipient"})
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE request SET terminal_at = now() - interval '73 hours' WHERE id = $1`, r.id)
		return err
	})
	r.transitions(t)
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		ids, err := repository.UnpaidDeliveries(ctx, tx, service.PayoutRetryAfter, service.PayoutRetries, service.PayoutBalanceRetryFor)
		if err != nil {
			return err
		}
		if len(ids) != 1 || ids[0] != r.id {
			t.Fatalf("the delivery is due for a payout retry: %v", ids)
		}
		return nil
	})
	return r
}

// Cloud Scheduler retries an hourly job whose answer is late, so a second Orders pass can start while the first is
// still working. The second pass must leave the work to the first: otherwise both ask commerce for the same payout.
func TestAnOrdersPassWhileAnotherRunsAsksForNoPayout(t *testing.T) {
	r := unpaidDelivery(t, "overlap1")
	ctx := context.Background()
	job := &sweep.Sweeper{DB: r.e.db, Services: r.e.s, Now: r.e.s.Now}

	// The first pass, still running, holds the sweep's lock on its own connection.
	first, err := pgx.ConnectConfig(ctx, r.e.db.Pool.Config().ConnConfig.Copy())
	if err != nil {
		t.Fatal(err)
	}
	defer first.Close(ctx)
	tx, err := first.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtext('apparule.sweep.orders'))`); err != nil {
		t.Fatal(err)
	}
	if err := job.Orders(ctx); err != nil {
		t.Fatal(err)
	}
	if sent := r.transitions(t); len(sent) != 0 {
		t.Fatalf("a pass that overlaps another asks for nothing: %+v", sent)
	}
	if err := tx.Rollback(ctx); err != nil {
		t.Fatal(err)
	}

	// Once the first pass is over, the next pass does the work, once.
	if err := job.Orders(ctx); err != nil {
		t.Fatal(err)
	}
	if sent := r.transitions(t); len(sent) != 1 {
		t.Fatalf("one payout retry after the lock is free: %+v", sent)
	}
	if err := job.Orders(ctx); err != nil {
		t.Fatal(err)
	}
	if sent := r.transitions(t); len(sent) != 0 {
		t.Fatalf("a pass right after asks again for nothing: %+v", sent)
	}
}

// Two asks for one payout are each answered under their own outcome id (Paystack pays once, by the shared transfer
// reference). Only the first books the escrow out and tells the designer; the second is kept for a person.
func TestASecondPayoutReleasedForOneOrderIsNotBookedTwice(t *testing.T) {
	r := heldOrder(t, "dup1", "delivered")
	// Each ask is its own transition, so each answer arrives under its own envelope.
	released := func(ask string) {
		r.outcomeTo(t, ask+"-"+r.id, map[string]any{"kind": "payout_released", "reference": "po_" + r.id, "provider_ref": "TRF_1",
			"amount": money(81_000), "fee": money(9_000),
			"ledger": []map[string]any{{"account": "escrow", "amount": -90_000}, {"account": "designer_payable", "amount": 81_000}, {"account": "platform_fee", "amount": 9_000}}})
	}
	released("retry-a")
	if got := r.escrowBalance(t); got != -90_000 {
		t.Fatalf("the first payout_released books the escrow out once: %d", got)
	}
	payable := func() (n int64) {
		r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			return tx.QueryRow(ctx, `SELECT coalesce(sum(amount), 0) FROM ledger_entry WHERE request_id = $1 AND account = 'designer_payable'`, r.id).Scan(&n)
		})
		return n
	}
	notes := func() int {
		return countWhere(t, r.e, `SELECT count(*) FROM notification WHERE kind = 'payout' AND payload_ref = $1`, r.id)
	}
	before := notes()

	released("retry-b")
	if got := r.escrowBalance(t); got != -90_000 {
		t.Fatalf("a second payout_released books nothing: escrow %d", got)
	}
	if got := payable(); got != 81_000 {
		t.Fatalf("the designer is owed the payout once: %d", got)
	}
	if got := notes(); got != before {
		t.Fatalf("the designer is told once: %d notes, was %d", got, before)
	}
	if n := countWhere(t, r.e, `SELECT count(*) FROM payment_outcome WHERE request_id = $1 AND kind = 'payout_released' AND attention = 'not_applied'`, r.id); n != 1 {
		t.Fatalf("the second outcome is kept for a person: %d", n)
	}
}

// A payout that failed (here refused at send, so nothing was booked) leaves the payment held. When the sweep retries it
// and commerce releases it, the release is booked normally: the not-held guard is only for a second release.
func TestAPayoutThatFailedThenIsRetriedAndReleasedIsBookedNormally(t *testing.T) {
	r := unpaidDelivery(t, "failthenok1")
	if got := r.paymentState(t); got != "held" {
		t.Fatalf("a failed payout leaves the payment held: %q", got)
	}
	ctx := context.Background()
	job := &sweep.Sweeper{DB: r.e.db, Services: r.e.s, Now: r.e.s.Now}
	if err := job.Orders(ctx); err != nil {
		t.Fatal(err)
	}
	if sent := r.transitions(t); len(sent) != 1 {
		t.Fatalf("the sweep asks for the payout again, once: %+v", sent)
	}
	if got := r.paymentState(t); got != "held" {
		t.Fatalf("still held when the answer arrives: %q", got)
	}
	notes := countWhere(t, r.e, `SELECT count(*) FROM notification WHERE kind = 'payout' AND payload_ref = $1`, r.id)
	r.outcomeTo(t, "retry-"+r.id, map[string]any{"kind": "payout_released", "reference": "po_" + r.id, "provider_ref": "TRF_1",
		"amount": money(81_000), "fee": money(9_000),
		"ledger": []map[string]any{{"account": "escrow", "amount": -90_000}, {"account": "designer_payable", "amount": 81_000}, {"account": "platform_fee", "amount": 9_000}}})
	if got := r.escrowBalance(t); got != -90_000 {
		t.Fatalf("the release books the escrow out: %d", got)
	}
	if got := r.paymentState(t); got != "released" {
		t.Fatalf("the payment is released: %q", got)
	}
	if n := countWhere(t, r.e, `SELECT count(*) FROM payment_outcome WHERE request_id = $1 AND attention = 'not_applied'`, r.id); n != 0 {
		t.Fatalf("nothing is set aside: %d", n)
	}
	if got := countWhere(t, r.e, `SELECT count(*) FROM notification WHERE kind = 'payout' AND payload_ref = $1`, r.id); got != notes+1 {
		t.Fatalf("the designer is told once: %d, was %d", got, notes)
	}
}
