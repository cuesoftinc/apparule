package service_test

import (
	"context"
	"encoding/json"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// A payout the provider rejects for the account itself lapses a verified
// payout account (flows/designer.md §1): the designer is told, their posts stop
// taking requests, delivered orders wait, and verifying again sends them.

func (r heldRig) kycState(t *testing.T) (state string) {
	t.Helper()
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT kyc_state FROM designer_profile WHERE id = $1`, *r.designer.DesignerID).Scan(&state)
	})
	return state
}

func TestARejectedPayoutAccountLapsesKYCAndTheQueuedPayoutGoesAfterVerifyingAgain(t *testing.T) {
	r := heldOrder(t, "lapse1", "shipped")
	ctx := context.Background()
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE designer_profile SET kyc_state = 'verified', recipient_code = 'RCP_old' WHERE id = $1`, *r.designer.DesignerID)
		return err
	})
	if _, err := r.e.s.ConfirmDelivery(ctx, r.customer, r.id); err != nil {
		t.Fatal(err)
	}
	if sent := r.transitions(t); len(sent) != 1 || sent[0]["payout_recipient"] == nil {
		t.Fatalf("a verified designer is paid to the recipient: %+v", sent)
	}

	// The provider refuses the transfer because it no longer accepts the account.
	r.outcome(t, map[string]any{"kind": "payout_failed", "reason": "account_invalid"})
	if got := r.kycState(t); got != "lapsed" {
		t.Fatalf("the rejected account lapses: %s", got)
	}
	notes, err := r.e.s.Notifications(ctx, r.designer, service.Paging{Limit: 10}, "", "")
	if err != nil || !strings.Contains(toJSON(notes), "Your payout account was rejected") {
		t.Fatalf("the designer is told: %v %s", err, toJSON(notes))
	}
	if _, err := r.e.s.Order(ctx, r.designer, r.id); err != nil {
		t.Fatal(err)
	}

	// A redelivered or second rejection tells nobody twice.
	r.outcome(t, map[string]any{"kind": "payout_failed", "reason": "account_invalid"})
	again, _ := r.e.s.Notifications(ctx, r.designer, service.Paging{Limit: 10}, "", "")
	if strings.Count(toJSON(again), "Your payout account was rejected") != 1 {
		t.Fatalf("one notice: %s", toJSON(again))
	}

	// Posts of a lapsed designer serve post_unavailable.
	customer2 := r.e.signIn(t, "uid-lapse1-second", "lapse1-second@example.com")
	var request service.RequestInput
	_ = json.Unmarshal([]byte(`{"session_id":"`+uuid.NewString()+`","notes":"Floor length","delivery":{"recipient_name":"Kiki","phone":"+2348000000000","line1":"1 Allen Ave","city":"Ikeja","state":"Lagos","country":"NG"}}`), &request)
	var postID string
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT id FROM post WHERE designer_id = $1`, *r.designer.DesignerID).Scan(&postID)
	})
	if _, err := r.e.s.CreateRequest(ctx, customer2, postID, request); code(err) != "post_unavailable" {
		t.Fatalf("a lapsed designer's post takes no requests: %v", err)
	}
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE designer_profile SET kyc_state = 'verified' WHERE id = $1`, *r.designer.DesignerID)
		return err
	})
	if _, err := r.e.s.CreateRequest(ctx, customer2, postID, request); code(err) != "snapshot_invalid" {
		t.Fatalf("the same post takes requests while verified: %v", err)
	}
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE designer_profile SET kyc_state = 'lapsed' WHERE id = $1`, *r.designer.DesignerID)
		return err
	})

	// The queued payout is not retried while the account is lapsed, however long it waits.
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `UPDATE request SET terminal_at = now() - interval '7 hours' WHERE id = $1`, r.id); err != nil {
			return err
		}
		return r.e.s.RetryPayout(ctx, tx, r.id)
	})
	if sent := r.transitions(t); len(sent) != 0 {
		t.Fatalf("a lapsed account's payout waits: %+v", sent)
	}

	// A delivery made while lapsed waits too.
	second := insertPaymentOrder(t, r.e, r.customer, r.designer, "apr_lapse1b", "held", "shipped")
	if _, err := r.e.s.ConfirmDelivery(ctx, r.customer, second); err != nil {
		t.Fatal(err)
	}
	if sent := r.transitions(t); len(sent) != 0 {
		t.Fatalf("no payout request for a lapsed designer: %+v", sent)
	}

	// Verifying again sends every queued payout at once.
	r.verifyAgain(t, "RCP_new")
	if got := r.kycState(t); got != "verified" {
		t.Fatalf("verified again: %s", got)
	}
	sent := r.transitions(t)
	if len(sent) != 2 {
		t.Fatalf("both queued payouts go out: %+v", sent)
	}
	for _, m := range sent {
		rec, _ := m["payout_recipient"].(map[string]any)
		if m["to"] != "delivered" || rec["recipient_code"] != "RCP_new" {
			t.Fatalf("a queued payout goes to the new account: %+v", m)
		}
	}
}

func TestAPayoutRefusedForAnythingButTheAccountLeavesKYCAlone(t *testing.T) {
	r := heldOrder(t, "lapse2", "shipped")
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE designer_profile SET kyc_state = 'verified', recipient_code = 'RCP_old' WHERE id = $1`, *r.designer.DesignerID)
		return err
	})
	if _, err := r.e.s.ConfirmDelivery(context.Background(), r.customer, r.id); err != nil {
		t.Fatal(err)
	}
	r.outcome(t, map[string]any{"kind": "payout_failed", "reason": "provider_refused"})
	if got := r.kycState(t); got != "verified" {
		t.Fatalf("only a rejected account lapses: %s", got)
	}
}

// verifyAgain is a designer submitting a new payout account that commerce verifies.
func (r heldRig) verifyAgain(t *testing.T, code string) {
	t.Helper()
	attempt := uuid.NewString()
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE designer_profile SET kyc_state = 'pending', recipient_code = NULL, payout_attempt_id = $2 WHERE id = $1`, *r.designer.DesignerID, attempt)
		return err
	})
	r.e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "kind": "recipient_verified",
		"designer_id": *r.designer.DesignerID, "attempt_id": attempt,
		"recipient": map[string]string{"recipient_code": code, "account_name": "ADA DESIGNS", "bank_name": "GTBank", "last4": "6789"}},
		r.e.s.OnPaymentOutcome)
}

// lapsedWithQueue is a delivered order of a designer whose account the provider rejected: the payout is queued.
func lapsedWithQueue(t *testing.T, tag string) heldRig {
	t.Helper()
	r := heldOrder(t, tag, "shipped")
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE designer_profile SET kyc_state = 'verified', recipient_code = 'RCP_old' WHERE id = $1`, *r.designer.DesignerID)
		return err
	})
	if _, err := r.e.s.ConfirmDelivery(context.Background(), r.customer, r.id); err != nil {
		t.Fatal(err)
	}
	r.transitions(t)
	r.outcome(t, map[string]any{"kind": "payout_failed", "reason": "account_invalid"})
	if got := r.kycState(t); got != "lapsed" {
		t.Fatalf("lapsed: %s", got)
	}
	return r
}

func (r heldRig) queuedAt(t *testing.T, id string) (queued bool) {
	t.Helper()
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT payout_queued_at IS NOT NULL FROM payment WHERE request_id = $1`, id).Scan(&queued)
	})
	return queued
}

func TestVerifyingAgainReleasesOnlyThePayoutsThatWereQueued(t *testing.T) {
	r := lapsedWithQueue(t, "lapse3")
	if !r.queuedAt(t, r.id) {
		t.Fatal("the rejected payout is queued")
	}
	// A delivery whose payout went out before the lapse and has not come back is not queued.
	inFlight := insertPaymentOrder(t, r.e, r.customer, r.designer, "apr_lapse3b", "held", "delivered")
	if r.queuedAt(t, inFlight) {
		t.Fatal("a payment nobody queued carries no mark")
	}
	r.verifyAgain(t, "RCP_new")
	sent := r.transitions(t)
	if len(sent) != 1 || sent[0]["request_id"] != r.id {
		t.Fatalf("only the queued payout is sent: %+v", sent)
	}
	if r.queuedAt(t, r.id) {
		t.Fatal("a sent payout leaves the queue")
	}
	// Nothing queued, nothing sent, however often the account is verified.
	r.verifyAgain(t, "RCP_newer")
	if sent := r.transitions(t); len(sent) != 0 {
		t.Fatalf("verifying again sends nothing twice: %+v", sent)
	}
}

func TestQueuedPayoutsKeepTheRetryCapAndSpacing(t *testing.T) {
	r := lapsedWithQueue(t, "lapse4")
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		for i := 0; i < service.PayoutRetries; i++ {
			if _, err := tx.Exec(ctx, `INSERT INTO order_event (request_id, kind, actor, created_at) VALUES ($1, 'payout_retry', 'system', now() - interval '3 days')`, r.id); err != nil {
				return err
			}
		}
		return nil
	})
	r.verifyAgain(t, "RCP_new")
	if sent := r.transitions(t); len(sent) != 0 {
		t.Fatalf("an order past the retry cap is not sent again: %+v", sent)
	}

	spaced := lapsedWithQueue(t, "lapse5")
	spaced.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO order_event (request_id, kind, actor) VALUES ($1, 'payout_retry', 'system')`, spaced.id)
		return err
	})
	spaced.verifyAgain(t, "RCP_new")
	if sent := spaced.transitions(t); len(sent) != 0 {
		t.Fatalf("a retry just made is not repeated at once: %+v", sent)
	}
}

func TestQueuedPayoutsWithAMoneyOutcomeForAHumanAreSkipped(t *testing.T) {
	r := lapsedWithQueue(t, "lapse6")
	r.outcome(t, map[string]any{"kind": "mismatch", "reason": "missing_in_ledger"})
	r.verifyAgain(t, "RCP_new")
	if sent := r.transitions(t); len(sent) != 0 {
		t.Fatalf("an order staff have yet to look at is not sent: %+v", sent)
	}
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE payment_outcome SET resolved_at = now() WHERE request_id = $1`, r.id)
		return err
	})
	r.verifyAgain(t, "RCP_newer")
	if sent := r.transitions(t); len(sent) != 1 {
		t.Fatalf("once staff resolve it the payout goes: %+v", sent)
	}
}
