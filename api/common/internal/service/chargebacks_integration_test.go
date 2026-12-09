package service_test

import (
	"context"
	"crypto/hmac"
	"crypto/sha512"
	"encoding/hex"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// Card disputes (chargebacks): an open one freezes the held payment and holds
// the payout back, won sends it, lost books the money the provider took.

func (r heldRig) stripe(t *testing.T, typ, dispute, status string) {
	t.Helper()
	r.e.s.Config.Ads.Stripe = config.Stripe{SecretKey: "sk_test", WebhookSecret: stripeWebhookSecret, APIBase: "https://api.stripe.test"}
	var intent string
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT provider_ref FROM payment WHERE request_id = $1`, r.id).Scan(&intent)
	})
	event := fmt.Sprintf(`{"id":"evt_%s_%s","type":%q,"data":{"object":{"id":%q,"payment_intent":%q,"status":%q}}}`, dispute, typ, typ, dispute, intent, status)
	if err := r.e.s.ReceiveStripeWebhook(context.Background(), []byte(event), stripeSignature([]byte(event), stripeWebhookSecret, time.Now())); err != nil {
		t.Fatal(err)
	}
}

// paystackTxn is the transaction id of Paystack's own dispute samples
// (github.com/PaystackOSS/doc-code-snippets, src/doc/payments/webhooks/events/).
const paystackTxn = "896467592"

// onPaystack makes the held payment the one Paystack's samples dispute.
func (r heldRig) onPaystack(t *testing.T) {
	t.Helper()
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE payment SET provider_ref = $2 WHERE request_id = $1`, r.id, paystackTxn)
		return err
	})
}

// paystack sends a dispute webhook shaped like Paystack's samples: create and
// remind wait for the merchant with a null resolution, resolve is resolved
// with the given resolution; refund is data.refund_amount.
func (r heldRig) paystack(t *testing.T, event, dispute, resolution string, refund int64) {
	t.Helper()
	status, res := "awaiting-merchant-feedback", "null"
	if event == "charge.dispute.resolve" {
		status, res = "resolved", fmt.Sprintf("%q", resolution)
	}
	body := []byte(fmt.Sprintf(`{"event":%q,"data":{"id":%s,"refund_amount":%d,"currency":"NGN","status":%q,"resolution":%s,"domain":"live",`+
		`"transaction":{"id":%s,"domain":"live","status":"success","reference":"5qm4pv2mxs9rltp","amount":100000,"currency":"NGN"},`+
		`"transaction_reference":null,"category":"chargeback","bin":"123456","last4":"1234"}}`, event, dispute, refund, status, res, paystackTxn))
	mac := hmac.New(sha512.New, []byte(r.e.s.Config.Paystack.SecretKey))
	mac.Write(body)
	if err := r.e.s.ReceiveWebhook(context.Background(), body, hex.EncodeToString(mac.Sum(nil))); err != nil {
		t.Fatal(err)
	}
}

func (r heldRig) payment(t *testing.T) (state, chargeback string) {
	t.Helper()
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		var cb *string
		if err := tx.QueryRow(ctx, `SELECT state, chargeback FROM payment WHERE request_id = $1`, r.id).Scan(&state, &cb); err != nil {
			return err
		}
		if cb != nil {
			chargeback = *cb
		}
		return nil
	})
	return state, chargeback
}

func TestAnOpenStripeDisputeFreezesTheHeldPaymentAndBlocksThePayout(t *testing.T) {
	r := heldOrder(t, "cb1", "shipped")
	ctx := context.Background()
	r.stripe(t, "charge.dispute.created", "dp_1", "needs_response")
	if _, cb := r.payment(t); cb != "open" {
		t.Fatalf("chargeback = %q", cb)
	}
	if bal, pend, frozen := r.earnings(t); bal != 0 || pend != 0 || frozen != 90_000 {
		t.Fatalf("frozen on the designer's side: %d %d %d", bal, pend, frozen)
	}
	// The shopper confirms; the order is delivered, but no payout leaves.
	if done, err := r.e.s.ConfirmDelivery(ctx, r.customer, r.id); err != nil || done.Status != "delivered" || done.Payment.Chargeback != "open" {
		t.Fatalf("confirm: %v %+v", err, done)
	}
	if sent := r.transitions(t); len(sent) != 0 {
		t.Fatalf("an open card dispute holds the payout back: %+v", sent)
	}
	// Neither the retry sweep nor staff releases it while it is open.
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `UPDATE request SET terminal_at = now() - interval '9 hours' WHERE id = $1`, r.id); err != nil {
			return err
		}
		ids, err := repository.UnpaidDeliveries(ctx, tx, service.PayoutRetryAfter, service.PayoutRetries)
		for _, id := range ids {
			if id == r.id {
				t.Errorf("the sweep retried a frozen payout")
			}
		}
		return err
	})
	// A redelivered event changes nothing.
	r.stripe(t, "charge.dispute.created", "dp_1", "needs_response")
	var rows int
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM payment_outcome WHERE kind = 'chargeback_opened' AND request_id = $1`, r.id).Scan(&rows)
	})
	if rows != 1 {
		t.Fatalf("the event was applied %d times", rows)
	}
}

func TestAWonDisputeSendsTheHeldPayout(t *testing.T) {
	r := heldOrder(t, "cb2", "shipped")
	ctx := context.Background()
	r.stripe(t, "charge.dispute.created", "dp_2", "needs_response")
	if _, err := r.e.s.ConfirmDelivery(ctx, r.customer, r.id); err != nil {
		t.Fatal(err)
	}
	r.transitions(t)
	r.stripe(t, "charge.dispute.closed", "dp_2", "won")
	if _, cb := r.payment(t); cb != "won" {
		t.Fatalf("chargeback = %q", cb)
	}
	sent := r.transitions(t)
	if len(sent) != 1 || sent[0]["to"] != "delivered" || sent[0]["payment"] == nil {
		t.Fatalf("the held payout goes out once it is won: %+v", sent)
	}
	if bal, pend, frozen := r.earnings(t); frozen != 0 || bal+pend != 90_000 {
		t.Fatalf("no longer frozen: %d %d %d", bal, pend, frozen)
	}
}

func TestALostDisputeBooksTheMoneyAndRefundsWithoutAnotherRefund(t *testing.T) {
	r := heldOrder(t, "cb3", "in_progress")
	ctx := context.Background()
	r.stripe(t, "charge.dispute.created", "dp_3", "needs_response")
	r.stripe(t, "charge.dispute.closed", "dp_3", "lost")
	state, cb := r.payment(t)
	if state != "refunded" || cb != "lost" {
		t.Fatalf("payment: %s %s", state, cb)
	}
	order, err := r.e.s.Order(ctx, r.customer, r.id)
	if err != nil || order.Status != "refunded" {
		t.Fatalf("the order ends refunded: %v %+v", err, order)
	}
	if r.escrowBalance(t) != -100_000 {
		t.Fatalf("escrow is drawn down by the lost money: %d", r.escrowBalance(t))
	}
	var refund int64
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT coalesce(sum(amount), 0) FROM ledger_entry WHERE request_id = $1 AND account = 'refund'`, r.id).Scan(&refund)
	})
	if refund != 100_000 {
		t.Fatalf("booked to the refund account: %d", refund)
	}
	// The provider already took the money back: commerce is asked for no refund.
	for _, m := range r.transitions(t) {
		if m["to"] == "refunded" {
			t.Fatalf("a second refund was requested: %+v", m)
		}
	}
	// Seen again, it books nothing more.
	r.stripe(t, "charge.dispute.closed", "dp_3", "lost")
	if r.escrowBalance(t) != -100_000 {
		t.Fatalf("booked twice: %d", r.escrowBalance(t))
	}
}

func TestALostDisputeAfterThePayoutIsBorneByThePlatform(t *testing.T) {
	r := heldOrder(t, "cb4", "delivered")
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE payment SET state = 'released' WHERE request_id = $1`, r.id)
		return err
	})
	r.stripe(t, "charge.dispute.closed", "dp_4", "lost")
	var fee int64
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT coalesce(sum(amount), 0) FROM ledger_entry WHERE request_id = $1 AND account = 'platform_fee'`, r.id).Scan(&fee)
	})
	if fee != -100_000 {
		t.Fatalf("the platform absorbs it: %d", fee)
	}
	if state, _ := r.payment(t); state != "released" {
		t.Fatalf("what was paid out stays paid out: %s", state)
	}
}

func TestPaystackDisputesFreezeAndSettleTheSameWay(t *testing.T) {
	r := heldOrder(t, "cb5", "shipped")
	r.onPaystack(t)
	r.paystack(t, "charge.dispute.create", "77", "", 100_000)
	if _, cb := r.payment(t); cb != "open" {
		t.Fatalf("chargeback = %q", cb)
	}
	r.paystack(t, "charge.dispute.resolve", "77", "declined", 100_000)
	if _, cb := r.payment(t); cb != "won" {
		t.Fatalf("declined by Paystack is won: %q", cb)
	}
	r.paystack(t, "charge.dispute.resolve", "78", "merchant-accepted", 100_000)
	if state, cb := r.payment(t); cb != "lost" || state != "refunded" {
		t.Fatalf("accepted by the merchant is lost: %s %s", state, cb)
	}
}

func TestADisputeOnAPaymentWeNeverHeldIsIgnored(t *testing.T) {
	r := heldOrder(t, "cb6", "shipped")
	r.e.s.Config.Ads.Stripe = config.Stripe{SecretKey: "sk_test", WebhookSecret: stripeWebhookSecret, APIBase: "https://api.stripe.test"}
	event := `{"id":"evt_x","type":"charge.dispute.created","data":{"object":{"id":"dp_x","payment_intent":"pi_unknown","status":"needs_response"}}}`
	if err := r.e.s.ReceiveStripeWebhook(context.Background(), []byte(event), stripeSignature([]byte(event), stripeWebhookSecret, time.Now())); err != nil {
		t.Fatal(err)
	}
	if _, cb := r.payment(t); cb != "" {
		t.Fatalf("an unrelated dispute froze this payment: %q", cb)
	}
}

func TestPaystackResolutionsOutsideTheDocsLeaveTheDisputeOpenForStaff(t *testing.T) {
	r := heldOrder(t, "cb7", "shipped")
	r.onPaystack(t)
	r.paystack(t, "charge.dispute.create", "81", "", 100_000)
	r.paystack(t, "charge.dispute.remind", "81", "", 100_000)
	if _, cb := r.payment(t); cb != "open" {
		t.Fatalf("a reminder changes nothing: %q", cb)
	}
	r.paystack(t, "charge.dispute.resolve", "81", "something-new", 100_000)
	if _, cb := r.payment(t); cb != "open" {
		t.Fatalf("an unknown resolution must not move the money: %q", cb)
	}
	var flagged int
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM payment_outcome WHERE request_id = $1 AND attention = 'not_applied'`, r.id).Scan(&flagged)
	})
	if flagged != 1 {
		t.Fatalf("the unknown resolution is flagged for staff: %d", flagged)
	}
	if r.escrowBalance(t) != 0 {
		t.Fatalf("nothing was booked")
	}
}

func TestACardDisputeAloneIsListedForStaffButCannotBeSettledAsADispute(t *testing.T) {
	r := heldOrder(t, "cb8", "shipped")
	ctx := context.Background()
	r.stripe(t, "charge.dispute.created", "dp_8", "needs_response")
	got, err := r.e.s.Disputes(ctx, r.staff, service.Paging{Limit: 10})
	raw := toJSON(got)
	for _, want := range []string{r.id, `"chargeback":"open"`, `"order_status":"shipped"`, `"reason":"card_dispute"`, `"disputed_by":"card issuer"`} {
		if err != nil || !strings.Contains(raw, want) {
			t.Fatalf("%s missing from %v %s", want, err, raw)
		}
	}
	if _, err := r.e.s.ResolveDispute(ctx, r.staff, r.id, "delivered"); code(err) != "invalid_transition" {
		t.Fatalf("support settles an order dispute, not the card issuer's: %v", err)
	}
	r.stripe(t, "charge.dispute.closed", "dp_8", "won")
	after, _ := r.e.s.Disputes(ctx, r.staff, service.Paging{Limit: 10})
	if strings.Contains(toJSON(after), r.id) {
		t.Fatalf("a closed card dispute leaves the list")
	}
}

func TestAnAutoAcceptedPaystackDisputeIsALoss(t *testing.T) {
	r := heldOrder(t, "cb9", "in_progress")
	r.onPaystack(t)
	r.paystack(t, "charge.dispute.create", "358949", "", 100_000)
	r.paystack(t, "charge.dispute.resolve", "358949", "auto-accepted", 100_000)
	if state, cb := r.payment(t); state != "refunded" || cb != "lost" {
		t.Fatalf("the merchant did not answer in time, so it is lost: %s %s", state, cb)
	}
	if r.escrowBalance(t) != -100_000 {
		t.Fatalf("the whole charge left escrow: %d", r.escrowBalance(t))
	}
}

// Paystack takes back only part of the charge (refund_amount below the
// charge): that part is a refund, and the rest is released on delivery.
func TestAPartialPaystackLossRefundsThatAmountAndReleasesTheRest(t *testing.T) {
	r := heldOrder(t, "cb10", "shipped")
	ctx := context.Background()
	r.onPaystack(t)
	r.paystack(t, "charge.dispute.create", "358950", "", 30_000)
	if _, err := r.e.s.ConfirmDelivery(ctx, r.customer, r.id); err != nil {
		t.Fatal(err)
	}
	r.transitions(t)
	r.paystack(t, "charge.dispute.resolve", "358950", "auto-accepted", 30_000)
	var state, cb string
	var refunded, refundCents int64
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT p.state, coalesce(p.chargeback, ''), p.refunded_cents, r.refund_cents FROM payment p JOIN request r ON r.id = p.request_id WHERE p.request_id = $1`, r.id).
			Scan(&state, &cb, &refunded, &refundCents)
	})
	if state != "held" || cb == "open" || cb == "lost" || refunded != 30_000 || refundCents != 30_000 {
		t.Fatalf("a part taken back is a refund, not a freeze: %s %q %d %d", state, cb, refunded, refundCents)
	}
	if r.escrowBalance(t) != -30_000 {
		t.Fatalf("only the part taken left escrow: %d", r.escrowBalance(t))
	}
	sent := r.transitions(t)
	if len(sent) != 1 || sent[0]["to"] != "delivered" {
		t.Fatalf("the rest is released: %+v", sent)
	}
	raw := toJSON(sent[0])
	if !strings.Contains(raw, `"refund":{"amount":30000`) || !strings.Contains(raw, `"refunded":{"amount":30000`) {
		t.Fatalf("commerce is told 30,000 is already refunded, so it refunds nothing more: %s", raw)
	}
	// The designer's pending share is the rest less the fee: 70,000 - 7,000.
	if _, pend, _ := r.earnings(t); pend != 63_000 {
		t.Fatalf("pending %d", pend)
	}
}
