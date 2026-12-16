package service_test

import (
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
)

// Paystack's merchant account may not take a currency the app sells in. It
// answers with the code unsupported_currency, and the checkout moves to Stripe
// instead of failing: orders, ads and tickets share that rule.

func TestAnOrderPaystackRefusesTheCurrencyOfPaysThroughStripe(t *testing.T) {
	m := newMoneyRig(t, true)
	m.s.Config.Ads.PaystackCurrencies = []string{"NGN", "USD"} // routed to Paystack first
	id := m.order(t, "apr_fallback_1", "quoted", "USD")
	m.stub.refuseCurrency = true

	r := m.must(t, m.call(t, m.buyer, "POST", "/requests/"+id+"/pay", nil, "Idempotency-Key", "k-fb-1"), 200)
	if r.str("checkout", "provider") != "stripe" || r.str("checkout", "currency") != "USD" ||
		!strings.HasPrefix(r.str("checkout", "url"), "https://checkout.stripe.test/") || m.stub.sessionCount() != 1 {
		t.Fatalf("a USD order Paystack refuses must end on Stripe: %s", r.Raw)
	}
	// The Paystack attempt was let go and Stripe got a new reference; the order is held by the live one.
	if got := m.text(t, `SELECT provider FROM payment WHERE request_id = $1`, id); got != "stripe" {
		t.Fatalf("the payment names %q", got)
	}
	if n := m.count(t, `SELECT count(*) FROM payment_attempt WHERE request_id = $1`, id); n != 3 {
		t.Fatalf("%d attempts: the seed, the Paystack one and the Stripe one", n)
	}
	if ref := r.str("checkout", "reference"); !strings.HasSuffix(ref, "_3") {
		t.Fatalf("Stripe must get a fresh reference, got %s", ref)
	}
	if rq := m.requote(t, id); rq.Status != 409 {
		t.Fatalf("the Stripe checkout holds the order: %d %s", rq.Status, rq.Raw)
	}
}

func TestOnlyPaystacksErrorCodeMovesACheckoutToStripe(t *testing.T) {
	m := newMoneyRig(t, true)
	m.s.Config.Ads.PaystackCurrencies = []string{"NGN", "USD"}
	id := m.order(t, "apr_fallback_2", "quoted", "USD")
	// A 400 without the code, even one whose text talks about the currency, is a plain refusal.
	m.stub.refusePaystack = true
	r := m.call(t, m.buyer, "POST", "/requests/"+id+"/pay", nil, "Idempotency-Key", "k-fb-2")
	if r.Status != 502 || m.stub.sessionCount() != 0 {
		t.Fatalf("a refusal without the code: %d %s", r.Status, r.Raw)
	}
	m.must(t, m.requote(t, id), 200)
}

func TestWithoutStripeAnUnsupportedCurrencyStillFreesTheOrder(t *testing.T) {
	m := newMoneyRig(t, true)
	m.s.Config.Ads.PaystackCurrencies = []string{"NGN", "USD"}
	m.s.Config.Ads.Stripe.SecretKey = ""
	id := m.order(t, "apr_fallback_3", "quoted", "USD")
	m.stub.refuseCurrency = true
	if r := m.call(t, m.buyer, "POST", "/requests/"+id+"/pay", nil, "Idempotency-Key", "k-fb-3"); r.Status != 502 {
		t.Fatalf("no Stripe to fall back to: %d %s", r.Status, r.Raw)
	}
	m.must(t, m.requote(t, id), 200)
}

func TestAnAdChargePaystackRefusesTheCurrencyOfMovesToStripe(t *testing.T) {
	a := adsSetup(t)
	a.withStripe()
	d := a.designer(t)
	post := a.post(t, d, "Linen shirt")
	id := a.approved(t, d, campaignBody(post, map[string]any{"currency": "USD", "budget_minor": 20000}))
	a.provider.refuseCurrency = true
	co := a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+id+"/pay", nil, "Idempotency-Key", "k-fb-ad"), 200)
	if co.str("checkout", "provider") != "stripe" || !strings.HasPrefix(co.str("checkout", "url"), "https://checkout.stripe.test/") {
		t.Fatalf("an ad Paystack refuses must end on Stripe: %s", co.Raw)
	}
	ref := co.str("checkout", "reference")
	if got := a.text(t, `SELECT provider FROM ad_charge WHERE reference = $1`, ref); got != "stripe" {
		t.Fatalf("the charge names %q", got)
	}
	// It is paid and verified as any Stripe charge.
	a.provider.pay(ref)
	a.sql(t, `UPDATE ad_charge SET last_verification_at = NULL WHERE reference = $1`, ref)
	if got := a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+id+"/verify-payment", map[string]any{"reference": ref}), 200).str("status"); got != "verification_started" {
		t.Fatalf("verify after payment: %s", got)
	}
}

func TestATicketOrderPaystackRefusesTheCurrencyOfMovesToStripe(t *testing.T) {
	e := socialSetup(t)
	bank := newTicketBank(e)
	e.s.StripeHTTPClient = &http.Client{Transport: bank}
	e.s.Config.Ads.Stripe = config.Stripe{SecretKey: "sk_test_tickets", WebhookSecret: stripeWebhookSecret, APIBase: "https://api.stripe.test"}
	e.s.Config.Ads.PaystackCurrencies = []string{"NGN", "USD"} // dollars go to Paystack first
	e.s.Config.Ads.PublicWebURL = "https://apparule.test"
	org := e.organiser(t, "host", true)
	buyer := e.shopper(t, "buyer")
	id := e.publishedEvent(t, org, e.clock.now().Add(72*time.Hour), nil)
	r := e.call(t, org, "POST", "/events/"+id+"/ticket-tiers", map[string]any{"name": "Dollar", "price_minor": 5000, "currency": "USD", "quantity": 2})
	if r.Status != 201 {
		t.Fatalf("tier: %d %s", r.Status, r.Body)
	}
	tier := r.json(t)["id"].(string)
	bank.refuseCurrency = true
	r = e.call(t, buyer, "POST", "/events/"+id+"/tickets/checkout", map[string]any{"tier_id": tier, "quantity": 1})
	if r.Status != 201 {
		t.Fatalf("checkout: %d %s", r.Status, r.Body)
	}
	order, checkout := r.json(t)["order"].(map[string]any), r.json(t)["checkout"].(map[string]any)
	if checkout["provider"] != "stripe" || !strings.HasPrefix(checkout["url"].(string), "https://checkout.stripe.test/") {
		t.Fatalf("a ticket order Paystack refuses must end on Stripe: %v", checkout)
	}
	if got := e.text(t, `SELECT provider FROM ticket_order WHERE id = $1`, order["id"]); got != "stripe" {
		t.Fatalf("the order names %q", got)
	}
}
