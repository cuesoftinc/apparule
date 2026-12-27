package service_test

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// Payment held until delivery (R48): the charge sits in escrow from pay to
// delivery, a dispute freezes it, a settlement in part refunds some and
// releases the rest, and a payout that failed is sent again.

type heldRig struct {
	e                  *env
	designer, customer *service.Principal
	staff              *service.Principal
	id                 string
}

// heldOrder is a 100,000 payment held in escrow on an order in the given status.
func heldOrder(t *testing.T, tag, status string) heldRig {
	t.Helper()
	e := setup(t)
	ctx := context.Background()
	designer := e.signIn(t, "uid-"+tag+"-designer", tag+"-designer@example.com")
	if _, err := enableAdultDesigner(e.s, ctx, designer, "Held "+tag, ""); err != nil {
		t.Fatal(err)
	}
	designer = e.refresh(t, designer)
	customer := e.signIn(t, "uid-"+tag+"-customer", tag+"-customer@example.com")
	id := insertPaymentOrder(t, e, customer, designer, "apr_"+tag, "held", "paid")
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `UPDATE payment SET amount_cents = 100000, platform_fee_cents = 10000, provider_ref = 'tx_'||$2 WHERE request_id = $1`, id, tag); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE request SET quote_cents = 100000, status = $2, shipped_at = CASE WHEN $2 = 'shipped' THEN now() END WHERE id = $1`, id, status); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, `INSERT INTO order_event (request_id, kind, actor) VALUES ($1, 'paid', 'customer')`, id)
		return err
	})
	// Support is its own account: staff never decide a case they are part of (403 own_case).
	staff := e.signIn(t, "uid-"+tag+"-staff", tag+"-staff@example.com")
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET is_staff = true WHERE id = $1`, staff.AccountID)
		return err
	})
	staff = e.refresh(t, staff)
	return heldRig{e: e, designer: designer, customer: customer, staff: staff, id: id}
}

func (r heldRig) earnings(t *testing.T) (balance, pending, frozen int64) {
	t.Helper()
	earn, err := r.e.s.Earnings(context.Background(), r.designer)
	if err != nil {
		t.Fatal(err)
	}
	return earn.BalanceCents, earn.PendingCents, earn.FrozenCents
}

func (r heldRig) transitions(t *testing.T) []map[string]any {
	t.Helper()
	return r.e.outbox(t, kafka.EventOrdersTransition)
}

// outcome delivers commerce's answer to the order's first transition.
// Commerce answers a transition under that message's request_id, and one
// transition can answer with several outcomes (a partial refund, then the
// payout), so they share one envelope request_id.
func (r heldRig) outcome(t *testing.T, o map[string]any) {
	t.Helper()
	r.outcomeTo(t, "transition-"+r.id, o)
}

// outcomeTo delivers commerce's answer to a given transition (a payout retry
// is a new transition with its own request_id).
func (r heldRig) outcomeTo(t *testing.T, envelope string, o map[string]any) {
	t.Helper()
	o["outcome_id"] = uuid.NewString()
	o["request_id"] = r.id
	r.e.deliverAs(t, kafka.EventPaymentsOutcome, envelope, o, r.e.s.OnPaymentOutcome)
}

func (r heldRig) escrowBalance(t *testing.T) (n int64) {
	t.Helper()
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT coalesce(sum(amount), 0) FROM ledger_entry WHERE request_id = $1 AND account = 'escrow'`, r.id).Scan(&n)
	})
	return n
}

func money(n int64) map[string]any { return map[string]any{"amount": n, "currency": "NGN"} }

func TestHeldPaymentShowsAsPendingUntilTheShopperConfirmsThenReleases(t *testing.T) {
	r := heldOrder(t, "held1", "shipped")
	ctx := context.Background()
	if bal, pend, frozen := r.earnings(t); bal != 0 || pend != 90_000 || frozen != 0 {
		t.Fatalf("held: balance %d pending %d frozen %d", bal, pend, frozen)
	}
	order, err := r.e.s.Order(ctx, r.customer, r.id)
	if err != nil || order.Payment == nil || order.Payment.State != "held" || order.AutoReleaseAt == nil {
		t.Fatalf("shopper sees a held payment and when it releases: %v %+v", err, order)
	}
	if got := time.Until(*order.AutoReleaseAt); got < 13*24*time.Hour || got > 14*24*time.Hour+time.Minute {
		t.Fatalf("auto release is 14 days after shipping, got %s", got)
	}
	earn, _ := r.e.s.Earnings(ctx, r.designer)
	if earn.Transactions[0].Kind != "escrow_held" || earn.Transactions[0].ReleaseAt == nil {
		t.Fatalf("the designer's pending row names its release date: %+v", earn.Transactions)
	}
	if done, err := r.e.s.ConfirmDelivery(ctx, r.customer, r.id); err != nil || done.Status != "delivered" {
		t.Fatalf("confirm: %v %+v", err, done)
	}
	sent := r.transitions(t)
	if len(sent) != 1 || sent[0]["to"] != "delivered" || sent[0]["payment"] == nil {
		t.Fatalf("delivery asks commerce to release the held payment: %+v", sent)
	}
	if _, has := sent[0]["refund"]; has {
		t.Fatalf("a plain delivery refunds nothing: %+v", sent[0])
	}
	// Until commerce answers the money is still held.
	if bal, pend, _ := r.earnings(t); bal != 0 || pend != 90_000 {
		t.Fatalf("not released before the payout: balance %d pending %d", bal, pend)
	}
	r.outcome(t, map[string]any{"kind": "payout_released", "reference": "po_x", "provider_ref": "TRF_1", "amount": money(90_000), "fee": money(10_000),
		"ledger": []map[string]any{{"account": "escrow", "amount": -100_000}, {"account": "designer_payable", "amount": 90_000}, {"account": "platform_fee", "amount": 10_000}}})
	if bal, pend, _ := r.earnings(t); bal != 90_000 || pend != 0 {
		t.Fatalf("released: balance %d pending %d", bal, pend)
	}
	if r.escrowBalance(t) != -100_000 {
		t.Fatalf("the payout draws the held charge down")
	}
}

func TestADisputeFreezesTheHeldPaymentAndStopsTheAutoRelease(t *testing.T) {
	r := heldOrder(t, "freeze1", "shipped")
	ctx := context.Background()
	if _, err := r.e.s.Dispute(ctx, r.customer, r.id, "not_received", nil); err != nil {
		t.Fatal(err)
	}
	if bal, pend, frozen := r.earnings(t); bal != 0 || pend != 0 || frozen != 90_000 {
		t.Fatalf("frozen: balance %d pending %d frozen %d", bal, pend, frozen)
	}
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE request SET shipped_at = now() - interval '30 days' WHERE id = $1`, r.id)
		if err != nil {
			return err
		}
		due, err := repository.DueOrders(ctx, tx, "shipped", "shipped_at", service.AutoReleaseAfter)
		if err != nil {
			return err
		}
		for _, id := range due {
			if id == r.id {
				t.Errorf("a disputed order must never auto-release")
			}
		}
		return nil
	})
	if _, err := r.e.s.ConfirmDelivery(ctx, r.customer, r.id); code(err) != "under_dispute" {
		t.Fatalf("a frozen payment is not released by the shopper either: %v", err)
	}
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		if err := r.e.s.AutoConfirm(ctx, tx, r.id); err != nil {
			return err
		}
		var status string
		if err := tx.QueryRow(ctx, `SELECT status FROM request WHERE id = $1`, r.id).Scan(&status); err != nil || status != "disputed" {
			t.Errorf("the clock leaves a disputed order alone: %s %v", status, err)
		}
		return nil
	})
	for _, p := range []*service.Principal{r.customer, r.designer} {
		if _, err := r.e.s.ResolveDispute(ctx, p, r.id, "delivered"); code(err) != "forbidden" {
			t.Fatalf("only staff settle a dispute: %v", err)
		}
	}
	if sent := r.transitions(t); len(sent) != 1 || sent[0]["to"] != "disputed" {
		t.Fatalf("the dispute moves no money: %+v", sent)
	}
}

func TestAShippedOrderReleasesItselfAfterTheWindow(t *testing.T) {
	r := heldOrder(t, "auto1", "shipped")
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		due, err := repository.DueOrders(ctx, tx, "shipped", "shipped_at", service.AutoReleaseAfter)
		if err != nil || len(due) != 0 {
			t.Fatalf("a fresh shipment is not due: %v %v", due, err)
		}
		if _, err := tx.Exec(ctx, `UPDATE request SET shipped_at = now() - interval '14 days 1 minute' WHERE id = $1`, r.id); err != nil {
			return err
		}
		due, err = repository.DueOrders(ctx, tx, "shipped", "shipped_at", service.AutoReleaseAfter)
		if err != nil || len(due) != 1 || due[0] != r.id {
			t.Fatalf("a shipment 14 days old is due: %v %v", due, err)
		}
		return r.e.s.AutoConfirm(ctx, tx, r.id)
	})
	order, err := r.e.s.Order(context.Background(), r.customer, r.id)
	if err != nil || order.Status != "delivered" {
		t.Fatalf("auto release delivers: %v %+v", err, order)
	}
	sent := r.transitions(t)
	if len(sent) != 1 || sent[0]["to"] != "delivered" || sent[0]["actor"] != "system" {
		t.Fatalf("the clock asks commerce to release: %+v", sent)
	}
}

func TestADisputeSettledInPartRefundsTheShopperAndReleasesTheRest(t *testing.T) {
	r := heldOrder(t, "part1", "shipped")
	ctx := context.Background()
	if _, err := r.e.s.Dispute(ctx, r.designer, r.id, "size_wrong", nil); err != nil {
		t.Fatal(err)
	}
	r.transitions(t)
	for _, bad := range []int64{0, -5, 100_000, 120_000} {
		if _, err := r.e.s.ResolveDisputeWith(ctx, r.staff, r.id, "partial_refund", bad); code(err) != "validation_failed" {
			t.Fatalf("refund %d must be refused: %v", bad, err)
		}
	}
	if _, err := r.e.s.ResolveDisputeWith(ctx, r.staff, r.id, "delivered", 30_000); code(err) != "validation_failed" {
		t.Fatalf("an amount goes only with partial_refund: %v", err)
	}
	if _, err := r.e.s.ResolveDisputeWith(ctx, r.customer, r.id, "partial_refund", 30_000); code(err) != "forbidden" {
		t.Fatalf("staff only: %v", err)
	}
	// While frozen the designer's share is the whole 90,000.
	order, err := r.e.s.ResolveDisputeWith(ctx, r.staff, r.id, "partial_refund", 30_000)
	if err != nil || order.Status != "delivered" || order.RefundCents != 30_000 {
		t.Fatalf("settled: %v %+v", err, order)
	}
	sent := r.transitions(t)
	if len(sent) != 1 || sent[0]["to"] != "delivered" || sent[0]["actor"] != "moderator" {
		t.Fatalf("transition: %+v", sent)
	}
	refund, _ := json.Marshal(sent[0]["refund"])
	if string(refund) != `{"amount":30000,"currency":"NGN"}` {
		t.Fatalf("commerce is told what to give back: %s", refund)
	}
	// The designer's pending share is already what is left: 70,000 less 10%.
	if _, pend, frozen := r.earnings(t); pend != 63_000 || frozen != 0 {
		t.Fatalf("after the settlement: pending %d frozen %d", pend, frozen)
	}
	r.outcome(t, map[string]any{"kind": "refund_issued", "partial": true, "provider_ref": "re_1", "reference": "apr_part1", "amount": money(30_000),
		"ledger": []map[string]any{{"account": "escrow", "amount": -30_000}, {"account": "refund", "amount": 30_000}}})
	r.outcome(t, map[string]any{"kind": "payout_released", "reference": "po_x", "provider_ref": "TRF_2", "amount": money(63_000), "fee": money(7_000),
		"ledger": []map[string]any{{"account": "escrow", "amount": -70_000}, {"account": "designer_payable", "amount": 63_000}, {"account": "platform_fee", "amount": 7_000}}})
	var state string
	var refunded, fee int64
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT state, refunded_cents, platform_fee_cents FROM payment WHERE request_id = $1`, r.id).Scan(&state, &refunded, &fee)
	})
	if state != "released" || refunded != 30_000 || fee != 7_000 {
		t.Fatalf("payment: %s refunded %d fee %d", state, refunded, fee)
	}
	if r.escrowBalance(t) != -100_000 {
		t.Fatalf("the refund and the payout together draw the whole charge: %d", r.escrowBalance(t))
	}
	earn, _ := r.e.s.Earnings(ctx, r.designer)
	var refundRow bool
	for _, row := range earn.Transactions {
		refundRow = refundRow || (row.Kind == "refund" && row.AmountCents == -30_000)
	}
	if earn.BalanceCents != 63_000 || !refundRow {
		t.Fatalf("the designer's balance and a refund line: %+v", earn)
	}
	shopper, _ := r.e.s.Order(ctx, r.customer, r.id)
	if shopper.Payment.RefundedCents != 30_000 {
		t.Fatalf("the shopper sees what came back: %+v", shopper.Payment)
	}
}

func TestADisputeSettledForTheShopperRefundsTheWholeCharge(t *testing.T) {
	r := heldOrder(t, "full1", "in_progress")
	ctx := context.Background()
	if _, err := r.e.s.Dispute(ctx, r.customer, r.id, "not_as_described", nil); err != nil {
		t.Fatal(err)
	}
	r.transitions(t)
	if _, err := r.e.s.ResolveDispute(ctx, r.staff, r.id, "refunded"); err != nil {
		t.Fatal(err)
	}
	if sent := r.transitions(t); len(sent) != 1 || sent[0]["to"] != "refunded" {
		t.Fatalf("a full refund: %+v", sent)
	}
	r.outcome(t, map[string]any{"kind": "refund_issued", "provider_ref": "re_9", "reference": "apr_full1", "amount": money(100_000),
		"ledger": []map[string]any{{"account": "escrow", "amount": -100_000}, {"account": "refund", "amount": 100_000}}})
	if bal, pend, frozen := r.earnings(t); bal != 0 || pend != 0 || frozen != 0 {
		t.Fatalf("nothing is left for the designer: %d %d %d", bal, pend, frozen)
	}
	if r.escrowBalance(t) != -100_000 {
		t.Fatalf("escrow is emptied by the refund")
	}
	order, _ := r.e.s.Order(ctx, r.customer, r.id)
	if order.Payment.State != "refunded" {
		t.Fatalf("payment: %+v", order.Payment)
	}
}

func TestAnUnpaidDeliveryIsRetriedWithoutRefundingAgain(t *testing.T) {
	r := heldOrder(t, "retry1", "shipped")
	ctx := context.Background()
	if _, err := r.e.s.Dispute(ctx, r.customer, r.id, "size_wrong", nil); err != nil {
		t.Fatal(err)
	}
	if _, err := r.e.s.ResolveDisputeWith(ctx, r.staff, r.id, "partial_refund", 30_000); err != nil {
		t.Fatal(err)
	}
	r.transitions(t)
	due := func() []string {
		var ids []string
		r.e.system(t, func(ctx context.Context, tx pgx.Tx) (err error) {
			ids, err = repository.UnpaidDeliveries(ctx, tx, service.PayoutRetryAfter, service.PayoutRetries, service.PayoutBalanceRetryFor)
			return err
		})
		return ids
	}
	if len(due()) != 0 {
		t.Fatalf("a delivery just made is not retried yet")
	}
	// The refund went out and the payout failed: a retry carries what is already refunded.
	r.outcome(t, map[string]any{"kind": "refund_issued", "partial": true, "provider_ref": "re_1", "reference": "apr_retry1", "amount": money(30_000),
		"ledger": []map[string]any{{"account": "escrow", "amount": -30_000}, {"account": "refund", "amount": 30_000}}})
	r.outcome(t, map[string]any{"kind": "payout_failed", "reason": "no_recipient"})
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE request SET terminal_at = now() - interval '73 hours' WHERE id = $1`, r.id)
		return err
	})
	if got := due(); len(got) != 1 || got[0] != r.id {
		t.Fatalf("due for a retry: %v", got)
	}
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error { return r.e.s.RetryPayout(ctx, tx, r.id) })
	sent := r.transitions(t)
	if len(sent) != 1 || sent[0]["to"] != "delivered" || sent[0]["actor"] != "system" {
		t.Fatalf("the retry: %+v", sent)
	}
	raw, _ := json.Marshal(sent[0])
	if !strings.Contains(string(raw), `"refunded":{"amount":30000`) || !strings.Contains(string(raw), `"refund":{"amount":30000`) {
		t.Fatalf("the retry names what was already refunded so commerce refunds nothing twice: %s", raw)
	}
	if len(due()) != 0 {
		t.Fatalf("one retry per wait")
	}
	// An order already released is never retried. The retry is its own transition.
	r.outcomeTo(t, "retry-"+r.id, map[string]any{"kind": "payout_released", "reference": "po_x", "provider_ref": "TRF_3", "amount": money(63_000), "fee": money(7_000),
		"ledger": []map[string]any{{"account": "escrow", "amount": -70_000}, {"account": "designer_payable", "amount": 63_000}, {"account": "platform_fee", "amount": 7_000}}})
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE order_event SET created_at = now() - interval '2 days' WHERE request_id = $1`, r.id)
		if err != nil {
			return err
		}
		return r.e.s.RetryPayout(ctx, tx, r.id)
	})
	if sent := r.transitions(t); len(sent) != 0 {
		t.Fatalf("a released payment is not retried: %+v", sent)
	}
}

// Card money can take days to become available at Stripe. The payout is asked for again past the usual five tries, staff
// are told once when it lasts, and they may then resend it.
func TestAPayoutWaitingForAvailableMoneyIsRetriedAndToldOnceWhenItLasts(t *testing.T) {
	r := heldOrder(t, "balance1", "delivered")
	refused := func() {
		r.e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "request_id": r.id, "kind": "payout_failed",
			"reason": "balance_insufficient"}, r.e.s.OnPaymentOutcome)
	}
	due := func(deliveredAgo string) (n int) {
		r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			if _, err := tx.Exec(ctx, `UPDATE request SET terminal_at = now() - $2::interval WHERE id = $1`, r.id, deliveredAgo); err != nil {
				return err
			}
			ids, err := repository.UnpaidDeliveries(ctx, tx, service.PayoutRetryAfter, service.PayoutRetries, service.PayoutBalanceRetryFor)
			for _, id := range ids {
				if id == r.id {
					n++
				}
			}
			return err
		})
		return n
	}
	if due("1 hour") != 0 {
		t.Fatal("a delivery just made is not retried yet")
	}
	refused()
	if r.openItems(t) != 0 || r.payoutRow(t) == "failed" {
		t.Fatalf("a payout that only waits is nobody's work yet: %d items, payout %q", r.openItems(t), r.payoutRow(t))
	}
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO order_event (request_id, kind, actor, created_at)
			SELECT $1, 'payout_retry', 'system', now() - interval '7 hours' * n FROM generate_series(1, 5) n`, r.id)
		return err
	})
	if due("4 days") != 1 {
		t.Fatal("still retried after five tries")
	}
	refused()
	refused()
	if r.openItems(t) != 1 || r.payoutRow(t) != "failed" {
		t.Fatalf("staff are told once: %d items, payout %q", r.openItems(t), r.payoutRow(t))
	}
	if !repository.IsDefinitiveFailure("balance_insufficient") {
		t.Fatal("no money left, so staff may resend it")
	}
	if due("15 days") != 0 {
		t.Fatal("the retries end")
	}
	r.e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "request_id": r.id, "kind": "payout_failed",
		"reason": "provider_error"}, r.e.s.OnPaymentOutcome)
	if due("4 days") != 1 {
		t.Fatal("an outage on the way does not end the wait")
	}
	// Staff who close the item have settled it by hand: paying it again would pay the designer twice.
	r.outcome(t, map[string]any{"kind": "mismatch", "reason": "transfer_failed"}) // reconciliation's own item for a dead transfer
	var items []model.StaffMoneyOutcome
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) (err error) {
		items, err = repository.UnresolvedMoney(ctx, tx, 0, 100)
		return err
	})
	for _, m := range items {
		if m.OrderID != nil && *m.OrderID == r.id {
			if _, err := r.e.s.ResolveMoney(context.Background(), r.staff, m.ID, service.ResolveMoneyInput{Note: "paid by bank transfer"}); err != nil {
				t.Fatal(err)
			}
			break
		}
	}
	if r.openItems(t) != 0 {
		t.Fatalf("closing one closes the order's others, which could still be resent: %d open", r.openItems(t))
	}
	if due("4 days") != 0 {
		t.Fatal("a payout staff settled by hand is not asked for again")
	}
	// Nor by the other ways to ask: a payout account verified again and a card dispute won publish the same request.
	r.transitions(t)
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error { return r.e.s.RetryPayout(ctx, tx, r.id) })
	if sent := r.transitions(t); len(sent) != 0 {
		t.Fatalf("nor by any other way: %+v", sent)
	}
}

// Staff may resend a payout Stripe had no money for, but not while the sweep's own request for it is unanswered: both
// would pay. Once it is paid, nothing is left on the staff list.
func TestAPayoutWaitingForMoneyIsResentOnlyWhenNoRequestIsOpen(t *testing.T) {
	r := heldOrder(t, "balance2", "delivered")
	r.paystackTransfers(t, "")
	// refused answers the newest request for the payout, as commerce does, by its event.
	refused := func(reason string) string {
		id := uuid.NewString()
		r.e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": id, "request_id": r.id, "transition_id": r.lastAsk(t), "kind": "payout_failed",
			"reason": reason}, r.e.s.OnPaymentOutcome)
		return id
	}
	item := refused("provider_error")
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error { return r.e.s.RetryPayout(ctx, tx, r.id) })
	refused("balance_insufficient") // the later, clear answer makes it safe to resend
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error { return r.e.s.RetryPayout(ctx, tx, r.id) })
	if _, err := r.e.s.ResendPayout(context.Background(), r.staff, item); code(err) != "payout_ask_pending" {
		t.Fatalf("not beside an unanswered request: %v", err)
	}
	if _, err := r.e.s.ResolveMoney(context.Background(), r.staff, item, service.ResolveMoneyInput{Note: "paid by hand"}); code(err) != "payout_ask_pending" || r.openItems(t) != 1 {
		t.Fatalf("nor settled by hand beside one: %v, %d open items", err, r.openItems(t))
	}
	refused("balance_insufficient")
	res, err := r.e.s.ResendPayout(context.Background(), r.staff, item)
	if err != nil {
		t.Fatal(err)
	}
	refused("provider_error")
	// The resend closed the older items; it does not count as settling the payout by hand.
	r.transitions(t)
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error { return r.e.s.RetryPayout(ctx, tx, r.id) })
	if sent := r.transitions(t); len(sent) != 1 {
		t.Fatalf("a resent payout is still retried: %+v", sent)
	}
	r.sendPayoutAs(t, res.Reference, "success")
	if r.openItems(t) != 0 || r.payoutRow(t) != "paid" {
		t.Fatalf("paid, so nobody is asked to pay it: %d items, payout %q", r.openItems(t), r.payoutRow(t))
	}
}

// Commerce can be handed one request twice. A refund refused the first time and made the second is booked, and leaves
// no item that would have staff refund it again.
func TestARefundThatGoesThroughOnARedeliveryIsBooked(t *testing.T) {
	r := heldOrder(t, "redeliver1", "refunded")
	transition := uuid.NewString()
	r.outcomeTo(t, transition, map[string]any{"kind": "refund_failed", "transition_id": transition, "reason": "provider_refused"})
	issued := map[string]any{"kind": "refund_issued", "transition_id": transition, "provider_ref": "re_1", "reference": "apr_x", "amount": money(100_000),
		"ledger": []map[string]any{{"account": "escrow", "amount": -100_000}, {"account": "refund", "amount": 100_000}}}
	r.outcomeTo(t, transition, issued)
	if r.paymentState(t) != "refunded" || r.escrowBalance(t) != -100_000 || r.openItems(t) != 0 {
		t.Fatalf("booked once: payment %q, escrow %d, %d open items", r.paymentState(t), r.escrowBalance(t), r.openItems(t))
	}
}

// A part refund refused once is made by a later retry. The first request, delivered again after that, finds the same
// refund at the provider and must not book it a second time.
func TestARedeliveryDoesNotBookALaterRetrysRefundAgain(t *testing.T) {
	r := heldOrder(t, "redeliver2", "delivered")
	first, retry := uuid.NewString(), uuid.NewString()
	issued := func(transition string) map[string]any {
		return map[string]any{"kind": "refund_issued", "partial": true, "transition_id": transition, "provider_ref": "re_1", "reference": "apr_x", "amount": money(30_000),
			"ledger": []map[string]any{{"account": "escrow", "amount": -30_000}, {"account": "refund", "amount": 30_000}}}
	}
	r.outcomeTo(t, first, map[string]any{"kind": "refund_failed", "transition_id": first, "reason": "provider_refused"})
	r.outcomeTo(t, retry, issued(retry))
	r.outcomeTo(t, first, issued(first))
	third := uuid.NewString()
	r.outcomeTo(t, third, issued(third)) // nor by a request answered for the first time
	if r.escrowBalance(t) != -30_000 {
		t.Fatalf("one refund is booked once: escrow %d", r.escrowBalance(t))
	}
}

func TestSupportListsTheDisputedOrdersWithTheHeldPayment(t *testing.T) {
	r := heldOrder(t, "list1", "shipped")
	ctx := context.Background()
	if _, err := r.e.s.Disputes(ctx, r.customer, service.Paging{Limit: 10}); code(err) != "forbidden" {
		t.Fatalf("staff only: %v", err)
	}
	empty, err := r.e.s.Disputes(ctx, r.staff, service.Paging{Limit: 10})
	if err != nil || strings.Contains(toJSON(empty), r.id) {
		t.Fatalf("an order not in dispute is not listed: %v %s", err, toJSON(empty))
	}
	if _, err := r.e.s.Dispute(ctx, r.customer, r.id, "not_received", ptr("Never arrived")); err != nil {
		t.Fatal(err)
	}
	got, err := r.e.s.Disputes(ctx, r.staff, service.Paging{Limit: 10})
	raw := toJSON(got)
	for _, want := range []string{r.id, `"reason":"not_received"`, `"detail":"Never arrived"`, `"disputed_by":"customer"`, `"amount_cents":100000`, `"fee_cents":10000`, `"payment_state":"held"`} {
		if err != nil || !strings.Contains(raw, want) {
			t.Fatalf("%s missing from %v %s", want, err, raw)
		}
	}
	if _, err := r.e.s.ResolveDispute(ctx, r.staff, r.id, "delivered"); err != nil {
		t.Fatal(err)
	}
	after, _ := r.e.s.Disputes(ctx, r.staff, service.Paging{Limit: 10})
	if strings.Contains(toJSON(after), r.id) {
		t.Fatalf("a settled dispute leaves the list")
	}
}

func ptr(s string) *string { return &s }

// The auto-release clock starts at a tracked delivery when there is one and at
// shipping otherwise; the order's own release date follows the same start.
func TestTheReleaseClockStartsAtATrackedDeliveryElseAtShipping(t *testing.T) {
	r := heldOrder(t, "clock1", "shipped")
	ctx := context.Background()
	due := func() bool {
		var found bool
		r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			ids, err := repository.DueOrders(ctx, tx, "shipped", "release_clock", service.AutoReleaseAfter)
			for _, id := range ids {
				found = found || id == r.id
			}
			return err
		})
		return found
	}
	// Shipped 20 days ago and nothing tracked: due, from shipping.
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE request SET shipped_at = now() - interval '20 days' WHERE id = $1`, r.id)
		return err
	})
	if !due() {
		t.Fatal("with no tracked delivery the clock runs from shipping")
	}
	// The carrier delivered it yesterday: the clock restarts there.
	yesterday := time.Now().Add(-24 * time.Hour)
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error { return r.e.s.OnCarrierDelivered(ctx, tx, r.id, yesterday) })
	if due() {
		t.Fatal("a tracked delivery yesterday starts the 14 days then")
	}
	order, err := r.e.s.Order(ctx, r.customer, r.id)
	want := yesterday.Add(service.AutoReleaseAfter)
	if err != nil || order.AutoReleaseAt == nil || order.AutoReleaseAt.Sub(want).Abs() > time.Second {
		t.Fatalf("the release date follows the tracked delivery: %v %v want %v", err, order.AutoReleaseAt, want)
	}
	if _, pend, _ := r.earnings(t); pend != 90_000 {
		t.Fatalf("pending: %d", pend)
	}
	earn, _ := r.e.s.Earnings(ctx, r.designer)
	if earn.Transactions[0].ReleaseAt == nil || earn.Transactions[0].ReleaseAt.Sub(want).Abs() > time.Second {
		t.Fatalf("the designer's row follows it too: %+v", earn.Transactions[0])
	}
	// A tracked delivery 15 days ago makes it due; a later report never moves it earlier.
	old := time.Now().Add(-15 * 24 * time.Hour)
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error { return r.e.s.OnCarrierDelivered(ctx, tx, r.id, old) })
	if !due() {
		t.Fatal("a tracked delivery 15 days ago is due")
	}
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return r.e.s.OnCarrierDelivered(ctx, tx, r.id, time.Now())
	})
	if !due() {
		t.Fatal("a later report must not move the clock back")
	}
}

// A transfer Paystack accepted but has not finished (pending, received, or otp: the account asks for a code no one
// enters) is not a paid payout. The ledger moves once, when the transfer is accepted; the payout is paid only when
// transfer.success confirms it, and a transfer waiting for an OTP is raised for a human at once.

func (r heldRig) payoutRow(t *testing.T) (state string) {
	t.Helper()
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		var err error
		state, err = repository.PayoutState(ctx, tx, r.id)
		return err
	})
	return state
}

func (r heldRig) ledgerLines(t *testing.T) (n int) {
	t.Helper()
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM ledger_entry WHERE request_id = $1`, r.id).Scan(&n)
	})
	return n
}

func (r heldRig) sendPayout(t *testing.T, status string) string {
	t.Helper()
	id := uuid.NewString()
	o := map[string]any{"outcome_id": id, "request_id": r.id, "kind": "payout_released", "reference": "po_x", "provider_ref": "TRF_1",
		"amount": money(90_000), "fee": money(10_000),
		"ledger": []map[string]any{{"account": "escrow", "amount": -100_000}, {"account": "designer_payable", "amount": 90_000}, {"account": "platform_fee", "amount": 10_000}}}
	if status != "" {
		o["transfer_status"] = status
	}
	r.e.deliver(t, kafka.EventPaymentsOutcome, o, r.e.s.OnPaymentOutcome)
	return id
}

func (r heldRig) confirm(t *testing.T) {
	t.Helper()
	r.e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "request_id": r.id, "kind": "payout_confirmed",
		"provider_event_id": uuid.NewString(), "reference": "po_x", "provider_ref": "TRF_1"}, r.e.s.OnPaymentOutcome)
}

func (r heldRig) transferFlags(t *testing.T) (reasons []string) {
	t.Helper()
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		list, err := repository.UnresolvedMoney(ctx, tx, 0, 50)
		for _, m := range list {
			if m.OrderID != nil && *m.OrderID == r.id && m.Attention != nil {
				reasons = append(reasons, *m.Attention+":"+deref(m.Reason))
			}
		}
		return err
	})
	return reasons
}

func deref(s *string) string {
	if s == nil {
		return ""
	}
	return *s
}

func TestATransferWaitingForAnOTPIsPendingAndRaisedAtOnce(t *testing.T) {
	r := heldOrder(t, "otp1", "delivered")
	r.sendPayout(t, "otp")
	if st := r.payoutRow(t); st != "pending" {
		t.Fatalf("a transfer at otp is not paid: payout is %q", st)
	}
	if bal, pend, _ := r.earnings(t); bal != 0 || pend != 90_000 {
		t.Fatalf("a payout in transit is pending, not balance: balance %d pending %d", bal, pend)
	}
	if got := r.transferFlags(t); len(got) != 1 || got[0] != "transfer_pending:transfer_otp_required" {
		t.Fatalf("the otp transfer is raised for a human with its reason: %v", got)
	}
	lines := r.ledgerLines(t)
	r.confirm(t)
	if st := r.payoutRow(t); st != "paid" {
		t.Fatalf("transfer.success pays it: %q", st)
	}
	if bal, pend, _ := r.earnings(t); bal != 90_000 || pend != 0 {
		t.Fatalf("paid joins the balance: balance %d pending %d", bal, pend)
	}
	if r.ledgerLines(t) != lines || r.escrowBalance(t) != -100_000 {
		t.Fatalf("confirming appends nothing to the ledger")
	}
	if got := r.transferFlags(t); len(got) != 0 {
		t.Fatalf("the item closes when the transfer finishes: %v", got)
	}
	r.confirm(t) // a redelivery or a second event is harmless
	if r.ledgerLines(t) != lines || r.payoutRow(t) != "paid" {
		t.Fatalf("a second confirmation changes nothing")
	}
}

func TestAnAcceptedTransferIsSentAndInTheBalanceWhileAnOTPOneIsNot(t *testing.T) {
	entry := func(r heldRig) (state string) {
		earn, err := r.e.s.Earnings(context.Background(), r.designer)
		if err != nil {
			t.Fatal(err)
		}
		for _, e := range earn.Transactions {
			if e.Kind == "payout" {
				state = e.State
			}
		}
		return state
	}
	sent := heldOrder(t, "sent1", "delivered")
	sent.sendPayout(t, "pending")
	if bal, pend, _ := sent.earnings(t); bal != 90_000 || pend != 0 || entry(sent) != "sent" {
		t.Fatalf("an accepted transfer lands the next working day: balance %d pending %d state %q", bal, pend, entry(sent))
	}
	held := heldOrder(t, "sent2", "delivered")
	held.sendPayout(t, "otp")
	if bal, pend, _ := held.earnings(t); bal != 0 || pend != 90_000 || entry(held) != "pending" {
		t.Fatalf("a transfer held for an OTP is not sent: balance %d pending %d state %q", bal, pend, entry(held))
	}
	held.confirm(t)
	if bal, _, _ := held.earnings(t); bal != 90_000 || entry(held) != "" {
		t.Fatalf("paid is plain: %d %q", bal, entry(held))
	}
}

func TestAPendingTransferIsFlaggedOnlyAfterTheWaitAndASuccessStaysPaid(t *testing.T) {
	r := heldOrder(t, "pend1", "delivered")
	r.sendPayout(t, "pending")
	if r.payoutRow(t) != "pending" || len(r.transferFlags(t)) != 0 {
		t.Fatalf("a pending transfer is pending and quiet at first: %q %v", r.payoutRow(t), r.transferFlags(t))
	}
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		n, err := r.e.s.FlagStalePayouts(ctx, tx)
		if n != 0 {
			t.Fatalf("not stale yet: %d", n)
		}
		// Live payouts land the next working day: a weekend later is still normal.
		if _, err := tx.Exec(ctx, `UPDATE payout SET updated_at = now() - interval '71 hours' WHERE request_id = $1`, r.id); err != nil {
			return err
		}
		if n, err = r.e.s.FlagStalePayouts(ctx, tx); err != nil || n != 0 {
			t.Fatalf("pending for 71 hours is not stale: %d %v", n, err)
		}
		if _, err := tx.Exec(ctx, `UPDATE payout SET updated_at = now() - interval '73 hours' WHERE request_id = $1`, r.id); err != nil {
			return err
		}
		if n, err = r.e.s.FlagStalePayouts(ctx, tx); n != 1 {
			t.Fatalf("a payout pending past the wait is flagged once: %d", n)
		}
		if n, _ = r.e.s.FlagStalePayouts(ctx, tx); n != 0 {
			t.Fatalf("and only once: %d", n)
		}
		return err
	})
	if got := r.transferFlags(t); len(got) != 1 || got[0] != "transfer_pending:transfer_pending_timeout" {
		t.Fatalf("flagged with its reason: %v", got)
	}
}

func TestATransferThatSucceedsBeforeTheSendOutcomeLandsIsNotLost(t *testing.T) {
	r := heldOrder(t, "race1", "delivered")
	raw, _ := json.Marshal(map[string]any{"outcome_id": uuid.NewString(), "request_id": r.id, "kind": "payout_confirmed",
		"provider_event_id": uuid.NewString(), "reference": "po_x", "provider_ref": "TRF_1"})
	if err := r.e.s.OnPaymentOutcome(context.Background(), raw); err == nil {
		t.Fatalf("a confirmation with no payout yet is retried, not dropped")
	}
	r.sendPayout(t, "pending")
	r.confirm(t)
	if r.payoutRow(t) != "paid" {
		t.Fatalf("paid once both have landed")
	}
	// The other order: success first, then a late send outcome that says pending must not undo it.
	late := heldOrder(t, "race2", "delivered")
	late.sendPayout(t, "success")
	late.confirm(t)
	if late.payoutRow(t) != "paid" {
		t.Fatalf("a transfer that finished at once is paid")
	}
}

func TestAPayoutWithNoTransferStatusIsStillPaid(t *testing.T) {
	// A Stripe transfer is final when made, and a commerce older than transfer_status sends none.
	r := heldOrder(t, "stripe1", "delivered")
	r.sendPayout(t, "")
	if r.payoutRow(t) != "paid" {
		t.Fatalf("no transfer status means final")
	}
	if bal, _, _ := r.earnings(t); bal != 90_000 {
		t.Fatalf("balance %d", bal)
	}
}

func TestATransferThatDiedAtTheProviderFailsThePayoutAndLeavesTheQueue(t *testing.T) {
	// Seen on staging: a transfer held for an OTP no one entered turns `abandoned` and never pays. Reconciliation
	// reports it as transfer_failed; the payout fails as the transfer.failed webhook leaves it.
	r := heldOrder(t, "dead1", "delivered")
	r.sendPayout(t, "otp")
	r.e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "request_id": r.id, "kind": "mismatch",
		"reference": "po_x", "amount": money(90_000), "reason": "transfer_failed"}, r.e.s.OnPaymentOutcome)
	if st := r.payoutRow(t); st != "failed" {
		t.Fatalf("a dead transfer fails the payout, it does not read Processing for ever: %q", st)
	}
	earn, err := r.e.s.Earnings(context.Background(), r.designer)
	if err != nil || earn.BalanceCents != 0 || earn.PendingCents != 0 {
		t.Fatalf("no money left: %+v %v", earn, err)
	}
	for _, e := range earn.Transactions {
		if e.Kind == "payout" && (e.State != "failed" || e.AmountCents != 90_000) {
			t.Fatalf("the payout entry says failed and keeps its amount: %+v", e)
		}
	}
	got := r.transferFlags(t)
	if len(got) != 0 {
		t.Fatalf("the otp flag closes: the mismatch is the item now: %v", got)
	}
	var open int
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		list, err := repository.UnresolvedMoney(ctx, tx, 0, 50)
		for _, m := range list {
			if m.OrderID != nil && *m.OrderID == r.id && m.Kind == "mismatch" && deref(m.Reason) == "transfer_failed" {
				open++
			}
		}
		return err
	})
	if open != 1 {
		t.Fatalf("staff see the transfer_failed mismatch: %d", open)
	}
}

func (r heldRig) staleFailure(t *testing.T, reference string) {
	t.Helper()
	r.e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "request_id": r.id, "kind": "mismatch",
		"reference": reference, "amount": money(90_000), "reason": "transfer_failed"}, r.e.s.OnPaymentOutcome)
}

func TestAStaleFailureNeverUndoesAConfirmedPayout(t *testing.T) {
	// A payout paid by the transfer.success webhook, then a reconcile result that was computed before it said the
	// transfer was dead: the payout stays paid and the staff flag is left as it was. With a resend button an undone
	// payout would be paid twice.
	r := heldOrder(t, "stale1", "delivered")
	r.sendPayout(t, "otp")
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE payout SET state = 'paid', transfer_status = 'success' WHERE request_id = $1`, r.id)
		return err
	})
	r.staleFailure(t, "po_x")
	if r.payoutRow(t) != "paid" {
		t.Fatalf("a confirmed payout is final: %q", r.payoutRow(t))
	}
	if got := r.transferFlags(t); len(got) != 1 {
		t.Fatalf("the flag is not closed by a result that changed nothing: %v", got)
	}
	// The transfer.failed webhook is held to the same rule, and keeps the amount.
	r.e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "request_id": r.id, "kind": "payout_failed",
		"reference": "po_x", "reason": "provider_error"}, r.e.s.OnPaymentOutcome)
	if bal, _, _ := r.earnings(t); r.payoutRow(t) != "paid" || bal != 90_000 {
		t.Fatalf("a late transfer.failed does not undo a confirmed payout: %q %d", r.payoutRow(t), bal)
	}
}

func TestAResultForAnotherAttemptTouchesNothing(t *testing.T) {
	r := heldOrder(t, "attempt1", "delivered")
	r.sendPayout(t, "pending") // reference po_x
	r.staleFailure(t, "po_x_1")
	r.e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "request_id": r.id, "kind": "payout_confirmed",
		"provider_event_id": uuid.NewString(), "reference": "po_x_1", "provider_ref": "TRF_9"}, r.e.s.OnPaymentOutcome)
	if r.payoutRow(t) != "pending" {
		t.Fatalf("a result naming another attempt changes nothing: %q", r.payoutRow(t))
	}
	r.staleFailure(t, "po_x")
	if r.payoutRow(t) != "failed" {
		t.Fatalf("a result naming this attempt does: %q", r.payoutRow(t))
	}
}

func TestAPayoutBookedPaidBeforeConfirmationsExistCanStillBeFailedByReconcile(t *testing.T) {
	// Rows written before payouts recorded their transfer status (APR-1597 on staging) are paid with no status and no
	// reference: the first attempt, po_<request id hex>.
	r := heldOrder(t, "legacy1", "delivered")
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO payout (request_id, designer_id, amount_cents, currency, state)
			SELECT id, designer_id, 90000, 'NGN', 'paid' FROM request WHERE id = $1`, r.id)
		return err
	})
	r.staleFailure(t, "po_"+strings.ReplaceAll(r.id, "-", ""))
	if r.payoutRow(t) != "failed" {
		t.Fatalf("an unconfirmed legacy payout fails on a dead transfer: %q", r.payoutRow(t))
	}
}

func (r heldRig) account(t *testing.T, account string) (n int64) {
	t.Helper()
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT coalesce(sum(amount), 0) FROM ledger_entry WHERE request_id = $1 AND account = $2`, r.id, account).Scan(&n)
	})
	return n
}

func (r heldRig) paymentState(t *testing.T) (state string) {
	t.Helper()
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT state FROM payment WHERE request_id = $1`, r.id).Scan(&state)
	})
	return state
}

// lastAsk is the event of the newest retry or resend of the payout, which commerce's answer names; any id when there is none.
func (r heldRig) lastAsk(t *testing.T) string {
	t.Helper()
	asked := uuid.NewString()
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		err := tx.QueryRow(ctx, `SELECT id::text FROM order_event WHERE request_id = $1 AND kind IN ('payout_retry', 'payout_resend')
			ORDER BY created_at DESC LIMIT 1`, r.id).Scan(&asked)
		if err == pgx.ErrNoRows {
			return nil
		}
		return err
	})
	return asked
}

func (r heldRig) sendPayoutAs(t *testing.T, reference, status string) {
	t.Helper()
	r.e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "request_id": r.id, "transition_id": r.lastAsk(t), "kind": "payout_released",
		"reference": reference, "provider_ref": "TRF_" + reference, "amount": money(90_000), "fee": money(10_000), "transfer_status": status,
		"ledger": []map[string]any{{"account": "escrow", "amount": -100_000}, {"account": "designer_payable", "amount": 90_000}, {"account": "platform_fee", "amount": 10_000}}},
		r.e.s.OnPaymentOutcome)
}

// failedPayout books a payout whose transfer then died, and returns the id of the staff item that says so.
func (r heldRig) failedPayout(t *testing.T) string {
	t.Helper()
	r.sendPayout(t, "otp")
	item := uuid.NewString()
	r.e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": item, "request_id": r.id, "kind": "mismatch",
		"reference": "po_x", "amount": money(90_000), "reason": "transfer_failed"}, r.e.s.OnPaymentOutcome)
	return item
}

// paystackTransfers stands in for Paystack's transfer lookup: the status every reference answers with, "" for not found,
// "error" for a failing provider.
func (r heldRig) paystackTransfers(t *testing.T, status string) {
	t.Helper()
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
		if !strings.HasPrefix(req.URL.Path, "/transfer/verify/") {
			http.NotFound(w, req)
			return
		}
		switch status {
		case "":
			w.WriteHeader(http.StatusNotFound)
			_, _ = w.Write([]byte(`{"status":false,"message":"Transfer not found"}`))
		case "error":
			w.WriteHeader(http.StatusBadGateway)
		default:
			_, _ = w.Write([]byte(`{"status":true,"data":{"status":"` + status + `","transfer_code":"TRF_x"}}`))
		}
	}))
	t.Cleanup(srv.Close)
	r.e.s.PaystackBaseURL = srv.URL
	r.e.s.PaystackHTTPClient = srv.Client()
}

func TestResendingAFailedPayoutNetsTheLedgerToExactlyOnePayout(t *testing.T) {
	r := heldOrder(t, "resend1", "delivered")
	r.paystackTransfers(t, "abandoned")
	item := r.failedPayout(t)
	if r.payoutRow(t) != "failed" || r.account(t, "designer_payable") != 90_000 || r.paymentState(t) != "released" {
		t.Fatalf("the failed attempt is booked: %q %d %q", r.payoutRow(t), r.account(t, "designer_payable"), r.paymentState(t))
	}
	if _, err := r.e.s.ResendPayout(context.Background(), r.designer, item); err == nil {
		t.Fatalf("only staff resend a payout")
	}
	before := r.ledgerLines(t)
	res, err := r.e.s.ResendPayout(context.Background(), r.staff, item)
	if err != nil || res.Attempt != 1 || !strings.HasSuffix(res.Reference, "_1") {
		t.Fatalf("staff resend it as attempt 1 under a new reference: %+v %v", res, err)
	}
	// The failed attempt is reversed by new entries; nothing is rewritten.
	if r.ledgerLines(t) != before+3 {
		t.Fatalf("append-only: %d lines became %d", before, r.ledgerLines(t))
	}
	if r.account(t, "escrow") != 0 || r.account(t, "designer_payable") != 0 || r.account(t, "platform_fee") != 0 || r.paymentState(t) != "held" {
		t.Fatalf("reversed, and back to held: escrow %d payable %d fee %d state %q", r.account(t, "escrow"), r.account(t, "designer_payable"),
			r.account(t, "platform_fee"), r.paymentState(t))
	}
	if r.payoutRow(t) != "pending" {
		t.Fatalf("the payout is on its next attempt: %q", r.payoutRow(t))
	}
	// Commerce is asked to pay again, naming the attempt.
	sent := r.transitions(t)
	if len(sent) != 1 || sent[0]["payout_attempt"] != float64(1) || sent[0]["to"] != "delivered" {
		t.Fatalf("one request to pay again, naming attempt 1: %+v", sent)
	}
	if got := r.openItems(t); got != 0 {
		t.Fatalf("the dead attempt's queue items close: %d", got)
	}
	// A double click does nothing: no second reversal, no second request.
	if _, err := r.e.s.ResendPayout(context.Background(), r.staff, item); code(err) != "payout_not_failed" {
		t.Fatalf("a second click is refused: %v", err)
	}
	if r.ledgerLines(t) != before+3 || len(r.transitions(t)) != 0 {
		t.Fatalf("a second click moves nothing")
	}
	// The resent transfer books the payout once: the ledger nets to exactly one payout.
	r.sendPayoutAs(t, res.Reference, "pending")
	if r.account(t, "escrow") != -100_000 || r.account(t, "designer_payable") != 90_000 || r.account(t, "platform_fee") != 10_000 || r.paymentState(t) != "released" {
		t.Fatalf("exactly one payout after fail then resend: escrow %d payable %d fee %d state %q", r.account(t, "escrow"),
			r.account(t, "designer_payable"), r.account(t, "platform_fee"), r.paymentState(t))
	}
	// A late result for the dead attempt cannot touch the new one; the new one's own success pays it.
	r.e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "request_id": r.id, "kind": "payout_confirmed",
		"provider_event_id": uuid.NewString(), "reference": "po_x", "provider_ref": "TRF_old"}, r.e.s.OnPaymentOutcome)
	if r.payoutRow(t) != "pending" {
		t.Fatalf("an old attempt's success does not pay the new one: %q", r.payoutRow(t))
	}
	r.e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "request_id": r.id, "kind": "payout_confirmed",
		"provider_event_id": uuid.NewString(), "reference": res.Reference, "provider_ref": "TRF_new"}, r.e.s.OnPaymentOutcome)
	if r.payoutRow(t) != "paid" {
		t.Fatalf("the new attempt's success pays it: %q", r.payoutRow(t))
	}
}

func TestAPayoutThatFailedBeforeItWasBookedIsResentWithoutAReversal(t *testing.T) {
	r := heldOrder(t, "resend2", "delivered")
	r.paystackTransfers(t, "")
	item := uuid.NewString()
	r.e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": item, "request_id": r.id, "kind": "payout_failed", "reason": "provider_refused"},
		r.e.s.OnPaymentOutcome)
	if r.payoutRow(t) != "failed" || r.paymentState(t) != "held" {
		t.Fatalf("refused at send: %q %q", r.payoutRow(t), r.paymentState(t))
	}
	if _, err := r.e.s.ResendPayout(context.Background(), r.staff, item); err != nil {
		t.Fatal(err)
	}
	if r.ledgerLines(t) != 0 || r.paymentState(t) != "held" {
		t.Fatalf("nothing was booked, so nothing is reversed: %d %q", r.ledgerLines(t), r.paymentState(t))
	}
	if sent := r.transitions(t); len(sent) != 1 || sent[0]["payout_attempt"] != float64(1) {
		t.Fatalf("paid again under attempt 1: %+v", sent)
	}
}

func TestOnlyAFailedPayoutCanBeResent(t *testing.T) {
	r := heldOrder(t, "resend3", "delivered")
	r.paystackTransfers(t, "")
	r.sendPayout(t, "pending")
	var outcome string
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT outcome_id::text FROM payment_outcome WHERE request_id = $1 AND kind = 'payout_released'`, r.id).Scan(&outcome)
	})
	if _, err := r.e.s.ResendPayout(context.Background(), r.staff, outcome); code(err) != "payout_not_failed" {
		t.Fatalf("a payout on its way is not resent: %v", err)
	}
	if r.ledgerLines(t) != 3 || r.paymentState(t) != "released" {
		t.Fatalf("nothing moved")
	}
}

func (r heldRig) openItems(t *testing.T) (n int) {
	t.Helper()
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		list, err := repository.UnresolvedMoney(ctx, tx, 0, 100)
		for _, m := range list {
			if m.OrderID != nil && *m.OrderID == r.id {
				n++
			}
		}
		return err
	})
	return n
}

func TestAnAmbiguousFailureIsNeverResent(t *testing.T) {
	// A timeout or a provider error may have gone out: staff check at the provider first, and there is no button.
	r := heldOrder(t, "ambig1", "delivered")
	r.paystackTransfers(t, "")
	r.sendPayout(t, "pending")
	item := uuid.NewString()
	r.e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": item, "request_id": r.id, "kind": "payout_failed", "reason": "provider_error"},
		r.e.s.OnPaymentOutcome)
	if r.payoutRow(t) != "failed" {
		t.Fatalf("failed: %q", r.payoutRow(t))
	}
	var can, check bool
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		list, err := repository.UnresolvedMoney(ctx, tx, 0, 100)
		for _, m := range list {
			if m.ID == item {
				can, check = m.CanResend, m.CheckProviderFirst
			}
		}
		return err
	})
	if can || !check {
		t.Fatalf("no resend button, a check-at-the-provider note: can %v check %v", can, check)
	}
	lines := r.ledgerLines(t)
	if _, err := r.e.s.ResendPayout(context.Background(), r.staff, item); code(err) != "payout_check_provider_first" {
		t.Fatalf("an ambiguous failure is refused: %v", err)
	}
	if r.payoutRow(t) != "failed" || r.ledgerLines(t) != lines || r.paymentState(t) != "released" || len(r.transitions(t)) != 0 {
		t.Fatalf("nothing moved")
	}
	// The same payout, once the provider reports the transfer dead, becomes resendable.
	r.e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "request_id": r.id, "kind": "mismatch",
		"reference": "po_x", "amount": money(90_000), "reason": "transfer_failed"}, r.e.s.OnPaymentOutcome)
	if _, err := r.e.s.ResendPayout(context.Background(), r.staff, item); err != nil {
		t.Fatalf("a transfer final at the provider can be resent: %v", err)
	}
}

func TestAResendIsRefusedWhileTheEarlierTransferIsLiveAtTheProvider(t *testing.T) {
	for _, status := range []string{"success", "pending", "otp", "received", "error"} {
		r := heldOrder(t, "live"+status, "delivered")
		item := r.failedPayout(t)      // reconcile says it is dead ...
		r.paystackTransfers(t, status) // ... but the provider is asked again before anything is sent
		lines := r.ledgerLines(t)
		_, err := r.e.s.ResendPayout(context.Background(), r.staff, item)
		want := "previous_transfer_live"
		if status == "error" {
			want = "provider_check_failed"
		}
		if code(err) != want {
			t.Fatalf("%s: refused as %s: %v", status, want, err)
		}
		if r.payoutRow(t) != "failed" || r.ledgerLines(t) != lines || r.paymentState(t) != "released" || len(r.transitions(t)) != 0 {
			t.Fatalf("%s: nothing moved", status)
		}
	}
}

func TestAResendWithNothingToReverseRollsBack(t *testing.T) {
	r := heldOrder(t, "norev1", "delivered")
	r.paystackTransfers(t, "")
	item := r.failedPayout(t)
	// The failed attempt's booking cannot be found by its reference.
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE payout SET transfer_reference = 'po_other' WHERE request_id = $1`, r.id)
		return err
	})
	lines := r.ledgerLines(t)
	if _, err := r.e.s.ResendPayout(context.Background(), r.staff, item); code(err) != "payout_not_resendable" {
		t.Fatalf("a payment that is released with nothing to reverse is not resent: %v", err)
	}
	if r.payoutRow(t) != "failed" || r.ledgerLines(t) != lines || r.paymentState(t) != "released" || len(r.transitions(t)) != 0 {
		t.Fatalf("the whole resend rolled back: %q %d %q", r.payoutRow(t), r.ledgerLines(t), r.paymentState(t))
	}
}

func TestTheReversalFindsTheFailedAttemptNotTheNewestBooking(t *testing.T) {
	// Attempt 0 failed and was resent; attempt 1 was booked and failed too. Only attempt 1's lines are reversed.
	r := heldOrder(t, "which1", "delivered")
	r.paystackTransfers(t, "failed")
	item := r.failedPayout(t)
	res, err := r.e.s.ResendPayout(context.Background(), r.staff, item)
	if err != nil {
		t.Fatal(err)
	}
	r.sendPayoutAs(t, res.Reference, "otp")
	second := uuid.NewString()
	r.e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": second, "request_id": r.id, "kind": "mismatch",
		"reference": res.Reference, "amount": money(90_000), "reason": "transfer_failed"}, r.e.s.OnPaymentOutcome)
	if _, err := r.e.s.ResendPayout(context.Background(), r.staff, second); err != nil {
		t.Fatal(err)
	}
	if r.account(t, "escrow") != 0 || r.account(t, "designer_payable") != 0 || r.paymentState(t) != "held" {
		t.Fatalf("both attempts net to nothing: %d %d %q", r.account(t, "escrow"), r.account(t, "designer_payable"), r.paymentState(t))
	}
}

// A redelivered transition that commerce decides differently the second time
// (the provider was down) must not undo the first decision: the first payout
// decision for the request wins, while a refund and a payout for one request
// both land (TestADisputeSettledInPartRefundsTheShopperAndReleasesTheRest).
func TestASecondPayoutDecisionForOneTransitionIsDropped(t *testing.T) {
	r := heldOrder(t, "slot1", "shipped")
	ctx := context.Background()
	if _, err := r.e.s.ConfirmDelivery(ctx, r.customer, r.id); err != nil {
		t.Fatal(err)
	}
	// A pending transfer is the hazard: a later payout_failed could mark it failed while the money still moves.
	r.outcome(t, map[string]any{"kind": "payout_released", "transfer_status": "pending", "reference": "po_x", "provider_ref": "TRF_1", "amount": money(90_000), "fee": money(10_000),
		"ledger": []map[string]any{{"account": "escrow", "amount": -100_000}, {"account": "designer_payable", "amount": 90_000}, {"account": "platform_fee", "amount": 10_000}}})
	r.outcome(t, map[string]any{"kind": "payout_failed", "reason": "provider_error"})
	var payout string
	var failed int
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT coalesce((SELECT state FROM payout WHERE request_id = $1), ''),
			(SELECT count(*) FROM payment_outcome WHERE request_id = $1 AND kind = 'payout_failed')`, r.id).Scan(&payout, &failed)
	})
	if payout != "pending" || failed != 0 {
		t.Fatalf("the second decision is dropped: payout %q, payout_failed outcomes %d", payout, failed)
	}
}
