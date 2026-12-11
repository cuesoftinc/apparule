package service_test

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"crypto/sha512"
	"encoding/hex"
	"hash"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/middleware"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/router"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/shipping"
	"github.com/cuesoftinc/apparule/api/common/internal/shipping/eptest"
	"github.com/jackc/pgx/v5"
)

// shipServer serves the real router over the services under test.
func shipServer(t *testing.T, e *env) *httptest.Server {
	t.Helper()
	h := router.New(&handler.Handlers{S: e.s}, nil, middleware.Authenticate(e.s.Config, e.s), nil,
		func(context.Context) error { return nil }, &handler.Jobs{}, nil)
	srv := httptest.NewServer(h)
	t.Cleanup(srv.Close)
	return srv
}

func postShipping(t *testing.T, srv *httptest.Server, path string, body []byte, headers map[string]string) int {
	t.Helper()
	req, _ := http.NewRequest(http.MethodPost, srv.URL+path, strings.NewReader(string(body)))
	for k, v := range headers {
		req.Header.Set(k, v)
	}
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer res.Body.Close()
	_, _ = io.Copy(io.Discard, res.Body)
	return res.StatusCode
}

func hmacHex(h func() hash.Hash, secret string, body []byte) string {
	m := hmac.New(h, []byte(secret))
	m.Write(body)
	return hex.EncodeToString(m.Sum(nil))
}

func TestEachCarrierSignsItsWebhookInItsOwnHeaderAndTheOldRouteStillWorks(t *testing.T) {
	e, r := newShipRig(t, "shiph")
	ctx := context.Background()
	id := r.order.ID
	terminal := shipping.NewTerminal(shipping.Config{WebhookSecret: "t-secret"}, nil)
	easy := shipping.NewEasyPost(shipping.Config{APIKey: eptest.Key, WebhookSecret: "e-secret"}, nil)
	router, err := shipping.NewRouter(nil, r.fake, terminal, easy)
	if err != nil {
		t.Fatal(err)
	}
	e.s.Shipping = router
	srv := shipServer(t, e)
	settleShipped(t, e, r, shipping.Rate{})
	if _, err := e.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil); err != nil {
		t.Fatal(err)
	}
	mine, _ := e.s.Order(ctx, r.designer, id)
	tn := *mine.Tracking
	status := func() string {
		got, _ := e.s.Order(ctx, r.customer, id)
		return got.Shipping.Status
	}

	// Terminal signs HMAC-SHA512 in X-Terminal-Signature; the route names the adapter.
	terminalBody := []byte(`{"event":"shipment.in-transit","data":{"shipment_id":"SH-1","status":"in-transit","extras":{"tracking_number":"` + tn + `"},"events":[{"id":"t1","status":"in-transit","description":"Picked up","created_at":"2026-12-10T08:00:00Z"}]}}`)
	m := hmac.New(sha512.New, []byte("t-secret"))
	m.Write(terminalBody)
	terminalSig := hex.EncodeToString(m.Sum(nil))
	if code := postShipping(t, srv, "/webhooks/shipping/terminal", terminalBody, map[string]string{"X-Terminal-Signature": "forged"}); code != 401 {
		t.Fatalf("a forged Terminal signature: %d", code)
	}
	if code := postShipping(t, srv, "/webhooks/shipping/terminal", terminalBody, map[string]string{"X-Shipping-Signature": terminalSig}); code != 200 {
		t.Fatalf("the legacy header still carries a signature the adapter accepts: %d", code)
	}
	if status() != shipping.StatusInTransit {
		t.Fatalf("Terminal's push: %s", status())
	}

	// EasyPost signs HMAC-SHA256 in X-Hmac-Signature as hmac-sha256-hex=<hex>.
	easyBody := []byte(`{"description":"tracker.updated","result":{"id":"trk_1","tracking_code":"` + tn + `","status":"delivered","updated_at":"2026-12-12T08:00:00Z","tracking_details":[]}}`)
	easySig := "hmac-sha256-hex=" + hmacHex(sha256.New, "e-secret", easyBody)
	if code := postShipping(t, srv, "/webhooks/shipping/easypost", easyBody, map[string]string{"X-Hmac-Signature": "hmac-sha256-hex=00"}); code != 401 {
		t.Fatalf("a forged EasyPost signature: %d", code)
	}
	if code := postShipping(t, srv, "/webhooks/shipping/easypost", easyBody, map[string]string{"X-Hmac-Signature": easySig}); code != 200 {
		t.Fatalf("EasyPost's push: %d", code)
	}
	if got, _ := e.s.Order(ctx, r.customer, id); got.Shipping.Status != shipping.StatusDelivered || got.AutoReleaseAt == nil {
		t.Fatalf("EasyPost's delivery: %s %v", got.Shipping.Status, got.AutoReleaseAt)
	}

	// The old route still takes the default adapter's push in the old header.
	oldBody := []byte(`{"tracking_number":"` + tn + `","events":[{"id":"o1","status":"in_transit","description":"Scan","occurred_at":"2026-12-13T08:00:00Z"}]}`)
	if code := postShipping(t, srv, "/webhooks/shipping", oldBody, map[string]string{"X-Shipping-Signature": shipping.Sign(shipSecret, oldBody)}); code != 200 {
		t.Fatalf("the legacy route: %d", code)
	}
	if code := postShipping(t, srv, "/webhooks/shipping", oldBody, map[string]string{"X-Shipping-Signature": "nope"}); code != 401 {
		t.Fatalf("the legacy route with a forged signature: %d", code)
	}
	if code := postShipping(t, srv, "/webhooks/shipping/pigeon", oldBody, map[string]string{"X-Shipping-Signature": shipping.Sign(shipSecret, oldBody)}); code != 401 {
		t.Fatalf("an adapter that is not running: %d", code)
	}
}

func ukDelivery() model.Delivery {
	return model.Delivery{RecipientName: "Amy Clarke", Phone: "+44 20 7946 0958", Line1: "10 Downing St", City: "London", State: "England", PostalCode: "SW1A 2AA", Country: "GB"}
}

// easyRig is an order from Lagos to London with EasyPost, through its double, as the carrier.
func easyRig(t *testing.T, tag string, double func(t *testing.T) *eptest.Double) (*env, *shipRig, *eptest.Double, *shipping.EasyPost) {
	t.Helper()
	e, stub := stripeOrders(t)
	r := shipRigTo(t, e, stub, tag, ukDelivery())
	d := double(t)
	easy := shipping.NewEasyPost(shipping.Config{APIKey: eptest.Key, WebhookSecret: "e-secret", BaseURL: d.URL}, nil)
	easy.USDPer = e.s.USDPerUnit
	router, err := shipping.NewRouter(nil, easy)
	if err != nil {
		t.Fatal(err)
	}
	e.s.Shipping = router
	return e, r, d, easy
}

func usdRates(t *testing.T) *eptest.Double {
	return eptest.New(t, []eptest.Rate{
		{ID: "rate_a", Carrier: "DHLExpress", Service: "ExpressWorldwide", Amount: "120.50", Currency: "USD", Days: 3},
		{ID: "rate_b", Carrier: "UPS", Service: "Saver", Amount: "80.00", Currency: "USD", Days: 5}})
}

func nigeriaStudio() shipping.Address {
	return shipping.Address{Name: "Ife Studio", Phone: "+234 803 111 2222", Line1: "5 Marina", City: "Lagos", State: "Lagos", PostalCode: "100001", Country: "NG", Company: "Ife Studio Ltd", Email: "ife@example.com", TaxID: "TIN-9"}
}

func TestEasyPostRatesThatCannotBeInsuredAtTheDeclaredValueAreRefusedAtQuote(t *testing.T) {
	e, r, _, easy := easyRig(t, "shipi", func(t *testing.T) *eptest.Double {
		return eptest.New(t, []eptest.Rate{{ID: "rate_n", Carrier: "DHLExpress", Service: "Express", Amount: "180000.00", Currency: "NGN", Days: 3}})
	})
	easy.USDPer = nil // no way to put naira into dollars: the premium cannot be priced
	ctx := context.Background()
	if _, err := e.s.SetShipFrom(ctx, r.designer, nigeriaStudio()); err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.ShippingQuotes(ctx, r.customer, r.order.ID); code(err) != "no_rates" {
		t.Fatalf("a rate with no premium must not reach the shopper: %v", err)
	}
}

func TestAnExpiredEasyPostDraftIsQuotedAgainAtLabelTimeAndTheShopperPaysNoMore(t *testing.T) {
	e, r, d, _ := easyRig(t, "shipg", func(t *testing.T) *eptest.Double {
		d := usdRates(t)
		d.Rates = append(d.Rates, []eptest.Rate{{ID: "rate_x", Carrier: "DHLExpress", Service: "ExpressWorldwide", Amount: "118.00", Currency: "USD", Days: 3}, {ID: "rate_y", Carrier: "UPS", Service: "Saver", Amount: "70.00", Currency: "USD", Days: 5}})
		return d
	})
	ctx := context.Background()
	id := r.order.ID
	settleShipped(t, e, r, shipping.Rate{}) // quotes, and the shopper pays for the second rate: UPS Saver at 80 dollars
	d.Gone = true                           // days later the draft is gone
	if _, err := e.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil); err != nil {
		t.Fatal(err)
	}
	mine, _ := e.s.Order(ctx, r.designer, id)
	if mine.Shipping.TrackingNumber == nil || *mine.Shipping.TrackingNumber != "EZshp_2" {
		t.Fatalf("the label should come from the second draft: %+v", mine.Shipping)
	}
	if got := d.Body("POST /shipments/shp_2/buy", 0)["rate"].(map[string]any)["id"]; got != "rate_y" {
		t.Fatalf("the same carrier and service was not bought again: %v", got)
	}
	var payable int64
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT coalesce(sum(amount) FILTER (WHERE account = 'shipping_payable'), 0) FROM ledger_entry WHERE request_id = $1`, id).Scan(&payable)
	})
	if payable >= 0 {
		t.Fatalf("a cheaper rate was bought, so the platform owes the carrier less than the shopper paid: %d", payable)
	}
}

func TestACustomsLineWithNoRealHSCodeStopsTheLabelBeforeTheCarrierIsAsked(t *testing.T) {
	e, r, d, _ := easyRig(t, "shiph2", usdRates)
	ctx := context.Background()
	id := r.order.ID
	settleShipped(t, e, r, shipping.Rate{})
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE shipment SET customs = jsonb_set(customs, '{0,hs_code}', '"12"') WHERE request_id = $1`, id)
		return err
	})
	if _, err := e.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil); code(err) != "customs_invalid" {
		t.Fatalf("an HS code with 2 digits: %v", err)
	}
	if d.Buys != 0 {
		t.Fatalf("the carrier was asked to buy a label for goods it would refuse")
	}
	if got, _ := e.s.Order(ctx, r.designer, id); got.Status != "in_progress" {
		t.Fatalf("status %s", got.Status)
	}
}

func TestNigeriaToUKThroughEasyPostFromQuoteToDeliveryReleaseClock(t *testing.T) {
	e, r, double, _ := easyRig(t, "shipe", usdRates)
	ctx := context.Background()
	id := r.order.ID
	srv := shipServer(t, e)

	if _, err := e.s.SetShipFrom(ctx, r.designer, nigeriaStudio()); err != nil {
		t.Fatal(err)
	}
	quoted, err := e.s.ShippingQuotes(ctx, r.customer, id)
	if err != nil {
		t.Fatal(err)
	}
	rates := quoted.Shipping.Rates
	if len(rates) != 2 || !strings.HasPrefix(rates[0].ID, "easypost~easypost:shp_1:rate_a:") || rates[0].Currency != "NGN" {
		t.Fatalf("rates %+v", rates)
	}
	// 120.50 dollars at 1500 naira to the dollar, in kobo, with no margin; the carrier's premium rides on top.
	if rates[0].AmountCents != 120_50*1500 || rates[0].InsuredCents != 70_000 || rates[0].InsuranceCents == 0 || rates[0].EtaMaxDays != 3 {
		t.Fatalf("rate %+v", rates[0])
	}
	ship := double.Body("POST /shipments", 0)["shipment"].(map[string]any)
	if ship["from_address"].(map[string]any)["federal_tax_id"] != "TIN-9" || ship["customs_info"].(map[string]any)["customs_items"].([]any)[0].(map[string]any)["origin_country"] != "NG" {
		t.Fatalf("shipment sent: %v", ship)
	}

	settleShipped(t, e, r, shipping.Rate{}) // quotes again: the shopper pays for the second draft's second rate
	if _, err := e.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil); err != nil {
		t.Fatal(err)
	}
	mine, _ := e.s.Order(ctx, r.designer, id)
	theirs, _ := e.s.Order(ctx, r.customer, id)
	if mine.Shipping.TrackingNumber == nil || *mine.Shipping.TrackingNumber != "EZshp_2" || *mine.Shipping.Carrier != "DHLExpress" {
		t.Fatalf("shipment %+v", mine.Shipping)
	}
	if mine.Shipping.LabelURL == nil || *mine.Shipping.LabelURL != "https://files/shp_2.pdf" || mine.Shipping.InvoiceURL == nil || *mine.Shipping.InvoiceURL != "https://files/shp_2-ci.pdf" || *mine.Shipping.LabelFormat != "PDF" {
		t.Fatalf("the designer's documents: %+v", mine.Shipping)
	}
	if theirs.Shipping.LabelURL != nil || theirs.Shipping.InvoiceURL != nil || theirs.Shipping.TrackingURL == nil || *theirs.Shipping.TrackingURL != "https://track.easypost.com/shp_2" {
		t.Fatalf("the shopper sees the tracking page, not the documents: %+v", theirs.Shipping)
	}
	if got := double.Body("POST /shipments/shp_2/buy", 0); got["insurance"] == nil {
		t.Fatalf("the label was bought without insurance: %v", got)
	}

	// A signed tracker.updated that says delivered starts the release clock.
	body := []byte(`{"description":"tracker.updated","result":{"id":"trk_1","tracking_code":"EZshp_2","status":"delivered","tracking_details":[
		{"message":"Delivered","status":"delivered","datetime":"2026-12-12T15:00:00Z","tracking_location":{"city":"London","country":"GB"}}]}}`)
	m := hmac.New(sha256.New, []byte("e-secret"))
	m.Write(body)
	if code := postShipping(t, srv, "/webhooks/shipping/easypost", body, map[string]string{"X-Hmac-Signature": "hmac-sha256-hex=" + hex.EncodeToString(m.Sum(nil))}); code != 200 {
		t.Fatalf("the webhook: %d", code)
	}
	got, _ := e.s.Order(ctx, r.customer, id)
	arrived := time.Date(2026, 12, 12, 15, 0, 0, 0, time.UTC)
	if got.Status != "shipped" || got.Shipping.Status != shipping.StatusDelivered || got.AutoReleaseAt == nil || !got.AutoReleaseAt.Equal(arrived.Add(service.AutoReleaseAfter)) || got.Payment.State != "held" {
		t.Fatalf("delivery: %s %s %v payment %+v", got.Status, got.Shipping.Status, got.AutoReleaseAt, got.Payment)
	}
	var variance int64
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM ledger_entry WHERE request_id = $1 AND account = 'shipping_variance'`, id).Scan(&variance)
	})
	if variance != 0 {
		t.Fatalf("the label cost what the shopper paid, but %d variance entries were booked", variance)
	}
}
