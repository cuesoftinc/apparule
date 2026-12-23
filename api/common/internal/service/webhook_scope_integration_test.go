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
