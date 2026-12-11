package shipping

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/shipping/eptest"
)

func newEP(t *testing.T, d *eptest.Double) *EasyPost {
	t.Helper()
	e := NewEasyPost(Config{Carrier: "easypost", APIKey: eptest.Key, WebhookSecret: "whsec", BaseURL: d.URL}, nil)
	e.Now = func() time.Time { return time.Date(2026, 12, 9, 10, 0, 0, 0, time.UTC) }
	e.USDPer = func(_ context.Context, c string) (float64, bool) {
		v, ok := map[string]float64{"NGN": 0.001, "GBP": 1.25}[c]
		return v, ok
	}
	return e
}

func epRequest() QuoteRequest {
	from := addr("NG", "100001")
	from.Company, from.Email, from.TaxID = "Ife Studio Ltd", "ife@example.com", "TIN-123"
	return QuoteRequest{From: from, To: addr("GB", "SW1A 1AA"), Parcel: Parcel{GarmentType: "dress", WeightG: 1000, LengthCM: 40, WidthCM: 30, HeightCM: 10}, Currency: "USD", International: true, InsuredCents: 500_00,
		Customs: []Item{{Description: "Ankara dress", HSCode: "620442", OriginCountry: "NG", Quantity: 2, DeclaredCents: 250_00}, {Description: "Head wrap", HSCode: "621790", OriginCountry: "NG", Quantity: 1, DeclaredCents: 20_00}}}
}

var epRates = []eptest.Rate{{ID: "rate_a", Carrier: "DHLExpress", Service: "ExpressWorldwide", Amount: "120.50", Currency: "USD", Days: 3}, {ID: "rate_b", Carrier: "UPS", Service: "Saver", Amount: "80.00", Currency: "USD", Days: 5}}

func TestEasyPostQuoteBuildsTheShipmentFromTheParcelAndTheCustomsLines(t *testing.T) {
	d := eptest.New(t, epRates)
	e := newEP(t, d)
	rates, err := e.Quote(context.Background(), epRequest())
	if err != nil {
		t.Fatal(err)
	}
	ship := d.Body("POST /shipments", 0)["shipment"].(map[string]any)
	parcel := ship["parcel"].(map[string]any)
	if parcel["weight"] != 35.27 || parcel["length"] != 15.75 || parcel["width"] != 11.81 || parcel["height"] != 3.94 {
		t.Errorf("1000 g and 40 x 30 x 10 cm in ounces and inches: %v", parcel)
	}
	opts := ship["options"].(map[string]any)
	if opts["currency"] != "USD" || opts["label_format"] != "PDF" || opts["incoterm"] != "DAP" {
		t.Errorf("options: %v", opts)
	}
	from := ship["from_address"].(map[string]any)
	if from["company"] != "Ife Studio Ltd" || from["email"] != "ife@example.com" || from["federal_tax_id"] != "TIN-123" || from["street1"] != "1 Marina" || from["zip"] != "100001" {
		t.Errorf("from address: %v", from)
	}
	if _, ok := ship["to_address"].(map[string]any)["company"]; ok {
		t.Error("a field the address does not have is left out")
	}
	c := ship["customs_info"].(map[string]any)
	if c["contents_type"] != "merchandise" || c["customs_certify"] != true || c["customs_signer"] != "Ada Obi" {
		t.Errorf("customs info: %v", c)
	}
	items := c["customs_items"].([]any)
	first, second := items[0].(map[string]any), items[1].(map[string]any)
	if first["hs_tariff_number"] != "620442" || first["origin_country"] != "NG" || first["value"] != float64(500) || first["quantity"] != float64(2) || first["description"] != "Ankara dress" {
		t.Errorf("first line: %v", first)
	}
	if w := round2(first["weight"].(float64) + second["weight"].(float64)); w != 35.27 || second["value"] != float64(20) {
		t.Errorf("the lines weigh %v oz in all, second %v", w, second)
	}
	if len(rates) != 2 {
		t.Fatalf("rates: %+v", rates)
	}
	r := rates[0]
	// 1 % of 500 dollars is 5; the carrier's rate is exactly what EasyPost said, no margin.
	if !strings.HasPrefix(r.ID, "easypost:shp_1:rate_a:") || r.Carrier != "DHLExpress" || r.Service != "ExpressWorldwide" || r.AmountCents != 120_50 ||
		r.InsuranceCents != 5_00 || r.InsuredCents != 500_00 || r.EtaMinDays != 3 || r.EtaMaxDays != 3 || !r.ExpiresAt.Equal(e.Now().Add(30*time.Minute)) {
		t.Fatalf("rate %+v", r)
	}
}

func TestEasyPostInsuresInDollarsAndConvertsOtherCurrenciesWithTheTable(t *testing.T) {
	d := eptest.New(t, []eptest.Rate{{ID: "rate_a", Carrier: "DHLExpress", Service: "Express", Amount: "100.00", Currency: "USD", Days: 3}})
	e := newEP(t, d)
	q := epRequest()
	q.Currency, q.InsuredCents = "NGN", 500_000_00 // 5000 naira thousand = 500 dollars at 0.001
	q.Customs[0].DeclaredCents, q.Customs[1].DeclaredCents = 245_000_00, 10_000_00
	rates, err := e.Quote(context.Background(), q)
	if err != nil || len(rates) != 1 {
		t.Fatalf("%+v %v", rates, err)
	}
	r := rates[0]
	// 100 dollars is 100 000 naira; the 5 dollar premium is 5 000 naira.
	if r.Currency != "NGN" || r.AmountCents != 100_000_00 || r.InsuranceCents != 5_000_00 || r.InsuredCents != 500_000_00 {
		t.Fatalf("rate %+v", r)
	}
	if got := d.Body("POST /shipments", 0)["shipment"].(map[string]any)["options"].(map[string]any)["currency"]; got != "NGN" {
		t.Errorf("options currency %v", got)
	}
}

func TestEasyPostRateThatCannotInsureTheDeclaredValueCarriesNoPremium(t *testing.T) {
	d := eptest.New(t, epRates)
	e := newEP(t, d)
	// A currency with no exchange rate cannot be insured in dollars, and a value above the cap cannot be either.
	for name, mod := range map[string]func(q *QuoteRequest){
		"no exchange rate": func(q *QuoteRequest) { q.Currency = "KES" },
		"above the cap":    func(q *QuoteRequest) { q.InsuredCents = 5_000_01 },
	} {
		q := epRequest()
		mod(&q)
		rates, err := e.Quote(context.Background(), q)
		if name == "no exchange rate" {
			if !errors.Is(err, ErrNoRates) { // the dollar rates cannot be shown in shillings either
				t.Errorf("%s: %+v %v", name, rates, err)
			}
			continue
		}
		if err != nil || len(rates) == 0 {
			t.Fatalf("%s: %v", name, err)
		}
		for _, r := range rates {
			if r.InsuredCents != 0 || r.InsuranceCents != 0 {
				t.Errorf("%s: %+v must not claim insurance, so the service drops it", name, r)
			}
		}
	}
}

func TestEasyPostMinimumPremiumIsOneDollar(t *testing.T) {
	if premiumUSD(20_00) != 1_00 || premiumUSD(500_00) != 5_00 || premiumUSD(150_01) != 1_51 {
		t.Fatalf("%d %d %d", premiumUSD(20_00), premiumUSD(500_00), premiumUSD(150_01))
	}
}

func TestEasyPostBuyLabelBuysTheQuotedRateWithInsuranceAndReadsTheDocuments(t *testing.T) {
	d := eptest.New(t, epRates)
	e := newEP(t, d)
	q := epRequest()
	rates, _ := e.Quote(context.Background(), q)
	l := LabelRequest{Reference: "order-1", Rate: rates[0], From: q.From, To: q.To, Parcel: q.Parcel, Customs: q.Customs, International: true}
	label, err := e.BuyLabel(context.Background(), l)
	if err != nil {
		t.Fatal(err)
	}
	buy := d.Body("POST /shipments/shp_1/buy", 0)
	if buy["rate"].(map[string]any)["id"] != "rate_a" || buy["insurance"] != "500.00" {
		t.Errorf("buy body: %v", buy)
	}
	// 120.50 transport and the 5.00 insurance fee EasyPost billed (1 % of 500), in cents.
	if label.TrackingNumber != "EZshp_1" || label.CarrierRef != "shp_1" || label.Carrier != "DHLExpress" || label.LabelURL != "https://files/shp_1.pdf" || label.LabelFormat != "PDF" ||
		label.InvoiceURL != "https://files/shp_1-ci.pdf" || label.TrackingURL != "https://track.easypost.com/shp_1" || label.CostCents != 120_50+5_00 {
		t.Fatalf("label %+v", label)
	}
	// The same order again buys nothing.
	again, err := e.BuyLabel(context.Background(), l)
	if err != nil || again != label || d.Buys != 1 {
		t.Fatalf("a repeated order bought again: %+v %v after %d buys", again, err, d.Buys)
	}
	if _, err := e.BuyLabel(context.Background(), LabelRequest{Reference: "x", Rate: Rate{ID: "terminal:a:b"}}); !errors.Is(err, ErrUnavailable) {
		t.Fatalf("another carrier's rate: %v", err)
	}
}

func TestEasyPostBuysAgainWhenTheDraftIsGoneAndTheSameServiceIsNoDearer(t *testing.T) {
	d := eptest.New(t, epRates, []eptest.Rate{{ID: "rate_x", Carrier: "DHLExpress", Service: "ExpressWorldwide", Amount: "118.00", Currency: "USD", Days: 3}, {ID: "rate_y", Carrier: "DHLExpress", Service: "ExpressWorldwide", Amount: "119.00", Currency: "USD", Days: 3}, {ID: "rate_z", Carrier: "UPS", Service: "Saver", Amount: "10.00", Currency: "USD", Days: 5}})
	d.Gone = true
	e := newEP(t, d)
	q := epRequest()
	rates, _ := e.Quote(context.Background(), q)
	label, err := e.BuyLabel(context.Background(), LabelRequest{Reference: "o", Rate: rates[0], From: q.From, To: q.To, Parcel: q.Parcel, Customs: q.Customs, International: true})
	if err != nil {
		t.Fatal(err)
	}
	if got := d.Body("POST /shipments/shp_2/buy", 0)["rate"].(map[string]any)["id"]; got != "rate_x" {
		t.Fatalf("it must buy the cheapest of the same carrier and service, not UPS: %v", got)
	}
	if label.CarrierRef != "shp_2" || d.Body("POST /shipments", 1)["shipment"].(map[string]any)["reference"] != "o" {
		t.Fatalf("label %+v", label)
	}
}

func TestEasyPostNeverBuysAMoreExpensiveOrADifferentServiceAfterRequoting(t *testing.T) {
	for name, fresh := range map[string][]eptest.Rate{
		"dearer":          {{ID: "rate_x", Carrier: "DHLExpress", Service: "ExpressWorldwide", Amount: "125.00", Currency: "USD", Days: 3}},
		"service dropped": {{ID: "rate_z", Carrier: "UPS", Service: "Saver", Amount: "10.00", Currency: "USD", Days: 5}},
	} {
		d := eptest.New(t, epRates, fresh)
		d.Gone = true
		e := newEP(t, d)
		q := epRequest()
		rates, _ := e.Quote(context.Background(), q)
		_, err := e.BuyLabel(context.Background(), LabelRequest{Reference: "o", Rate: rates[0], From: q.From, To: q.To, Parcel: q.Parcel, Customs: q.Customs, International: true})
		if !errors.Is(err, ErrRateGone) || d.Buys != 1 {
			t.Errorf("%s: %v after %d buys", name, err, d.Buys)
		}
	}
}

func TestEasyPostPricesAParcelEditedAfterTheQuoteAgainInsteadOfBuyingItAsQuoted(t *testing.T) {
	d := eptest.New(t, epRates, []eptest.Rate{{ID: "rate_x", Carrier: "DHLExpress", Service: "ExpressWorldwide", Amount: "119.00", Currency: "USD", Days: 3}})
	e := newEP(t, d)
	q := epRequest()
	rates, _ := e.Quote(context.Background(), q)
	heavier := q.Parcel
	heavier.WeightG = 1800
	label, err := e.BuyLabel(context.Background(), LabelRequest{Reference: "o", Rate: rates[0], From: q.From, To: q.To, Parcel: heavier, Customs: q.Customs, International: true})
	if err != nil || label.CarrierRef != "shp_2" {
		t.Fatalf("%+v %v", label, err)
	}
	if d.Count("POST /shipments/shp_1/buy") != 0 {
		t.Fatal("the stale draft was bought")
	}
	if w := d.Body("POST /shipments", 1)["shipment"].(map[string]any)["parcel"].(map[string]any)["weight"]; w != 63.49 {
		t.Fatalf("the edited parcel (1800 g) did not reach the carrier: %v", w)
	}
	// An edited parcel that now costs more than was paid is refused rather than absorbed.
	d2 := eptest.New(t, epRates, []eptest.Rate{{ID: "rate_x", Carrier: "DHLExpress", Service: "ExpressWorldwide", Amount: "160.00", Currency: "USD", Days: 3}})
	e2 := newEP(t, d2)
	rates, _ = e2.Quote(context.Background(), q)
	if _, err := e2.BuyLabel(context.Background(), LabelRequest{Reference: "o", Rate: rates[0], From: q.From, To: q.To, Parcel: heavier, Customs: q.Customs, International: true}); !errors.Is(err, ErrRateGone) {
		t.Fatalf("a dearer price: %v", err)
	}
}

func TestEasyPostTrackReadsTheShipmentsTrackerOrFindsItByCode(t *testing.T) {
	d := eptest.New(t, epRates)
	e := newEP(t, d)
	for _, ref := range []string{"shp_1", ""} {
		events, err := e.Track(context.Background(), "EZTRACK", ref)
		if err != nil || len(events) != 2 || events[0].Status != StatusLabelCreated || events[1].Status != StatusInTransit || events[1].Location != "Lagos, NG" || events[1].Description != "Departed facility" {
			t.Fatalf("ref %q: %+v %v", ref, events, err)
		}
		if !events[1].OccurredAt.Equal(time.Date(2026, 12, 9, 14, 30, 0, 0, time.UTC)) || events[1].Key != "in_transit@2026-12-09T14:30:00Z" {
			t.Errorf("event %+v", events[1])
		}
	}
	for in, want := range map[string]string{"pre_transit": StatusLabelCreated, "in_transit": StatusInTransit, "out_for_delivery": StatusOutForDelivery, "available_for_pickup": StatusOutForDelivery,
		"delivered": StatusDelivered, "return_to_sender": StatusReturned, "failure": StatusException, "cancelled": StatusException, "error": StatusException} {
		if got, ok := epStatus(in); !ok || got != want {
			t.Errorf("%s -> %q %v", in, got, ok)
		}
	}
	if _, ok := epStatus("unknown"); ok {
		t.Error("unknown says nothing")
	}
}

func epSign(secret string, body []byte) string {
	m := hmac.New(sha256.New, []byte(secret))
	m.Write(body)
	return "hmac-sha256-hex=" + hex.EncodeToString(m.Sum(nil))
}

func TestEasyPostWebhookIsCheckedAndMapped(t *testing.T) {
	e := NewEasyPost(Config{WebhookSecret: "whsec"}, nil)
	e.Now = func() time.Time { return time.Date(2026, 12, 12, 9, 0, 0, 0, time.UTC) }
	body := []byte(`{"object":"Event","description":"tracker.updated","mode":"test","result":{"id":"trk_1","tracking_code":"EZTRACK","status":"delivered","updated_at":"2026-12-12T08:00:00Z",
		"tracking_details":[{"message":"Out for delivery","status":"out_for_delivery","datetime":"2026-12-12T06:00:00Z"}]}}`)
	if _, _, err := e.ParseWebhook(body, "hmac-sha256-hex=00"); !errors.Is(err, ErrBadSignature) {
		t.Fatal("a bad signature must fail")
	}
	if _, _, err := e.ParseWebhook(body, strings.TrimPrefix(epSign("whsec", body), "hmac-sha256-hex=")); !errors.Is(err, ErrBadSignature) {
		t.Fatal("the prefix is part of the header")
	}
	if _, _, err := NewEasyPost(Config{}, nil).ParseWebhook(body, epSign("", body)); !errors.Is(err, ErrBadSignature) {
		t.Fatal("no secret fails closed")
	}
	tn, events, err := e.ParseWebhook(body, epSign("whsec", body))
	if err != nil || tn != "EZTRACK" || Latest(events) != StatusDelivered || len(events) != 2 || !events[1].OccurredAt.Equal(time.Date(2026, 12, 12, 8, 0, 0, 0, time.UTC)) {
		t.Fatalf("%q %+v %v", tn, events, err)
	}
	other := []byte(`{"description":"batch.created","result":{"id":"batch_1"}}`)
	if tn, events, err := e.ParseWebhook(other, epSign("whsec", other)); err != nil || tn != "" || events != nil {
		t.Fatalf("an event about something else is acknowledged and ignored: %q %v %v", tn, events, err)
	}
	if e.SignatureHeader() != "X-Hmac-Signature" {
		t.Fatal(e.SignatureHeader())
	}
}

func TestEasyPostNeedsAKeyAndAdmitsTestKeysAndBeingUnverified(t *testing.T) {
	if _, err := Open(Config{Carrier: "easypost"}); err == nil {
		t.Fatal("a live adapter with no key must refuse to start")
	}
	c, err := Open(Config{Carrier: "easypost", APIKey: "EZTKabc"})
	if err != nil {
		t.Fatal(err)
	}
	r := c.(*Router)
	if !r.Unverified() || r.Name() != "easypost" {
		t.Fatalf("%v %s", r.Unverified(), r.Name())
	}
	ep := r.by["easypost"].(*EasyPost)
	if !ep.TestMode() || NewEasyPost(Config{APIKey: "EZAKabc"}, nil).TestMode() {
		t.Fatal("test keys start EZTK")
	}
}

func TestEasyPostSendsAnIdempotencyKeyAndTheReceiversEmail(t *testing.T) {
	d := eptest.New(t, epRates)
	e := newEP(t, d)
	q := epRequest()
	q.To.Email = "amy@example.com"
	rates, _ := e.Quote(context.Background(), q)
	if got := d.Body("POST /shipments", 0)["shipment"].(map[string]any)["to_address"].(map[string]any)["email"]; got != "amy@example.com" {
		t.Fatalf("the quote's to address carries %v", got)
	}
	l := LabelRequest{Reference: "o", Key: "apparule-label-o", Rate: rates[0], From: q.From, To: q.To, Parcel: q.Parcel, Customs: q.Customs, International: true}
	if _, err := e.BuyLabel(context.Background(), l); err != nil {
		t.Fatal(err)
	}
	if got := d.Header("POST /shipments/shp_1/buy", 0).Get("Idempotency-Key"); got != "apparule-label-o:buy:shp_1" {
		t.Fatalf("idempotency key %q", got)
	}
}

func TestEasyPostFindLabelReadsBackWhatWasBoughtAndOnlyThat(t *testing.T) {
	d := eptest.New(t, epRates, []eptest.Rate{{ID: "rate_x", Carrier: "DHLExpress", Service: "ExpressWorldwide", Amount: "110.00", Currency: "USD", Days: 3}})
	e := newEP(t, d)
	q := epRequest()
	rates, _ := e.Quote(context.Background(), q)
	l := LabelRequest{Reference: "o", Key: "k", Rate: rates[0], From: q.From, To: q.To, Parcel: q.Parcel, Customs: q.Customs, International: true}
	if got, err := e.FindLabel(context.Background(), l); err != nil || got != nil {
		t.Fatalf("nothing bought yet: %+v %v", got, err)
	}
	bought, err := e.BuyLabel(context.Background(), l)
	if err != nil {
		t.Fatal(err)
	}
	// A process that never saw the purchase, with no memory of it, finds it at the carrier.
	fresh := newEP(t, d)
	got, err := fresh.FindLabel(context.Background(), l)
	if err != nil || got == nil || got.TrackingNumber != bought.TrackingNumber || got.CarrierRef != "shp_1" || got.InvoiceURL == "" {
		t.Fatalf("%+v %v", got, err)
	}
	// A draft an earlier try made is read too, and one nobody bought is not a purchase.
	l.Rate.ID = "easypost:shp_9:rate_z:x"
	l.Tried = []string{"shp_8", "shp_1"}
	if got, err := fresh.FindLabel(context.Background(), l); err != nil || got == nil || got.CarrierRef != "shp_1" {
		t.Fatalf("a tried draft: %+v %v", got, err)
	}
	l.Tried = nil
	d.Gone = true
	l.Rate.ID = "easypost:shp_1:rate_a:x"
	d.Rates = d.Rates[:1]
	if got, err := newEP(t, d).FindLabel(context.Background(), LabelRequest{Rate: Rate{ID: "easypost:shp_77:rate_a:x"}}); err != nil || got != nil {
		t.Fatalf("an unknown draft is no purchase: %+v %v", got, err)
	}
}

func TestEasyPostReportsTheDraftItBuysFromBeforeBuying(t *testing.T) {
	d := eptest.New(t, epRates, []eptest.Rate{{ID: "rate_x", Carrier: "DHLExpress", Service: "ExpressWorldwide", Amount: "118.00", Currency: "USD", Days: 3}})
	d.Gone = true
	e := newEP(t, d)
	q := epRequest()
	rates, _ := e.Quote(context.Background(), q)
	var reported []string
	var buysThen int
	l := LabelRequest{Reference: "o", Key: "k", Rate: rates[0], From: q.From, To: q.To, Parcel: q.Parcel, Customs: q.Customs, International: true,
		Progress: func(ref string) error {
			reported = append(reported, ref)
			buysThen = d.Count("POST /shipments/shp_2/buy")
			return nil
		}}
	if _, err := e.BuyLabel(context.Background(), l); err != nil {
		t.Fatal(err)
	}
	if len(reported) != 1 || reported[0] != "shp_2" || buysThen != 0 {
		t.Fatalf("reported %v with %d buys at the time", reported, buysThen)
	}
}

func TestEasyPostDoesNotBuyWhenTheDraftCannotBeKept(t *testing.T) {
	d := eptest.New(t, epRates, []eptest.Rate{{ID: "rate_x", Carrier: "DHLExpress", Service: "ExpressWorldwide", Amount: "118.00", Currency: "USD", Days: 3}})
	d.Gone = true
	e := newEP(t, d)
	q := epRequest()
	rates, _ := e.Quote(context.Background(), q)
	keep := errors.New("database down")
	l := LabelRequest{Reference: "o", Rate: rates[0], From: q.From, To: q.To, Parcel: q.Parcel, Customs: q.Customs, International: true,
		Progress: func(string) error { return keep }}
	if _, err := e.BuyLabel(context.Background(), l); !errors.Is(err, keep) || d.Count("POST /shipments/shp_2/buy") != 0 {
		t.Fatalf("%v after %d buys", err, d.Count("POST /shipments/shp_2/buy"))
	}
}
