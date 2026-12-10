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
	notes, err := r.e.s.Notifications(ctx, r.designer, service.Paging{Limit: 10}, "")
	if err != nil || !strings.Contains(toJSON(notes), "Your payout account was rejected") {
		t.Fatalf("the designer is told: %v %s", err, toJSON(notes))
	}
	if _, err := r.e.s.Order(ctx, r.designer, r.id); err != nil {
		t.Fatal(err)
	}

	// A redelivered or second rejection tells nobody twice.
	r.outcome(t, map[string]any{"kind": "payout_failed", "reason": "account_invalid"})
	again, _ := r.e.s.Notifications(ctx, r.designer, service.Paging{Limit: 10}, "")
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
	attempt := uuid.NewString()
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE designer_profile SET kyc_state = 'pending', recipient_code = NULL, payout_attempt_id = $2 WHERE id = $1`, *r.designer.DesignerID, attempt)
		return err
	})
	r.e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "kind": "recipient_verified",
		"designer_id": *r.designer.DesignerID, "attempt_id": attempt,
		"recipient": map[string]string{"recipient_code": "RCP_new", "account_name": "ADA DESIGNS", "bank_name": "GTBank", "last4": "6789"}},
		r.e.s.OnPaymentOutcome)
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
