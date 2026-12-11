package shipping

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

// The fixtures below are written by hand to the MyDHL API's documented shape;
// they are not recordings. See the DHL type's note: unverified until a sandbox
// answers.

const dhlRatesFixture = `{"products":[
 {"productName":"EXPRESS WORLDWIDE","productCode":"P","deliveryCapabilities":{"totalTransitDays":"4"},
  "totalPrice":[{"currencyType":"BILLC","priceCurrency":"NGN","price":185000.50},{"currencyType":"PULCL","priceCurrency":"NGN","price":185000.50}],
  "detailedPriceBreakdown":[{"currencyType":"BILLC","priceCurrency":"NGN","breakdown":[
    {"name":"EXPRESS WORLDWIDE","price":175000.50},{"name":"INSURANCE","serviceCode":"II","price":10000.00}]}]},
 {"productName":"EXPRESS 12:00","productCode":"T","deliveryCapabilities":{"totalTransitDays":"3"},
  "totalPrice":[{"currencyType":"BILLC","priceCurrency":"NGN","price":260000}],
  "detailedPriceBreakdown":[{"currencyType":"BILLC","priceCurrency":"NGN","breakdown":[{"name":"EXPRESS 12:00","price":260000}]}]},
 {"productName":"EXPRESS ENVELOPE","productCode":"D","totalPrice":[{"currencyType":"BILLC","priceCurrency":"USD","price":90}],
  "detailedPriceBreakdown":[{"currencyType":"BILLC","priceCurrency":"USD","breakdown":[{"name":"INSURANCE","serviceCode":"II","price":2}]}]}
]}`

func dhlRequest() QuoteRequest {
	return QuoteRequest{From: addr("NG", "100001"), To: addr("US", "94107"), Parcel: DefaultParcel("dress"), Currency: "NGN", International: true, InsuredCents: 70_000_00}
}

func newDHL(t *testing.T, handler http.HandlerFunc) *DHL {
	t.Helper()
	srv := httptest.NewServer(handler)
	t.Cleanup(srv.Close)
	d := NewDHL(Config{Carrier: "dhl", APIKey: "key", APISecret: "secret", AccountNumber: "123456789", BaseURL: srv.URL}, srv.Client())
	d.Now = func() time.Time { return time.Date(2026, 12, 9, 10, 0, 0, 0, time.UTC) }
	return d
}

func TestDHLQuoteSplitsTheInsuranceOutOfTheRateAndAsksForIt(t *testing.T) {
	var sent map[string]any
	var auth string
	d := newDHL(t, func(w http.ResponseWriter, r *http.Request) {
		auth = r.Header.Get("Authorization")
		if r.URL.Path != "/rates" || r.Method != http.MethodPost {
			t.Errorf("%s %s", r.Method, r.URL.Path)
		}
		raw, _ := io.ReadAll(r.Body)
		_ = json.Unmarshal(raw, &sent)
		_, _ = w.Write([]byte(dhlRatesFixture))
	})
	rates, err := d.Quote(context.Background(), dhlRequest())
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(auth, "Basic ") {
		t.Errorf("HTTP basic auth: %q", auth)
	}
	vas := sent["valueAddedServices"].([]any)[0].(map[string]any)
	if vas["serviceCode"] != "II" || vas["value"] != float64(70_000) || vas["currency"] != "NGN" {
		t.Errorf("insurance asked for at the declared value: %v", vas)
	}
	if sent["isCustomsDeclarable"] != true || sent["accounts"].([]any)[0].(map[string]any)["number"] != "123456789" {
		t.Errorf("request: %v", sent)
	}
	// The USD product is dropped; EXPRESS 12:00 priced no insurance line, so it
	// carries no cover (InsuredCents 0) and the service refuses it as a rate.
	if len(rates) != 2 || rates[1].ID != "dhl:T" || rates[1].InsuredCents != 0 || rates[1].InsuranceCents != 0 {
		t.Fatalf("%d rates: %+v", len(rates), rates)
	}
	r := rates[0]
	// 185 000.50 NGN billed: 175 000.50 is the rate, 10 000.00 the insurance, with nothing added.
	if r.ID != "dhl:P" || r.AmountCents != 17_500_050 || r.InsuranceCents != 1_000_000 || r.InsuredCents != 70_000_00 || r.Total() != 18_500_050 {
		t.Fatalf("rate %+v", r)
	}
	if r.EtaMaxDays != 4 || r.EtaMinDays != 3 || r.Currency != "NGN" || !r.ExpiresAt.After(time.Date(2026, 12, 9, 10, 0, 0, 0, time.UTC)) {
		t.Fatalf("rate %+v", r)
	}
}

func TestDHLQuoteErrors(t *testing.T) {
	status := http.StatusUnprocessableEntity
	d := newDHL(t, func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(status)
		_, _ = w.Write([]byte(`{"title":"Unable to deliver","detail":"no products"}`))
	})
	if _, err := d.Quote(context.Background(), dhlRequest()); !errors.Is(err, ErrNoRates) {
		t.Fatalf("a refusal of the route: %v", err)
	}
	status = http.StatusUnauthorized
	if _, err := d.Quote(context.Background(), dhlRequest()); !errors.Is(err, ErrUnavailable) || errors.Is(err, ErrNoRates) {
		t.Fatalf("bad credentials are an outage, not a missing route: %v", err)
	}
	if _, err := d.Quote(context.Background(), QuoteRequest{}); !errors.Is(err, ErrNoRates) {
		t.Fatalf("nothing to price: %v", err)
	}
}

const dhlShipmentFixture = `{"shipmentTrackingNumber":"1234567890","trackingUrl":"https://www.dhl.com/track?id=1234567890",
 "documents":[{"typeCode":"label","imageFormat":"PDF","content":"JVBERi0xLjQ="},{"typeCode":"invoice","imageFormat":"PDF","content":"JVBERi0x"}],
 "shipmentCharges":[{"currencyType":"BILLC","priceCurrency":"NGN","price":190000.00}]}`

func TestDHLBuyLabelSendsCustomsAndInsuranceAndReadsTheChargeBack(t *testing.T) {
	var sent map[string]any
	d := newDHL(t, func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/shipments" || r.Method != http.MethodPost {
			t.Errorf("%s %s", r.Method, r.URL.Path)
		}
		raw, _ := io.ReadAll(r.Body)
		_ = json.Unmarshal(raw, &sent)
		_, _ = w.Write([]byte(dhlShipmentFixture))
	})
	rate := Rate{ID: "dhl:P", Currency: "NGN", AmountCents: 17_500_050, InsuranceCents: 1_000_000, InsuredCents: 70_000_00}
	label, err := d.BuyLabel(context.Background(), LabelRequest{Reference: "order-1", Rate: rate, From: addr("NG", "100001"), To: addr("US", "94107"), Parcel: DefaultParcel("dress"),
		International: true, Customs: []Item{{Description: "Ankara dress", HSCode: "620442", OriginCountry: "NG", Quantity: 1, DeclaredCents: 70_000_00}}})
	if err != nil {
		t.Fatal(err)
	}
	if sent["productCode"] != "P" {
		t.Errorf("product: %v", sent["productCode"])
	}
	vas := sent["valueAddedServices"].([]any)[0].(map[string]any)
	if vas["serviceCode"] != "II" || vas["value"] != float64(70_000) {
		t.Errorf("insurance: %v", vas)
	}
	content := sent["content"].(map[string]any)
	lines := content["exportDeclaration"].(map[string]any)["lineItems"].([]any)
	code := lines[0].(map[string]any)["commodityCodes"].([]any)[0].(map[string]any)
	if code["value"] != "620442" || content["declaredValue"] != float64(70_000) {
		t.Errorf("customs: %v", content)
	}
	if label.TrackingNumber != "1234567890" || label.CarrierRef != "1234567890" || !strings.HasPrefix(label.LabelURL, "data:application/pdf;base64,JVBERi0xLjQ=") {
		t.Fatalf("label %+v", label)
	}
	// DHL charged 190 000.00, the rate and insurance were 185 000.50: the difference is the variance.
	if label.LabelFormat != "PDF" || !strings.HasPrefix(label.InvoiceURL, "data:application/pdf;base64,JVBERi0x") {
		t.Fatalf("documents %+v", label)
	}
	if label.CostCents != 19_000_000 {
		t.Fatalf("cost %d", label.CostCents)
	}
}

func TestDHLBuyLabelWithoutATrackingNumberFails(t *testing.T) {
	d := newDHL(t, func(w http.ResponseWriter, _ *http.Request) { _, _ = w.Write([]byte(`{"documents":[]}`)) })
	if _, err := d.BuyLabel(context.Background(), LabelRequest{Rate: Rate{ID: "dhl:P", Currency: "NGN"}}); !errors.Is(err, ErrUnavailable) {
		t.Fatalf("a shipment with no tracking number: %v", err)
	}
}

const dhlTrackingFixture = `{"shipments":[{"events":[
 {"date":"2026-12-09","time":"09:10:00","typeCode":"PU","description":"Shipment picked up","serviceArea":[{"description":"LAGOS - NIGERIA"}]},
 {"date":"2026-12-10","time":"22:00:00","typeCode":"CC","description":"Clearance processing complete","serviceArea":[{"description":"CINCINNATI - USA"}]},
 {"date":"2026-12-12","time":"08:30:00","typeCode":"WC","description":"With delivery courier","serviceArea":[{"description":"SAN FRANCISCO - USA"}]},
 {"date":"2026-12-12","time":"14:05:00","typeCode":"OK","description":"Delivered","serviceArea":[{"description":"SAN FRANCISCO - USA"}]}]}]}`

func TestDHLTrackingMapsEventCodesAndNeverMovesBackFromDelivered(t *testing.T) {
	d := newDHL(t, func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/tracking" || r.URL.Query().Get("shipmentTrackingNumber") != "1234567890" || r.URL.Query().Get("trackingView") != "all-checkpoints" {
			t.Errorf("%s", r.URL)
		}
		_, _ = w.Write([]byte(dhlTrackingFixture))
	})
	events, err := d.Track(context.Background(), "1234567890", "")
	if err != nil {
		t.Fatal(err)
	}
	want := []string{StatusInTransit, StatusInTransit, StatusOutForDelivery, StatusDelivered}
	if len(events) != len(want) {
		t.Fatalf("%d events", len(events))
	}
	for i, e := range events {
		if e.Status != want[i] || e.Key == "" || e.Location == "" {
			t.Errorf("event %d: %+v", i, e)
		}
	}
	if Latest(events) != StatusDelivered {
		t.Error("the newest event is the delivery")
	}
	for code, status := range map[string]string{"RD": StatusException, "UD": StatusException, "RT": StatusReturned, "AF": StatusInTransit} {
		if dhlStatus(code) != status {
			t.Errorf("%s -> %s", code, dhlStatus(code))
		}
	}
}

func TestDHLHasNoWebhookAndSaysSo(t *testing.T) {
	d := NewDHL(Config{}, nil)
	if _, _, err := d.ParseWebhook([]byte(`{}`), "x"); !errors.Is(err, ErrBadSignature) {
		t.Fatal("MyDHL has no signed push")
	}
	if !d.Unverified() {
		t.Fatal("the adapter says it is unverified")
	}
}
