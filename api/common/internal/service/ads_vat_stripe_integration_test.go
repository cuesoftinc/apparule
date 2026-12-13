package service_test

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
)

func stripeSignature(body []byte, secret string, at time.Time) string {
	ts := fmt.Sprint(at.Unix())
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write([]byte(ts + "."))
	mac.Write(body)
	return "t=" + ts + ",v1=" + hex.EncodeToString(mac.Sum(nil))
}

func (a *adsEnv) stripeHook(t *testing.T, body string, signature string) int {
	t.Helper()
	req, _ := http.NewRequest(http.MethodPost, a.srv.URL+"/webhooks/payments", strings.NewReader(body))
	req.Header.Set("Stripe-Signature", signature)
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	return resp.StatusCode
}

func TestAdsVatIsAddedOnTopForNigeriaAndZeroRatedAbroad(t *testing.T) {
	a := adsSetup(t)
	post := ""
	ng, uk := a.designer(t), a.designer(t)
	a.sql(t, `UPDATE account SET profile_location = '{"city":"Lagos","state":"Lagos","country":"NG"}' WHERE id = $1`, ng.AccountID)
	a.sql(t, `UPDATE account SET profile_location = '{"city":"London","state":"","country":"GB"}' WHERE id = $1`, uk.AccountID)
	post = a.post(t, ng, "Adire")
	r := a.must(t, a.call(t, ng, "POST", "/ads/campaigns", campaignBody(post, map[string]any{"budget_minor": 3200000})), 201)
	if r.num("vat", "rate_bps") != 750 || r.num("vat", "amount_minor") != 240000 || r.num("total_minor") != 3440000 || !strings.Contains(r.str("vat", "reason"), "Nigeria") {
		t.Fatalf("a Nigerian advertiser: %s", r.Raw)
	}
	ukPost := a.post(t, uk, "Tweed coat")
	r = a.must(t, a.call(t, uk, "POST", "/ads/campaigns", campaignBody(ukPost, map[string]any{"currency": "GBP", "budget_minor": 20000})), 201)
	if r.num("vat", "rate_bps") != 0 || r.num("vat", "amount_minor") != 0 || r.num("total_minor") != 20000 || !strings.Contains(r.str("vat", "reason"), "Zero-rated") {
		t.Fatalf("an advertiser outside Nigeria: %s", r.Raw)
	}
	// The estimate shows the same VAT line before anything is made.
	est := a.must(t, a.call(t, ng, "POST", "/ads/estimate", map[string]any{
		"placements": []string{"feed"}, "audience": map[string]any{"kind": "everyone"}, "budget_minor": 3200000, "currency": "NGN",
		"starts_at": time.Now().Add(3 * time.Hour).UTC().Format(time.RFC3339), "ends_at": time.Now().Add(5 * 24 * time.Hour).UTC().Format(time.RFC3339),
	}), 200)
	if est.num("vat", "amount_minor") != 240000 || est.num("total_minor") != 3440000 {
		t.Fatalf("estimate: %s", est.Raw)
	}
}

func TestAdsReceiptCarriesTheVatAsItsOwnLine(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	post := a.post(t, d, "Agbada")
	id := a.running(t, d, campaignBody(post, map[string]any{"budget_minor": 3200000}))
	r := a.must(t, a.call(t, d, "GET", "/ads/receipts", nil), 200)
	items := r.items(t)
	if len(items) != 1 {
		t.Fatalf("receipts: %s", r.Raw)
	}
	rc := items[0]
	vat, _ := rc["vat"].(map[string]any)
	if rc["amount_minor"] != float64(3200000) || vat["amount_minor"] != float64(240000) || vat["rate_bps"] != float64(750) || rc["campaign_name"] != "Aso oke launch" || rc["campaign_id"] != id {
		t.Fatalf("receipt: %v", rc)
	}
	if n := a.count(t, `SELECT coalesce(sum(amount), 0) FROM ledger_entry WHERE campaign_id = $1 AND account = 'vat_payable'`, id); n != 240000 {
		t.Fatalf("vat_payable %d, want 240000", n)
	}
}

func TestAdsStripeChargePaysThroughHostedCheckout(t *testing.T) {
	a := adsSetup(t)
	a.withStripe()
	d := a.designer(t)
	post := a.post(t, d, "Tweed coat")
	id := a.approved(t, d, campaignBody(post, map[string]any{"currency": "GBP", "budget_minor": 20000}))
	co := a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+id+"/pay", nil, "Idempotency-Key", "k1"), 200)
	ref := co.str("checkout", "reference")
	if co.str("checkout", "provider") != "stripe" || co.num("checkout", "amount_minor") != 21500 || !strings.HasPrefix(co.str("checkout", "url"), "https://checkout.stripe.test/") {
		t.Fatalf("stripe checkout: %s", co.Raw)
	}
	again := a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+id+"/pay", nil, "Idempotency-Key", "k1"), 200)
	if again.str("checkout", "url") != co.str("checkout", "url") || a.provider.sessionCount() != 1 {
		t.Fatalf("the same key made a second session: %s", again.Raw)
	}
	// Nothing is paid yet: the verify call says so and hands nothing over.
	if got := a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+id+"/verify-payment", map[string]any{"reference": ref}), 200).str("status"); got != "pending" {
		t.Fatalf("verify before payment: %s", got)
	}
	if n := len(a.outbox(t, kafka.EventPaymentsProviderEvent)); n != 0 {
		t.Fatalf("%d provider events before payment", n)
	}
	a.provider.pay(ref)
	a.sql(t, `UPDATE ad_charge SET last_verification_at = NULL WHERE reference = $1`, ref)
	if got := a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+id+"/verify-payment", map[string]any{"reference": ref}), 200).str("status"); got != "verification_started" {
		t.Fatalf("verify after payment: %s", got)
	}
	events := a.outbox(t, kafka.EventPaymentsProviderEvent)
	if len(events) != 1 || events[0]["provider"] != "stripe" {
		t.Fatalf("provider events: %v", events)
	}
	payload, _ := events[0]["payload"].(map[string]any)
	charge, _ := events[0]["ad_charge"].(map[string]any)
	vat, _ := charge["vat"].(map[string]any)
	pay, _ := charge["payment"].(map[string]any)
	if payload["amount"] != float64(21500) || payload["currency"] != "GBP" || payload["status"] != "success" || pay["amount"] != float64(20000) || vat["amount"] != float64(1500) {
		t.Fatalf("what commerce is handed: %v", events[0])
	}
}

func TestAdsStripeWebhookIsSignedAndSettlesOnce(t *testing.T) {
	a := adsSetup(t)
	a.withStripe()
	d := a.designer(t)
	post := a.post(t, d, "Tweed coat")
	id := a.approved(t, d, campaignBody(post, map[string]any{"currency": "GBP", "budget_minor": 20000}))
	co := a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+id+"/pay", nil), 200)
	ref := co.str("checkout", "reference")
	session := "cs_test_" + ref
	event := fmt.Sprintf(`{"id":"evt_1","type":"checkout.session.completed","data":{"object":{"id":%q,"status":"complete","payment_status":"paid","amount_total":21500,"currency":"gbp","client_reference_id":%q,"payment_intent":"pi_1","livemode":false}}}`, session, ref)
	now := time.Now()

	if got := a.stripeHook(t, event, stripeSignature([]byte(event), "whsec_wrong", now)); got != 401 {
		t.Fatalf("a wrong signature: %d", got)
	}
	if got := a.stripeHook(t, event, stripeSignature([]byte(event), stripeWebhookSecret, now.Add(-time.Hour))); got != 401 {
		t.Fatalf("a stale signature: %d", got)
	}
	if got := a.stripeHook(t, event, ""); got != 401 && got != 400 {
		t.Fatalf("no signature went to Paystack's check: %d", got)
	}
	if n := len(a.outbox(t, kafka.EventPaymentsProviderEvent)); n != 0 {
		t.Fatalf("a refused webhook reached commerce")
	}
	sig := stripeSignature([]byte(event), stripeWebhookSecret, now)
	for i := 0; i < 2; i++ {
		if got := a.stripeHook(t, event, sig); got != 200 {
			t.Fatalf("a signed webhook: %d", got)
		}
	}
	events := a.outbox(t, kafka.EventPaymentsProviderEvent)
	if len(events) != 1 || events[0]["provider"] != "stripe" {
		t.Fatalf("a redelivered webhook reached commerce %d times", len(events))
	}
	// An event that is not a paid ad session is acknowledged and ignored.
	other := `{"id":"evt_2","type":"customer.created","data":{"object":{"id":"cus_1"}}}`
	if got := a.stripeHook(t, other, stripeSignature([]byte(other), stripeWebhookSecret, now)); got != 200 {
		t.Fatalf("an unrelated event: %d", got)
	}
	if n := len(a.outbox(t, kafka.EventPaymentsProviderEvent)); n != 0 {
		t.Fatalf("an unrelated event reached commerce")
	}
}

func TestAdsRefundRequestNamesTheChargesAndTheImpressions(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	post := a.post(t, d, "Agbada")
	id := a.running(t, d, campaignBody(post, map[string]any{"budget_minor": 3200000}))
	a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+id+"/end", nil), 200)
	asks := a.outbox(t, kafka.EventAdsRefundRequested)
	if len(asks) != 1 {
		t.Fatalf("refund requests: %v", asks)
	}
	charges, _ := asks[0]["charges"].([]any)
	if asks[0]["currency"] != "NGN" || len(charges) != 1 {
		t.Fatalf("refund request: %v", asks[0])
	}
	c, _ := charges[0].(map[string]any)
	if c["budget_minor"] != float64(3200000) || c["vat_minor"] != float64(240000) || c["provider"] != "paystack" || c["provider_ref"] != "4099260516" {
		t.Fatalf("charge in the request: %v", c)
	}
	if _, ok := asks[0]["impressions"].(map[string]any); !ok {
		t.Fatalf("no impressions: %v", asks[0])
	}
}

func TestAdsControlsDropWhoTheViewerFollowsAndWhereTheyAre(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	post := a.post(t, d, "Agbada")
	a.running(t, d, campaignBody(post, map[string]any{"audience": map[string]any{"kind": "followers"}, "name": "Followers"}))
	region := a.running(t, d, campaignBody(post, map[string]any{"audience": map[string]any{"kind": "everyone", "regions": []map[string]any{{"country": "NG", "state": "Lagos"}}}, "name": "Lagos"}))
	_ = region
	v := a.viewer(t)
	a.sql(t, `UPDATE account SET profile_location = '{"city":"Ikeja","state":"Lagos","country":"NG"}' WHERE id = $1`, v.AccountID)
	a.followAs(t, v, d)

	prefs := a.must(t, a.call(t, v, "GET", "/ads/preferences", nil), 200)
	if prefs.Body["use_follows"] != true || prefs.Body["use_location"] != true {
		t.Fatalf("defaults: %s", prefs.Raw)
	}
	if got := a.slot(t, v, "feed", 10); len(got) != 2 {
		t.Fatalf("both campaigns should serve, got %d", len(got))
	}
	a.must(t, a.call(t, v, "PUT", "/ads/preferences", map[string]any{"use_location": false}), 200)
	if got := a.slot(t, v, "feed", 10); len(got) != 1 {
		t.Fatalf("with location off the Lagos ad should stop, got %d", len(got))
	}
	a.must(t, a.call(t, v, "PUT", "/ads/preferences", map[string]any{"use_follows": false}), 200)
	if got := a.slot(t, v, "feed", 10); len(got) != 0 {
		t.Fatalf("with follows off the followers ad should stop, got %d", len(got))
	}
	a.must(t, a.call(t, v, "PUT", "/ads/preferences", map[string]any{"use_follows": true, "use_location": true}), 200)
	if got := a.slot(t, v, "feed", 10); len(got) != 2 {
		t.Fatalf("both back on, got %d", len(got))
	}
	if r := a.call(t, v, "PUT", "/ads/preferences", map[string]any{}); r.Status != 400 && r.Status != 422 {
		t.Fatalf("an empty change: %d %s", r.Status, r.Raw)
	}
}
