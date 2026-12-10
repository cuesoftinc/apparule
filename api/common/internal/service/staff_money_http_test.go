package service_test

import (
	"net/http"
	"strings"
	"testing"

	"github.com/google/uuid"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
)

// Staff list the money outcomes that need a human and close each with a note
// (deploy-runbook §10); a person who is not staff reads and closes nothing.

func TestStaffListAndResolveMoneyOutcomes(t *testing.T) {
	e := srSetup(t)
	staff, customer, designer := e.user(t, "money-staff"), e.user(t, "money-cust"), e.designer(t, "money-des")
	e.exec(t, `UPDATE account SET is_staff = true WHERE id = $1`, staff.AccountID)
	orderID := insertPaymentOrder(t, e.env, customer, designer, "apr_money1", "held", "delivered")

	failed, mismatch := uuid.NewString(), uuid.NewString()
	e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": failed, "kind": "payout_failed", "request_id": orderID, "reason": "provider_refused"}, e.s.OnPaymentOutcome)
	e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": mismatch, "kind": "mismatch", "request_id": orderID, "reason": "missing_in_ledger",
		"amount": map[string]any{"amount": 1000, "currency": "NGN"}}, e.s.OnPaymentOutcome)
	flagged, settled := uuid.NewString(), uuid.NewString()
	e.exec(t, `INSERT INTO payment_outcome (outcome_id, kind, request_id, reason, payload, attention) VALUES ($1, 'charge_settled', $2, 'duplicate_charge', '{}', 'refund_needed')`, flagged, orderID)
	e.exec(t, `INSERT INTO payment_outcome (outcome_id, kind, request_id, payload) VALUES ($1, 'charge_settled', $2, '{}')`, settled, orderID)

	for _, who := range []string{"customer", "designer"} {
		p := customer
		if who == "designer" {
			p = designer
		}
		if r := e.call(t, p, "GET", "/api/v1/moderation/money", nil); r.Status != http.StatusForbidden || r.errCode(t) != "forbidden" {
			t.Fatalf("a %s lists nothing: %d %s", who, r.Status, r.Raw)
		}
		if r := e.call(t, p, "POST", "/api/v1/moderation/money/"+failed+"/resolve", map[string]any{"note": "refunded by hand"}); r.Status != http.StatusForbidden {
			t.Fatalf("a %s resolves nothing: %d %s", who, r.Status, r.Raw)
		}
	}
	if r := e.call(t, nil, "GET", "/api/v1/moderation/money", nil); r.Status != http.StatusUnauthorized {
		t.Fatalf("signed out: %d %s", r.Status, r.Raw)
	}

	list := e.call(t, staff, "GET", "/api/v1/moderation/money", nil)
	rows := list.items(t)
	if list.Status != 200 || len(rows) != 3 {
		t.Fatalf("the payout failure, the mismatch and the flagged charge wait for a human, the plain charge does not: %d %s", list.Status, list.Raw)
	}
	byID := map[string]map[string]any{}
	for _, r := range rows {
		byID[r["id"].(string)] = r
	}
	if _, ok := byID[settled]; ok {
		t.Fatalf("a settled charge needs nobody: %s", list.Raw)
	}
	if r := byID[failed]; r["kind"] != "payout_failed" || r["reason"] != "provider_refused" || r["order_id"] != orderID || r["order_number"] == nil ||
		r["amount_cents"] != float64(1000) || r["currency"] != "NGN" || r["resolved_at"] != nil || r["created_at"] == nil {
		t.Fatalf("the payout failure names its order and the held amount: %v", r)
	}
	if r := byID[mismatch]; r["amount_cents"] != float64(1000) {
		t.Fatalf("a mismatch names its own amount: %v", r)
	}
	if r := byID[flagged]; r["attention"] != "refund_needed" || r["kind"] != "charge_settled" {
		t.Fatalf("a flagged charge reads as refund needed: %v", r)
	}

	// A note is required, and a row that needs nobody cannot be resolved.
	for _, note := range []any{"", "   ", strings.Repeat("a", 501), nil} {
		if r := e.call(t, staff, "POST", "/api/v1/moderation/money/"+failed+"/resolve", map[string]any{"note": note}); r.Status != http.StatusUnprocessableEntity {
			t.Fatalf("note %q: %d %s", note, r.Status, r.Raw)
		}
	}
	if r := e.call(t, staff, "POST", "/api/v1/moderation/money/"+settled+"/resolve", map[string]any{"note": "x"}); r.Status != http.StatusNotFound {
		t.Fatalf("a plain charge is not a money outcome to resolve: %d %s", r.Status, r.Raw)
	}
	for _, id := range []string{uuid.NewString(), "not-an-id"} {
		if r := e.call(t, staff, "POST", "/api/v1/moderation/money/"+id+"/resolve", map[string]any{"note": "x"}); r.Status != http.StatusNotFound {
			t.Fatalf("%s: %d %s", id, r.Status, r.Raw)
		}
	}

	done := e.call(t, staff, "POST", "/api/v1/moderation/money/"+failed+"/resolve", map[string]any{"note": "  Paid by hand in Paystack, ref TRF_9 "})
	if got := done.json(t); done.Status != 200 || got["resolved_at"] == nil || got["resolved_note"] != "Paid by hand in Paystack, ref TRF_9" {
		t.Fatalf("resolved: %d %s", done.Status, done.Raw)
	}
	if who := e.text(t, `SELECT resolved_by::text FROM payment_outcome WHERE outcome_id = $1`, failed); who != staff.AccountID {
		t.Fatalf("the row records who closed it: %s", who)
	}
	if r := e.call(t, staff, "POST", "/api/v1/moderation/money/"+failed+"/resolve", map[string]any{"note": "again"}); r.Status != http.StatusConflict || r.errCode(t) != "already_resolved" {
		t.Fatalf("closing twice: %d %s", r.Status, r.Raw)
	}
	if rows := e.call(t, staff, "GET", "/api/v1/moderation/money", nil).items(t); len(rows) != 2 {
		t.Fatalf("a resolved outcome leaves the list: %v", rows)
	}
	if e.text(t, `SELECT resolved_note FROM payment_outcome WHERE outcome_id = $1`, failed) != "Paid by hand in Paystack, ref TRF_9" {
		t.Fatal("the note is kept")
	}
}
