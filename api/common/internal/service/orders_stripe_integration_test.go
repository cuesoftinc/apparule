package service_test

import (
	"context"
	"fmt"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
)

// stripeOrders is the order flow with only Stripe configured: designers are in
// the United States and every order settles in dollars through hosted Checkout.
func stripeOrders(t *testing.T) (*env, *providerStub) {
	t.Helper()
	e := setup(t)
	// Only Stripe is configured, so the designers are in the United States: charged and paid in dollars.
	testPayoutCountry = "US"
	t.Cleanup(func() { testPayoutCountry = "NG" })
	stub := newProviderStub()
	e.s.StripeHTTPClient = &http.Client{Transport: stub}
	e.s.Config.Ads.Stripe = config.Stripe{SecretKey: "sk_test_orders", WebhookSecret: stripeWebhookSecret, APIBase: "https://api.stripe.test"}
	e.s.Config.Ads.PublicWebURL = "https://apparule.test"
	return e, stub
}

func TestOrderPaysThroughStripeCheckoutAndSettlesOnce(t *testing.T) {
	e, stub := stripeOrders(t)
	ctx := context.Background()
	designer := e.signIn(t, "uid-stripe-designer", "stripe-designer@example.com")
	if _, err := enableAdultDesigner(e.s, ctx, designer, "Stripe Test Designer", ""); err != nil {
		t.Fatal(err)
	}
	designer = e.refresh(t, designer)
	customer := e.signIn(t, "uid-stripe-customer", "stripe-customer@example.com")
	orderID := insertPaymentOrder(t, e, customer, designer, "apr_seed_1", "pending", "quoted")

	paid, err := e.s.Pay(ctx, customer, orderID)
	if err != nil || paid.Checkout == nil {
		t.Fatalf("pay: %v %+v", err, paid)
	}
	c := paid.Checkout
	if c.Provider != "stripe" || c.AmountCents != 1000 || c.Currency != "USD" || !strings.HasPrefix(c.URL, "https://checkout.stripe.test/cs_test_apr_") || c.PublicKey != "" {
		t.Fatalf("the checkout: %+v", c)
	}
	if n := stub.sessionCount(); n != 1 {
		t.Fatalf("%d sessions after one pay", n)
	}

	// Nothing is paid yet: the verify call says so and hands nothing over.
	if got, err := e.s.VerifyPayment(ctx, customer, orderID, c.Reference, false); err != nil || got != "pending" {
		t.Fatalf("verify before payment: %q %v", got, err)
	}
	if n := len(e.outbox(t, kafka.EventPaymentsProviderEvent)); n != 0 {
		t.Fatalf("%d provider events before payment", n)
	}

	stub.pay(c.Reference)
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE payment_attempt SET last_verification_at = NULL WHERE reference = $1`, c.Reference)
		return err
	})
	if got, err := e.s.VerifyPayment(ctx, customer, orderID, c.Reference, false); err != nil || got != "verification_started" {
		t.Fatalf("verify after payment: %q %v", got, err)
	}
	// The webhook for the same session arrives after the verify: stored once.
	session := "cs_test_" + c.Reference
	event := fmt.Sprintf(`{"id":"evt_1","type":"checkout.session.completed","data":{"object":{"id":%q,"status":"complete","payment_status":"paid","amount_total":1000,"currency":"usd","client_reference_id":%q,"payment_intent":"pi_%s","livemode":false}}}`, session, c.Reference, session)
	if err := e.s.ReceiveStripeWebhook(ctx, []byte(event), stripeSignature([]byte(event), stripeWebhookSecret, time.Now())); err != nil {
		t.Fatal(err)
	}
	events := e.outbox(t, kafka.EventPaymentsProviderEvent)
	if len(events) != 1 || events[0]["provider"] != "stripe" {
		t.Fatalf("a verified payment and its webhook reached commerce %d times", len(events))
	}
	order, _ := events[0]["order"].(map[string]any)
	payment, _ := order["payment"].(map[string]any)
	payload, _ := events[0]["payload"].(map[string]any)
	if order["request_id"] != orderID || order["reference"] != c.Reference || payment["amount"] != float64(1000) ||
		payload["provider_ref"] != "pi_"+session || payload["amount"] != float64(1000) || payload["status"] != "success" {
		t.Fatalf("what commerce is handed: %v", events[0])
	}

	// commerce's decision settles the order; a later transition names Stripe
	// as the provider, so a refund goes back the same way.
	e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "kind": "charge_settled", "request_id": orderID,
		"provider_event_id": events[0]["provider_event_id"], "reference": c.Reference, "provider_ref": "pi_" + session,
		"amount": map[string]any{"amount": 1000, "currency": "USD"}, "fee": map[string]any{"amount": 100, "currency": "USD"},
		"ledger": []map[string]any{{"account": "escrow", "amount": 1000}, {"account": "customer_funds", "amount": -1000}}}, e.s.OnPaymentOutcome)
	if _, err := e.s.SetStatus(ctx, designer, orderID, "in_progress", nil, nil); err != nil {
		t.Fatal(err)
	}
	var moved map[string]any
	for _, m := range e.outbox(t, kafka.EventOrdersTransition) {
		if m["to"] == "in_progress" {
			moved = m
		}
	}
	pay, _ := moved["payment"].(map[string]any)
	if pay["provider"] != "stripe" || pay["provider_transaction_id"] != "pi_"+session {
		t.Fatalf("the transition names %v", moved)
	}
}

// A dollar order is paid through Stripe and settles: the provider event, the
// outcome and the transition carry USD and pass the contract (outbox validates).
func TestADollarOrderPaysThroughStripeCheckoutAndSettlesEndToEnd(t *testing.T) {
	e, stub := stripeOrders(t)
	ctx := context.Background()
	designer := e.signIn(t, "uid-usd-designer", "usd-designer@example.com")
	if _, err := enableAdultDesigner(e.s, ctx, designer, "Stripe Test Designer", ""); err != nil {
		t.Fatal(err)
	}
	designer = e.refresh(t, designer)
	customer := e.signIn(t, "uid-usd-customer", "usd-customer@example.com")
	orderID := insertPaymentOrderIn(t, e, customer, designer, "apr_seed_usd", "pending", "quoted", "USD")

	paid, err := e.s.Pay(ctx, customer, orderID)
	if err != nil || paid.Checkout == nil {
		t.Fatalf("pay: %v %+v", err, paid)
	}
	c := paid.Checkout
	if c.Provider != "stripe" || c.AmountCents != 1000 || c.Currency != "USD" || !strings.HasPrefix(c.URL, "https://checkout.stripe.test/cs_test_apr_") || c.PublicKey != "" {
		t.Fatalf("the checkout: %+v", c)
	}
	if n := stub.sessionCount(); n != 1 {
		t.Fatalf("%d sessions after one pay", n)
	}

	// Nothing is paid yet: the verify call says so and hands nothing over.
	if got, err := e.s.VerifyPayment(ctx, customer, orderID, c.Reference, false); err != nil || got != "pending" {
		t.Fatalf("verify before payment: %q %v", got, err)
	}
	if n := len(e.outbox(t, kafka.EventPaymentsProviderEvent)); n != 0 {
		t.Fatalf("%d provider events before payment", n)
	}

	stub.pay(c.Reference)
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE payment_attempt SET last_verification_at = NULL WHERE reference = $1`, c.Reference)
		return err
	})
	if got, err := e.s.VerifyPayment(ctx, customer, orderID, c.Reference, false); err != nil || got != "verification_started" {
		t.Fatalf("verify after payment: %q %v", got, err)
	}
	// The webhook for the same session arrives after the verify: stored once.
	session := "cs_test_" + c.Reference
	event := fmt.Sprintf(`{"id":"evt_1","type":"checkout.session.completed","data":{"object":{"id":%q,"status":"complete","payment_status":"paid","amount_total":1000,"currency":"usd","client_reference_id":%q,"payment_intent":"pi_%s","livemode":false}}}`, session, c.Reference, session)
	if err := e.s.ReceiveStripeWebhook(ctx, []byte(event), stripeSignature([]byte(event), stripeWebhookSecret, time.Now())); err != nil {
		t.Fatal(err)
	}
	events := e.outbox(t, kafka.EventPaymentsProviderEvent)
	if len(events) != 1 || events[0]["provider"] != "stripe" {
		t.Fatalf("a verified payment and its webhook reached commerce %d times", len(events))
	}
	order, _ := events[0]["order"].(map[string]any)
	payment, _ := order["payment"].(map[string]any)
	payload, _ := events[0]["payload"].(map[string]any)
	if order["request_id"] != orderID || order["reference"] != c.Reference || payment["amount"] != float64(1000) ||
		payload["provider_ref"] != "pi_"+session || payload["amount"] != float64(1000) || payload["status"] != "success" {
		t.Fatalf("what commerce is handed: %v", events[0])
	}

	// commerce's decision settles the order; a later transition names Stripe
	// as the provider, so a refund goes back the same way.
	e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "kind": "charge_settled", "request_id": orderID,
		"provider_event_id": events[0]["provider_event_id"], "reference": c.Reference, "provider_ref": "pi_" + session,
		"amount": map[string]any{"amount": 1000, "currency": "USD"}, "fee": map[string]any{"amount": 100, "currency": "USD"},
		"ledger": []map[string]any{{"account": "escrow", "amount": 1000}, {"account": "customer_funds", "amount": -1000}}}, e.s.OnPaymentOutcome)
	if _, err := e.s.SetStatus(ctx, designer, orderID, "in_progress", nil, nil); err != nil {
		t.Fatal(err)
	}
	var moved map[string]any
	for _, m := range e.outbox(t, kafka.EventOrdersTransition) {
		if m["to"] == "in_progress" {
			moved = m
		}
	}
	pay, _ := moved["payment"].(map[string]any)
	if pay["provider"] != "stripe" || pay["provider_transaction_id"] != "pi_"+session {
		t.Fatalf("the transition names %v", moved)
	}
}

func TestOrderStripeWebhookSettlesWithoutAVerify(t *testing.T) {
	e, _ := stripeOrders(t)
	ctx := context.Background()
	designer := e.signIn(t, "uid-stripe-designer2", "stripe-designer2@example.com")
	if _, err := enableAdultDesigner(e.s, ctx, designer, "Stripe Test Designer", ""); err != nil {
		t.Fatal(err)
	}
	designer = e.refresh(t, designer)
	customer := e.signIn(t, "uid-stripe-customer2", "stripe-customer2@example.com")
	orderID := insertPaymentOrder(t, e, customer, designer, "apr_seed_2", "pending", "quoted")
	paid, err := e.s.Pay(ctx, customer, orderID)
	if err != nil {
		t.Fatal(err)
	}
	ref := paid.Checkout.Reference
	event := fmt.Sprintf(`{"id":"evt_2","type":"checkout.session.completed","data":{"object":{"id":"cs_test_%s","status":"complete","payment_status":"paid","amount_total":1000,"currency":"usd","client_reference_id":%q,"payment_intent":"pi_2","livemode":false}}}`, ref, ref)
	if err := e.s.ReceiveStripeWebhook(ctx, []byte(event), stripeSignature([]byte(event), "whsec_wrong", time.Now())); err == nil {
		t.Fatal("a wrong signature was accepted")
	}
	if n := len(e.outbox(t, kafka.EventPaymentsProviderEvent)); n != 0 {
		t.Fatal("a refused webhook reached commerce")
	}
	for range 2 {
		if err := e.s.ReceiveStripeWebhook(ctx, []byte(event), stripeSignature([]byte(event), stripeWebhookSecret, time.Now())); err != nil {
			t.Fatal(err)
		}
	}
	events := e.outbox(t, kafka.EventPaymentsProviderEvent)
	if len(events) != 1 || events[0]["order"] == nil {
		t.Fatalf("a signed webhook, redelivered, reached commerce %d times: %v", len(events), events)
	}
	// A session that names no order is stored and goes no further.
	stranger := `{"id":"evt_3","type":"checkout.session.completed","data":{"object":{"id":"cs_x","payment_status":"paid","amount_total":1000,"currency":"usd","client_reference_id":"apr_unknown_1","payment_intent":"pi_3"}}}`
	if err := e.s.ReceiveStripeWebhook(ctx, []byte(stranger), stripeSignature([]byte(stranger), stripeWebhookSecret, time.Now())); err != nil {
		t.Fatal(err)
	}
	for _, m := range e.outbox(t, kafka.EventPaymentsProviderEvent) {
		if m["order"] != nil {
			t.Fatalf("an unknown reference named an order: %v", m)
		}
	}
}

func TestOrderStripeIsNotConfiguredAnswers503(t *testing.T) {
	e := setup(t)
	e.s.Config.Paystack.PublicKey = ""
	ctx := context.Background()
	designer := e.signIn(t, "uid-stripe-designer3", "stripe-designer3@example.com")
	if _, err := enableAdultDesigner(e.s, ctx, designer, "Stripe Test Designer", ""); err != nil {
		t.Fatal(err)
	}
	designer = e.refresh(t, designer)
	customer := e.signIn(t, "uid-stripe-customer3", "stripe-customer3@example.com")
	orderID := insertPaymentOrder(t, e, customer, designer, "apr_seed_3", "pending", "quoted")
	if _, err := e.s.Pay(ctx, customer, orderID); code(err) != "provider_unavailable" {
		t.Fatalf("pay with no provider: %v", err)
	}
}

func TestEarningsTotalsAreInTheNewestPaymentsCurrency(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	designer := e.signIn(t, "uid-earn-designer", "earn-designer@example.com")
	if _, err := enableAdultDesigner(e.s, ctx, designer, "Earnings Designer", ""); err != nil {
		t.Fatal(err)
	}
	designer = e.refresh(t, designer)
	customer := e.signIn(t, "uid-earn-customer", "earn-customer@example.com")
	ghs := insertPaymentOrder(t, e, customer, designer, "apr_earn_ghs", "released", "delivered")
	ngn := insertPaymentOrder(t, e, customer, designer, "apr_earn_ngn", "released", "delivered")
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `UPDATE payment SET currency = 'GHS', amount_cents = 65000, platform_fee_cents = 6500, created_at = now() - interval '2 days' WHERE request_id = $1`, ghs); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, `UPDATE payment SET amount_cents = 4000000, platform_fee_cents = 400000 WHERE request_id = $1`, ngn)
		return err
	})
	earn, err := e.s.Earnings(ctx, designer)
	if err != nil {
		t.Fatal(err)
	}
	if earn.Currency != "NGN" || earn.BalanceCents != 3_600_000 || len(earn.Transactions) != 4 {
		t.Fatalf("a naira headline holds only naira: %+v", earn)
	}
	var other int
	for _, tx := range earn.Transactions {
		if tx.Currency == "GHS" {
			other++
		}
	}
	if other != 2 {
		t.Fatalf("the cedi rows keep their own currency: %+v", earn.Transactions)
	}
}
