package service_test

import (
	"context"
	"crypto/hmac"
	"crypto/sha512"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func legacySign(body []byte) string {
	mac := hmac.New(sha512.New, []byte(paystackSecret))
	mac.Write(body)
	return hex.EncodeToString(mac.Sum(nil))
}

func signingSecretHeader(secret string, body []byte) string {
	ts := time.Now().Unix()
	mac := hmac.New(sha512.New, []byte(secret))
	fmt.Fprintf(mac, "%d.", ts)
	mac.Write(body)
	return fmt.Sprintf("t=%d,v1=k1:%s", ts, hex.EncodeToString(mac.Sum(nil)))
}

// stubPaystackTransfers answers GET /transfer/verify/{reference} with each reference's status, 404 for any other,
// and counts the lookups.
func (e *env) stubPaystackTransfers(statuses map[string]string) *int {
	calls := new(int)
	e.s.PaystackHTTPClient = &http.Client{Transport: verificationRoundTripper(func(r *http.Request) (*http.Response, error) {
		*calls++
		ref := strings.TrimPrefix(r.URL.Path, "/transfer/verify/")
		status, ok := statuses[ref]
		if !ok || !strings.HasPrefix(r.URL.Path, "/transfer/verify/") {
			return &http.Response{StatusCode: http.StatusNotFound, Body: io.NopCloser(strings.NewReader(`{"status":false}`)), Header: http.Header{}, Request: r}, nil
		}
		body := fmt.Sprintf(`{"status":true,"data":{"status":%q,"reference":%q}}`, status, ref)
		return &http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(body)), Header: http.Header{}, Request: r}, nil
	})}
	return calls
}

func (e *env) providerEvents(t *testing.T) int {
	var n int
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM provider_event`).Scan(&n)
	})
	return n
}

// The Paystack account is shared with other products, and Paystack sends every event to every URL: Apparule keeps
// only its own and answers the rest without storing, forwarding or alerting.
func TestWebhookIgnoresOtherProductsEventsOnTheSharedAccount(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	foreign := []string{
		`{"event":"charge.success","data":{"id":901,"reference":"T1234567890","status":"success","amount":5000,"currency":"NGN"}}`,
		`{"event":"charge.success","data":{"id":902,"reference":"","status":"success"}}`,
		`{"event":"transfer.success","data":{"reference":"settle_ayoni_1","transfer_code":"TRF_x"}}`,
		`{"event":"transfer.failed","data":{"reference":"","transfer_code":"TRF_y"}}`,
		`{"event":"refund.failed","data":{"id":5,"transaction_reference":"T1234567890"}}`,
		`{"event":"refund.processed","data":{"id":6,"transaction":{"id":901,"reference":"T1234567890"}}}`,
		`{"event":"refund.processed","data":{"id":7,"transaction":903}}`,
		`{"event":"charge.dispute.create","data":{"id":8,"transaction":{"id":904}}}`,
		`{"event":"subscription.create","data":{"subscription_code":"SUB_x"}}`,
		`{"event":"customeridentification.success","data":{"customer_code":"CUS_x"}}`,
	}
	for _, b := range foreign {
		if err := e.s.ReceiveWebhook(ctx, []byte(b), legacySign([]byte(b))); err != nil {
			t.Fatalf("%s: %v", b, err)
		}
	}
	if n := e.providerEvents(t); n != 0 {
		t.Fatalf("other products' events were stored: %d", n)
	}
	if out := e.outbox(t, kafka.EventPaymentsProviderEvent); len(out) != 0 {
		t.Fatalf("other products' events were forwarded: %d", len(out))
	}

	e.stubPaystackTransfers(map[string]string{"po_00000000000000000000000000000000": "failed"})
	// A refund Apparule made: Paystack's event names the refund by its own id and a uuid reference.
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO payment_outcome (outcome_id, kind, payload) VALUES (gen_random_uuid(), 'refund_issued', '{"provider_ref":"77001"}')`)
		return err
	})
	own := []string{
		`{"event":"refund.processed","data":{"id":77001,"reference":"0b8f2c1e-9d4a-4c55-8a3e-2f6b7d9e1a00","status":"processed","amount":500,"currency":"NGN"}}`,
		`{"event":"transfer.failed","data":{"reference":"po_00000000000000000000000000000000","transfer_code":"TRF_z"}}`,
		`{"event":"refund.failed","data":{"id":9,"transaction_reference":"apr_00000000000000000000000000000000_1"}}`,
	}
	for _, b := range own {
		if err := e.s.ReceiveWebhook(ctx, []byte(b), legacySign([]byte(b))); err != nil {
			t.Fatalf("%s: %v", b, err)
		}
	}
	if n := e.providerEvents(t); n != len(own) {
		t.Fatalf("Apparule's own events stored: %d, want %d", n, len(own))
	}
	if out := e.outbox(t, kafka.EventPaymentsProviderEvent); len(out) != len(own) {
		t.Fatalf("Apparule's own events forwarded: %d, want %d", len(out), len(own))
	}
}

func TestWebhookTakesTheSigningSecretAndTheLegacyHeaderOnlyWhileTheSecretKeyIsSet(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	e.s.Config.Paystack.WebhookSecrets = []string{"whsec_current", "whsec_previous"}
	e.stubPaystackTransfers(map[string]string{"po_11111111111111111111111111111111": "success", "po_22222222222222222222222222222222": "success",
		"po_33333333333333333333333333333333": "success"})
	body := []byte(`{"event":"transfer.success","data":{"reference":"po_11111111111111111111111111111111","transfer_code":"TRF_a"}}`)
	if err := e.s.ReceivePaystackWebhook(ctx, body, signingSecretHeader("whsec_previous", body), ""); err != nil {
		t.Fatalf("the previous signing secret is still accepted during a rotation: %v", err)
	}
	other := []byte(`{"event":"transfer.success","data":{"reference":"po_22222222222222222222222222222222","transfer_code":"TRF_b"}}`)
	if err := e.s.ReceivePaystackWebhook(ctx, other, signingSecretHeader("whsec_forged", other), ""); !errors.Is(err, service.ErrBadSignature) {
		t.Fatalf("an unknown signing secret must be refused: %v", err)
	}
	if err := e.s.ReceivePaystackWebhook(ctx, other, "", legacySign(other)); err != nil {
		t.Fatalf("the legacy header is accepted while the secret key is set: %v", err)
	}
	// The restricted key carries the API calls; with the secret key gone, the legacy header has nothing to verify with.
	e.s.Config.Paystack.APIKey, e.s.Config.Paystack.SecretKey = "rk_test_x", ""
	third := []byte(`{"event":"transfer.success","data":{"reference":"po_33333333333333333333333333333333","transfer_code":"TRF_c"}}`)
	if err := e.s.ReceivePaystackWebhook(ctx, third, "", legacySign(third)); !errors.Is(err, service.ErrBadSignature) {
		t.Fatalf("without the secret key, the legacy header must not verify: %v", err)
	}
	if n := e.providerEvents(t); n != 2 {
		t.Fatalf("stored %d events, want 2", n)
	}
}

// A signed charge.success is not taken at its word: Paystack's own answer decides, and an unanswered lookup is
// retried rather than settled.
func TestWebhookChargeSettlesOnlyOnPaystacksAnswer(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	var calls []string
	answer := "abandoned"
	e.s.PaystackHTTPClient = &http.Client{Transport: verificationRoundTripper(func(r *http.Request) (*http.Response, error) {
		calls = append(calls, r.URL.Path)
		if answer == "down" {
			return &http.Response{StatusCode: 502, Body: io.NopCloser(strings.NewReader("{}")), Header: http.Header{}, Request: r}, nil
		}
		body := fmt.Sprintf(`{"status":true,"data":{"id":5550001,"status":%q,"reference":"apr_claimed_1","amount":4500000,"currency":"NGN","domain":"test"}}`, answer)
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(body)), Header: http.Header{}, Request: r}, nil
	})}
	body := []byte(`{"event":"charge.success","data":{"id":5550001,"reference":"apr_claimed_1","status":"success","amount":4500000,"currency":"NGN"}}`)
	if err := e.s.ReceiveWebhook(ctx, body, legacySign(body)); err != nil {
		t.Fatal(err)
	}
	if len(calls) != 1 || calls[0] != "/transaction/verify/apr_claimed_1" {
		t.Fatalf("Paystack was not asked: %v", calls)
	}
	if n := e.providerEvents(t); n != 0 {
		t.Fatalf("a charge Paystack calls abandoned was stored: %d", n)
	}
	if out := e.outbox(t, kafka.EventPaymentsProviderEvent); len(out) != 0 {
		t.Fatalf("a charge Paystack calls abandoned reached commerce: %v", out)
	}
	answer = "down"
	if err := e.s.ReceiveWebhook(ctx, body, legacySign(body)); err == nil {
		t.Fatal("an unanswered lookup must fail so Paystack delivers again")
	}
}

// A payout is marked paid, failed or reversed only on Paystack's own status for its transfer: a signed event whose
// claim Paystack doesn't confirm changes nothing, and a lookup a retry can't fix is acknowledged, not retried.
func TestWebhookTransferActsOnlyOnPaystacksStatus(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	calls := e.stubPaystackTransfers(map[string]string{"po_44444444444444444444444444444444": "pending"})
	forged := []string{
		`{"event":"transfer.success","data":{"reference":"po_44444444444444444444444444444444","transfer_code":"TRF_d"}}`,
		`{"event":"transfer.reversed","data":{"reference":"po_55555555555555555555555555555555","transfer_code":"TRF_e"}}`,
	}
	for _, b := range forged {
		if err := e.s.ReceiveWebhook(ctx, []byte(b), legacySign([]byte(b))); err != nil {
			t.Fatalf("%s: %v", b, err)
		}
	}
	if *calls != 2 {
		t.Fatalf("Paystack was asked %d times, want 2", *calls)
	}
	if n := e.providerEvents(t); n != 0 {
		t.Fatalf("an unconfirmed transfer event was stored: %d", n)
	}
	if out := e.outbox(t, kafka.EventPaymentsProviderEvent); len(out) != 0 {
		t.Fatalf("an unconfirmed transfer event reached commerce: %d", len(out))
	}

	// A key missing the transfer scope answers 403: acknowledged and raised, never retried for ever.
	e.s.PaystackHTTPClient = &http.Client{Transport: verificationRoundTripper(func(r *http.Request) (*http.Response, error) {
		return &http.Response{StatusCode: http.StatusForbidden, Body: io.NopCloser(strings.NewReader(`{"status":false}`)), Header: http.Header{}, Request: r}, nil
	})}
	if err := e.s.ReceiveWebhook(ctx, []byte(forged[0]), legacySign([]byte(forged[0]))); err != nil {
		t.Fatalf("a refused lookup must be acknowledged: %v", err)
	}
	// An outage is not: Paystack delivers again.
	e.s.PaystackHTTPClient = &http.Client{Transport: verificationRoundTripper(func(r *http.Request) (*http.Response, error) {
		return &http.Response{StatusCode: http.StatusBadGateway, Body: io.NopCloser(strings.NewReader(`{}`)), Header: http.Header{}, Request: r}, nil
	})}
	if err := e.s.ReceiveWebhook(ctx, []byte(forged[0]), legacySign([]byte(forged[0]))); err == nil {
		t.Fatal("an outage must fail so Paystack delivers again")
	}
	if n := e.providerEvents(t); n != 0 {
		t.Fatalf("stored %d events, want 0", n)
	}
}

// Paystack's lookup can lag its own event: a transfer.success for one of our payouts that the lookup still calls
// pending is failed so Paystack delivers it again, and kept once the lookup agrees. One that names no payout here is
// acknowledged.
func TestWebhookTransferForOurPayoutWaitsForPaystacksLookup(t *testing.T) {
	r := heldOrder(t, "lag1", "delivered")
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO payout (request_id, designer_id, amount_cents, currency, state)
			SELECT id, designer_id, 90000, 'NGN', 'pending' FROM request WHERE id = $1`, r.id)
		return err
	})
	e, ctx := r.e, context.Background()
	ref := "po_" + strings.ReplaceAll(r.id, "-", "") + "_1"
	statuses := map[string]string{ref: "pending"}
	e.stubPaystackTransfers(statuses)
	b := []byte(fmt.Sprintf(`{"event":"transfer.success","data":{"reference":%q,"transfer_code":"TRF_lag"}}`, ref))
	if err := e.s.ReceiveWebhook(ctx, b, legacySign(b)); err == nil {
		t.Fatal("a success Paystack's lookup doesn't show yet must be delivered again")
	}
	if n := e.providerEvents(t); n != 0 {
		t.Fatalf("stored %d events before Paystack agreed", n)
	}
	statuses[ref] = "success"
	if err := e.s.ReceiveWebhook(ctx, b, legacySign(b)); err != nil {
		t.Fatal(err)
	}
	if n := e.providerEvents(t); n != 1 {
		t.Fatalf("stored %d events once Paystack agreed, want 1", n)
	}
	// A stale success redelivered after Paystack reversed the transfer is acknowledged: no retry will change it.
	statuses[ref] = "reversed"
	if err := e.s.ReceiveWebhook(ctx, b, legacySign(b)); err != nil {
		t.Fatalf("a different final status is acknowledged: %v", err)
	}
	// A reversal can land while Paystack's lookup still says success: delivered again until the lookup agrees.
	statuses[ref] = "success"
	rev := []byte(fmt.Sprintf(`{"event":"transfer.reversed","data":{"reference":%q,"transfer_code":"TRF_lag"}}`, ref))
	if err := e.s.ReceiveWebhook(ctx, rev, legacySign(rev)); err == nil {
		t.Fatal("a reversal Paystack's lookup doesn't show yet must be delivered again")
	}
	if n := e.providerEvents(t); n != 1 {
		t.Fatalf("stored %d events before the reversal showed, want 1", n)
	}
	statuses[ref] = "reversed"
	if err := e.s.ReceiveWebhook(ctx, rev, legacySign(rev)); err != nil {
		t.Fatal(err)
	}
	if n := e.providerEvents(t); n != 2 {
		t.Fatalf("stored %d events once the reversal showed, want 2", n)
	}
	unknown := []byte(`{"event":"transfer.success","data":{"reference":"po_99999999999999999999999999999999","transfer_code":"TRF_u"}}`)
	if err := e.s.ReceiveWebhook(ctx, unknown, legacySign(unknown)); err != nil {
		t.Fatalf("a transfer naming no payout here is acknowledged: %v", err)
	}
}

// A refund of an ad charge is recorded as ad_refund_issued; Paystack's event naming only that refund's id is ours.
func TestWebhookAdRefundByIDIsOurs(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO payment_outcome (outcome_id, kind, payload) VALUES (gen_random_uuid(), 'ad_refund_issued', '{"provider_ref":"88001"}')`)
		return err
	})
	b := []byte(`{"event":"refund.failed","data":{"id":88001,"reference":"6c1e2f3a-9d4a-4c55-8a3e-2f6b7d9e1a00","status":"failed"}}`)
	if err := e.s.ReceiveWebhook(ctx, b, legacySign(b)); err != nil {
		t.Fatal(err)
	}
	if n := e.providerEvents(t); n != 1 {
		t.Fatalf("an ad refund's event stored %d times, want 1", n)
	}
}

// A paid adc_ charge with no campaign charge here keeps nothing, so a later delivery or the sweep can still settle it.
func TestWebhookUnmatchedAdChargeLeavesNoRecord(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	e.s.PaystackHTTPClient = &http.Client{Transport: verificationRoundTripper(func(r *http.Request) (*http.Response, error) {
		body := `{"status":true,"data":{"id":5550077,"status":"success","reference":"adc_nothing_here","amount":5000000,"currency":"NGN","domain":"test"}}`
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(body)), Header: http.Header{}, Request: r}, nil
	})}
	b := []byte(`{"event":"charge.success","data":{"id":5550077,"reference":"adc_nothing_here","status":"success"}}`)
	if err := e.s.ReceiveWebhook(ctx, b, legacySign(b)); err != nil {
		t.Fatalf("an unmatched paid charge is acknowledged and raised: %v", err)
	}
	if n := e.providerEvents(t); n != 0 {
		t.Fatalf("an unmatched ad charge left %d records", n)
	}
}
