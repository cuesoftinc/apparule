package service_test

import (
	"context"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// payoutRig is a Nigerian adult designer (with a post a customer can request) submitting payout accounts and
// receiving commerce's verdicts.
type payoutRig struct {
	orderRig
	e *env
}

func newPayoutRig(t *testing.T, tag string) payoutRig {
	t.Helper()
	e := setup(t)
	r := newOrderRig(t, e, tag)
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET age_band = '18_plus', profile_location = '{"city":"Ikeja","state":"Lagos","country":"NG"}' WHERE id = $1`, r.designer.AccountID)
		return err
	})
	return payoutRig{orderRig: r, e: e}
}

// submit sends a bank account and returns the attempt commerce is asked to check.
func (r payoutRig) submit(t *testing.T, bank, number string) (attempt string) {
	t.Helper()
	if _, err := r.e.s.SubmitPayoutAccount(context.Background(), r.designer, bank, number); err != nil {
		t.Fatal(err)
	}
	sent := r.e.outbox(t, kafka.EventPayoutsRecipient)
	if len(sent) != 1 {
		t.Fatalf("one recipient request per submission: %v", sent)
	}
	return sent[0]["attempt_id"].(string)
}

// verify answers recipient_verified for an attempt.
func (r payoutRig) verify(t *testing.T, attempt, code, name, bank, last4 string) {
	t.Helper()
	r.e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "kind": "recipient_verified",
		"designer_id": *r.designer.DesignerID, "attempt_id": attempt,
		"recipient": map[string]string{"recipient_code": code, "account_name": name, "bank_name": bank, "last4": last4}}, r.e.s.OnPaymentOutcome)
}

// refuse answers recipient_failed for an attempt.
func (r payoutRig) refuse(t *testing.T, attempt, reason string) {
	t.Helper()
	r.e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "kind": "recipient_failed",
		"designer_id": *r.designer.DesignerID, "attempt_id": attempt, "reason": reason}, r.e.s.OnPaymentOutcome)
}

func (r payoutRig) account(t *testing.T) *model.PayoutAccount {
	t.Helper()
	pa, err := r.e.s.PayoutAccount(context.Background(), r.designer)
	if err != nil {
		t.Fatal(err)
	}
	return pa
}

// verified gives the designer a verified GTBank account paid to RCP_old.
func (r payoutRig) verified(t *testing.T) {
	t.Helper()
	r.verify(t, r.submit(t, "058", "0123456789"), "RCP_old", "ADA DESIGNS", "Guaranty Trust Bank", "6789")
	if pa := r.account(t); pa.KYCState != "verified" || deref(pa.ProviderRef) != "RCP_old" || deref(pa.BankCode) != "058" || pa.Attempt != nil {
		t.Fatalf("first account verified: %+v", pa)
	}
}

// A verified designer who mistypes a new payout account keeps the verified one: it stays verified with its old
// recipient and keeps taking requests, the page shows the refusal, and a later attempt that is verified swaps in.
func TestARefusedPayoutAccountChangeKeepsTheVerifiedAccount(t *testing.T) {
	r := newPayoutRig(t, "keep")
	ctx := context.Background()
	r.verified(t)

	// A new account at another bank is checked beside the verified one, which stays in use.
	mistyped := r.submit(t, "057", "9999999990")
	pa := r.account(t)
	if pa.KYCState != "verified" || deref(pa.ProviderRef) != "RCP_old" || deref(pa.BankCode) != "058" || deref(pa.AccountLast4) != "6789" ||
		deref(pa.AccountName) != "ADA DESIGNS" || pa.Attempt == nil || pa.Attempt.State != "checking" || deref(pa.Attempt.AccountLast4) != "9990" ||
		deref(pa.Attempt.BankCode) != "057" {
		t.Fatalf("while the new account is checked: %+v %+v", pa, pa.Attempt)
	}
	r.refuse(t, mistyped, "name_mismatch")
	pa = r.account(t)
	if pa.KYCState != "verified" || deref(pa.ProviderRef) != "RCP_old" || deref(pa.AccountLast4) != "6789" || deref(pa.AccountName) != "ADA DESIGNS" ||
		deref(pa.BankCode) != "058" || pa.Reason != nil || pa.Attempt == nil || pa.Attempt.State != "refused" || deref(pa.Attempt.Reason) != "name_mismatch" ||
		pa.Attempt.AccountLast4 != nil {
		t.Fatalf("a refused change keeps the verified account and shows why: %+v %+v", pa, pa.Attempt)
	}
	in := r.in
	in.Fabric, in.Colour = "Aso Oke", "Rose"
	if _, err := r.e.s.CreateRequest(ctx, r.customer, r.post, in); err != nil {
		t.Fatalf("the designer still takes requests: %v", err)
	}

	// A new attempt clears the refusal; verified, it swaps the new bank, account and recipient in.
	fixed := r.submit(t, "057", "1112223334")
	if pa := r.account(t); pa.Attempt == nil || pa.Attempt.State != "checking" || pa.Attempt.Reason != nil {
		t.Fatalf("a new attempt replaces the refusal: %+v", pa.Attempt)
	}
	r.verify(t, fixed, "RCP_new", "ADA NEW", "Zenith Bank", "3334")
	pa = r.account(t)
	if pa.KYCState != "verified" || deref(pa.ProviderRef) != "RCP_new" || deref(pa.AccountLast4) != "3334" || deref(pa.AccountName) != "ADA NEW" ||
		deref(pa.BankCode) != "057" || deref(pa.BankName) != "Zenith Bank" || pa.Attempt != nil {
		t.Fatalf("the verified attempt swaps in: %+v %+v", pa, pa.Attempt)
	}
}

// A verdict for an older attempt that arrives after a newer one was submitted changes nothing.
func TestALateVerdictForAnOlderPayoutAttemptChangesNothing(t *testing.T) {
	r := newPayoutRig(t, "late")
	r.verified(t)
	older := r.submit(t, "057", "2223334445")
	newer := r.submit(t, "057", "5556667778")
	r.verify(t, older, "RCP_older", "ADA OLDER", "Zenith Bank", "4445")
	pa := r.account(t)
	if deref(pa.ProviderRef) != "RCP_old" || deref(pa.BankCode) != "058" || pa.Attempt == nil || pa.Attempt.State != "checking" ||
		deref(pa.Attempt.AccountLast4) != "7778" {
		t.Fatalf("a late verified answer for the older attempt was applied: %+v %+v", pa, pa.Attempt)
	}
	r.refuse(t, older, "name_mismatch")
	if pa := r.account(t); pa.Attempt == nil || pa.Attempt.State != "checking" || deref(pa.ProviderRef) != "RCP_old" {
		t.Fatalf("a late refusal for the older attempt was applied: %+v %+v", pa, pa.Attempt)
	}
	r.verify(t, newer, "RCP_newer", "ADA NEWER", "Zenith Bank", "7778")
	if pa := r.account(t); deref(pa.ProviderRef) != "RCP_newer" || pa.Attempt != nil {
		t.Fatalf("the current attempt's answer applies: %+v", pa)
	}
}

// While a new account is checked, a payout still goes to the verified recipient.
func TestAPayoutDuringAPayoutAccountCheckGoesToTheVerifiedRecipient(t *testing.T) {
	r := newPayoutRig(t, "during")
	r.verified(t)
	r.submit(t, "057", "8889990001")
	id := insertPaymentOrder(t, r.e, r.customer, r.designer, "apr_during", "held", "shipped")
	r.e.outbox(t, kafka.EventOrdersTransition)
	if _, err := r.e.s.ConfirmDelivery(context.Background(), r.customer, id); err != nil {
		t.Fatal(err)
	}
	var to any
	for _, m := range r.e.outbox(t, kafka.EventOrdersTransition) {
		if m["request_id"] == id && m["to"] == "delivered" {
			to = m["payout_recipient"]
		}
	}
	if rec, _ := to.(map[string]any); rec["recipient_code"] != "RCP_old" {
		t.Fatalf("the payout goes to the verified recipient: %v", to)
	}
}

// A designer with no verified account is checked as before: pending with the new details, then none with the reason.
func TestAFirstPayoutAccountIsCheckedAsBefore(t *testing.T) {
	r := newPayoutRig(t, "first")
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error { // newOrderRig marks the designer verified; this one has no account yet
		_, err := tx.Exec(ctx, `UPDATE designer_profile SET kyc_state = 'none' WHERE id = $1`, *r.designer.DesignerID)
		return err
	})
	pa, err := r.e.s.SubmitPayoutAccount(context.Background(), r.designer, "058", "0123456789")
	if err != nil || pa.KYCState != "pending" || deref(pa.AccountLast4) != "6789" || deref(pa.BankCode) != "058" || pa.ProviderRef != nil || pa.Attempt != nil {
		t.Fatalf("pending with the new details: %v %+v", err, pa)
	}
	sent := r.e.outbox(t, kafka.EventPayoutsRecipient)
	r.refuse(t, sent[0]["attempt_id"].(string), "name_mismatch")
	pa = r.account(t)
	if pa.KYCState != "none" || deref(pa.Reason) != "name_mismatch" || pa.ProviderRef != nil || pa.Attempt != nil {
		t.Fatalf("refused: none with the reason: %+v", pa)
	}
}

// Attempt columns left on a designer who is not verified (an attempt a revision before 0146 started in the main
// columns, or a rollback) are stale: the page ignores them and a verdict is applied from the main columns.
func TestStaleAttemptColumnsOnAnUnverifiedDesignerAreIgnored(t *testing.T) {
	for _, verdict := range []string{"refused", "verified"} {
		t.Run(verdict, func(t *testing.T) {
			r := newPayoutRig(t, "stale"+verdict)
			attempt := uuid.NewString()
			// As the old revision starts an attempt: pending, the new details in the main columns; stale attempt columns stay.
			r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
				_, err := tx.Exec(ctx, `UPDATE designer_profile SET kyc_state = 'pending', payout_attempt_id = $2, bank_code = '058',
					bank_name = 'Guaranty Trust Bank', account_last4 = '6789', recipient_code = NULL, account_name = NULL,
					payout_attempt_bank_code = '057', payout_attempt_bank_name = 'Zenith Bank', payout_attempt_last4 = '0000',
					payout_attempt_reason = 'name_mismatch' WHERE id = $1`, *r.designer.DesignerID, attempt)
				return err
			})
			if pa := r.account(t); pa.KYCState != "pending" || pa.Attempt != nil {
				t.Fatalf("stale attempt columns show on the page: %+v %+v", pa, pa.Attempt)
			}
			if verdict == "refused" {
				r.refuse(t, attempt, "account_invalid")
			} else {
				r.verify(t, attempt, "RCP_main", "ADA MAIN", "Guaranty Trust Bank", "6789")
			}
			pa := r.account(t)
			want := map[string]bool{"refused": pa.KYCState == "none" && deref(pa.Reason) == "account_invalid" && pa.ProviderRef == nil,
				"verified": pa.KYCState == "verified" && deref(pa.ProviderRef) == "RCP_main" && deref(pa.AccountName) == "ADA MAIN"}[verdict]
			if !want || deref(pa.BankCode) != "058" || deref(pa.AccountLast4) != "6789" || pa.Attempt != nil {
				t.Fatalf("%s from the main columns: %+v %+v", verdict, pa, pa.Attempt)
			}
			var left int
			r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
				return tx.QueryRow(ctx, `SELECT num_nonnulls(payout_attempt_bank_code, payout_attempt_bank_name, payout_attempt_last4) FROM designer_profile WHERE id = $1`,
					*r.designer.DesignerID).Scan(&left)
			})
			if left != 0 {
				t.Fatalf("the verdict left %d stale attempt columns", left)
			}
		})
	}
}
