package service_test

import (
	"context"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// A verified designer who mistypes a new payout account keeps the verified one: it stays verified with its old
// recipient and keeps taking requests, the page shows the refusal, and a later attempt that is verified swaps in.
func TestARefusedPayoutAccountChangeKeepsTheVerifiedAccount(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	r := newOrderRig(t, e, "keep")
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET age_band = '18_plus', profile_location = '{"city":"Ikeja","state":"Lagos","country":"NG"}' WHERE id = $1`, r.designer.AccountID)
		return err
	})
	submit := func(number string) (attempt string) {
		t.Helper()
		if _, err := e.s.SubmitPayoutAccount(ctx, r.designer, "058", number); err != nil {
			t.Fatal(err)
		}
		sent := e.outbox(t, kafka.EventPayoutsRecipient)
		if len(sent) != 1 {
			t.Fatalf("one recipient request per submission: %v", sent)
		}
		return sent[0]["attempt_id"].(string)
	}
	answer := func(attempt string, recipient map[string]string, reason string) {
		t.Helper()
		m := map[string]any{"outcome_id": uuid.NewString(), "kind": "recipient_verified", "designer_id": *r.designer.DesignerID, "attempt_id": attempt}
		if recipient != nil {
			m["recipient"] = recipient
		} else {
			m["kind"], m["reason"] = "recipient_failed", reason
		}
		e.deliver(t, kafka.EventPaymentsOutcome, m, e.s.OnPaymentOutcome)
	}
	account := func() *model.PayoutAccount {
		t.Helper()
		pa, err := e.s.PayoutAccount(ctx, r.designer)
		if err != nil {
			t.Fatal(err)
		}
		return pa
	}
	answer(submit("0123456789"), map[string]string{"recipient_code": "RCP_old", "account_name": "ADA DESIGNS", "bank_name": "Guaranty Trust Bank", "last4": "6789"}, "")
	if pa := account(); pa.KYCState != "verified" || deref(pa.ProviderRef) != "RCP_old" || pa.Attempt != nil {
		t.Fatalf("first account verified: %+v", pa)
	}

	// A new account is checked beside the verified one, which stays in use.
	mistyped := submit("9999999990")
	pa := account()
	if pa.KYCState != "verified" || deref(pa.ProviderRef) != "RCP_old" || deref(pa.AccountLast4) != "6789" || deref(pa.AccountName) != "ADA DESIGNS" ||
		pa.Attempt == nil || pa.Attempt.State != "checking" || deref(pa.Attempt.AccountLast4) != "9990" || deref(pa.Attempt.BankCode) != "058" {
		t.Fatalf("while the new account is checked: %+v %+v", pa, pa.Attempt)
	}
	answer(mistyped, nil, "name_mismatch")
	pa = account()
	if pa.KYCState != "verified" || deref(pa.ProviderRef) != "RCP_old" || deref(pa.AccountLast4) != "6789" || deref(pa.AccountName) != "ADA DESIGNS" ||
		deref(pa.BankCode) != "058" || pa.Reason != nil || pa.Attempt == nil || pa.Attempt.State != "refused" || deref(pa.Attempt.Reason) != "name_mismatch" ||
		pa.Attempt.AccountLast4 != nil {
		t.Fatalf("a refused change keeps the verified account and shows why: %+v %+v", pa, pa.Attempt)
	}
	in := r.in
	in.Fabric, in.Colour = "Aso Oke", "Rose"
	if _, err := e.s.CreateRequest(ctx, r.customer, r.post, in); err != nil {
		t.Fatalf("the designer still takes requests: %v", err)
	}

	// A new attempt clears the refusal; verified, it swaps the new account and recipient in.
	fixed := submit("1112223334")
	if pa := account(); pa.Attempt == nil || pa.Attempt.State != "checking" || pa.Attempt.Reason != nil {
		t.Fatalf("a new attempt replaces the refusal: %+v", pa.Attempt)
	}
	answer(fixed, map[string]string{"recipient_code": "RCP_new", "account_name": "ADA NEW", "bank_name": "Guaranty Trust Bank", "last4": "3334"}, "")
	pa = account()
	if pa.KYCState != "verified" || deref(pa.ProviderRef) != "RCP_new" || deref(pa.AccountLast4) != "3334" || deref(pa.AccountName) != "ADA NEW" ||
		deref(pa.BankCode) != "058" || pa.Attempt != nil {
		t.Fatalf("the verified attempt swaps in: %+v %+v", pa, pa.Attempt)
	}
}

// A designer with no verified account is checked as before: pending with the new details, then none with the reason.
func TestAFirstPayoutAccountIsCheckedAsBefore(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	designer := e.signIn(t, "uid-first-designer", "first-designer@example.com")
	if _, err := enableAdultDesigner(e.s, ctx, designer, "First", ""); err != nil {
		t.Fatal(err)
	}
	designer = e.refresh(t, designer)
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET age_band = '18_plus', profile_location = '{"city":"Ikeja","state":"Lagos","country":"NG"}' WHERE id = $1`, designer.AccountID)
		return err
	})
	pa, err := e.s.SubmitPayoutAccount(ctx, designer, "058", "0123456789")
	if err != nil || pa.KYCState != "pending" || deref(pa.AccountLast4) != "6789" || deref(pa.BankCode) != "058" || pa.ProviderRef != nil || pa.Attempt != nil {
		t.Fatalf("pending with the new details: %v %+v", err, pa)
	}
	sent := e.outbox(t, kafka.EventPayoutsRecipient)
	e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "kind": "recipient_failed",
		"designer_id": *designer.DesignerID, "attempt_id": sent[0]["attempt_id"], "reason": "name_mismatch"}, e.s.OnPaymentOutcome)
	pa, err = e.s.PayoutAccount(ctx, designer)
	if err != nil || pa.KYCState != "none" || deref(pa.Reason) != "name_mismatch" || pa.ProviderRef != nil || pa.Attempt != nil {
		t.Fatalf("refused: none with the reason: %v %+v", err, pa)
	}
}
