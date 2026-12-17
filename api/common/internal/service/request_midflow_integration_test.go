package service_test

import (
	"context"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// The stepper's server half (flows/request.md §1 and §6): what a submit does
// when the post or the picked measurements changed since step 1. The app-kill
// half is the draft tests in request_stepper_screen_test.dart.

func TestARequestAfterTheMeasurementsOrThePostChangedMidFlow(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	r := newOrderRig(t, e, "midflow")
	r.in.Fabric, r.in.Colour = "Aso Oke", "Rose"
	orders := func() int {
		return countWhere(t, e, `SELECT count(*) FROM request WHERE customer_account_id = $1`, r.customer.AccountID)
	}

	// The vault entry picked at step 1 is deleted before submit: back to step 1.
	if err := e.s.DeleteSession(ctx, r.customer, r.in.SessionID); err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.CreateRequest(ctx, r.customer, r.post, r.in); code(err) != "snapshot_invalid" || orders() != 0 {
		t.Fatalf("a deleted session is refused with snapshot_invalid and nothing is created: %v, %d orders", err, orders())
	}

	// The shopper picks a fresh one and the same stepper submits.
	fresh, err := e.s.CreateManualSession(ctx, r.customer, []service.ManualInput{{Name: "bust", ValueCM: 94}, {Name: "waist", ValueCM: 71}}, nil, nil, "")
	if err != nil {
		t.Fatal(err)
	}
	r.in.SessionID = fresh.ID
	if _, err := e.s.CreateRequest(ctx, r.customer, r.post, r.in); err != nil || orders() != 1 {
		t.Fatalf("the repicked session submits: %v, %d orders", err, orders())
	}

	// The designer deletes the post: a second shopper's submit finds nothing and creates nothing.
	other := e.signIn(t, "uid-midflow-other", "midflow-other@example.com")
	ready(e, t, other)
	otherSession, err := e.s.CreateManualSession(ctx, other, []service.ManualInput{{Name: "bust", ValueCM: 90}}, nil, nil, "")
	if err != nil {
		t.Fatal(err)
	}
	if err := e.s.DeletePost(ctx, r.designer, r.post); err != nil {
		t.Fatal(err)
	}
	in := r.in
	in.SessionID = otherSession.ID
	if _, err := e.s.CreateRequest(ctx, other, r.post, in); code(err) != "not_found" {
		t.Fatalf("a deleted post answers not_found: %v", err)
	}
	if n := countWhere(t, e, `SELECT count(*) FROM request WHERE customer_account_id = $1`, other.AccountID); n != 0 {
		t.Fatalf("a deleted post takes no request: %d orders", n)
	}
}
