package shipping

import (
	"context"
	"crypto/hmac"
	"crypto/sha512"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"
)

// Hand-written to the shapes docs.terminal.africa/tship documents; not
// recordings. The Terminal type lists what the docs do not say.

type terminalCalls struct {
	mu    sync.Mutex
	paths []string
	body  map[string]map[string]any
	// drafts counts the draft shipments made; the nth is "SH-n".
	drafts int
	// pickups lists every pickup request sent, in order.
	pickups []map[string]any
	// gonePickups is how many pickup requests are answered 404 before one succeeds.
	gonePickups int
	// premium is what the premium table answers, in the quote's currency; failPremium is the status it answers with instead when set.
	premium     float64
	failPremium int
	// parcels and packages list every parcel and packaging request sent.
	parcels, packages []map[string]any
}

func newTerminal(t *testing.T, rates string, calls *terminalCalls) *Terminal {
	t.Helper()
	calls.body = map[string]map[string]any{}
	if calls.premium == 0 {
		calls.premium = 7.5
	}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls.mu.Lock()
		defer calls.mu.Unlock()
		calls.paths = append(calls.paths, r.Method+" "+r.URL.Path)
		if r.Header.Get("Authorization") != "Bearer sk_test_abc" {
			t.Errorf("bearer auth: %q", r.Header.Get("Authorization"))
		}
		var in map[string]any
		raw, _ := io.ReadAll(r.Body)
		_ = json.Unmarshal(raw, &in)
		calls.body[r.Method+" "+r.URL.Path] = in
		switch {
		case r.URL.Path == "/addresses":
			// As Terminal answers (11 Dec 2026, read live): the address carries its own address_id and no id.
			_, _ = w.Write([]byte(`{"status":true,"data":{"address_id":"AD-1"}}`))
		case r.URL.Path == "/insurance/premium":
			if calls.failPremium != 0 {
				w.WriteHeader(calls.failPremium)
				_, _ = w.Write([]byte(`{"status":false,"message":"no"}`))
				return
			}
			_, _ = w.Write([]byte(fmt.Sprintf(`{"status":true,"message":"Insurance premium for parcel retrieved successfully","data":{"premium":%v,"currency":%q}}`, calls.premium, in["currency"])))
		case r.URL.Path == "/states":
			_, _ = w.Write([]byte(`{"status":true,"data":[{"name":"Ashanti Region"},{"name":"Greater Accra"},{"name":"Lagos"}]}`))
		case r.URL.Path == "/packaging":
			calls.packages = append(calls.packages, in)
			_, _ = w.Write([]byte(`{"status":true,"data":{"id":"pack-1","packaging_id":"PA-1"}}`))
		case r.URL.Path == "/parcels":
			calls.parcels = append(calls.parcels, in)
			_, _ = w.Write([]byte(`{"status":true,"data":{"id":"parcel-1","parcel_id":"PC-1"}}`))
		case r.URL.Path == "/shipments" && r.Method == http.MethodPost:
			calls.drafts++
			_, _ = w.Write([]byte(fmt.Sprintf(`{"status":true,"data":{"shipment_id":"SH-%d","status":"draft"}}`, calls.drafts)))
		case r.URL.Path == "/rates/shipment":
			if !strings.HasPrefix(r.URL.Query().Get("shipment_id"), "SH-") || r.URL.Query().Get("currency") != "USD" {
				t.Errorf("rates query: %s", r.URL.RawQuery)
			}
			_, _ = w.Write([]byte(rates))
		case r.URL.Path == "/shipments/pickup":
			calls.pickups = append(calls.pickups, in)
			if calls.gonePickups > 0 {
				calls.gonePickups--
				w.WriteHeader(http.StatusNotFound)
				_, _ = w.Write([]byte(`{"status":false,"message":"Shipment not found"}`))
				return
			}
			_, _ = w.Write([]byte(`{"status":true,"data":{"shipment_id":"` + in["shipment_id"].(string) + `","status":"confirmed","extras":{"tracking_number":"TRK123","tracking_url":"https://t/x"}}}`))
		case strings.HasPrefix(r.URL.Path, "/shipments/SH-"):
			_, _ = w.Write([]byte(`{"status":true,"data":{"shipment_id":"SH-1","status":"in-transit","extras":{"tracking_number":"TRK123","shipping_label_url":"https://files/label.pdf"},
				"events":[{"id":"e1","status":"confirmed","description":"Booked","created_at":"2026-12-09T08:00:00Z"},{"id":"e2","status":"in-transit","description":"Picked up","location":"Lagos","created_at":"2026-12-09T12:00:00Z"}]}}`))
		default:
			t.Errorf("unexpected call %s %s", r.Method, r.URL.Path)
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	t.Cleanup(srv.Close)
	tm := NewTerminal(Config{Carrier: "terminal", APIKey: "sk_test_abc", WebhookSecret: "whsec", BaseURL: srv.URL}, srv.Client())
	tm.Now = func() time.Time { return time.Date(2026, 12, 9, 10, 0, 0, 0, time.UTC) }
	return tm
}

const terminalRates = `{"status":true,"data":[
 {"id":"rt-1","rate_id":"RT-1","amount":120.5,"currency":"USD","carrier_name":"DHL Express","carrier_rate_description":"Express","delivery_time":"2 - 4 days","includes_insurance":false,"insurance_coverage":2000,"insurance_fee":15.25},
 {"id":"rt-2","rate_id":"RT-2","amount":80,"currency":"USD","carrier_name":"Aramex","carrier_rate_description":"Priority"},
 {"id":"rt-3","rate_id":"RT-3","amount":95,"currency":"USD","carrier_name":"UPS","carrier_rate_description":"Saver","includes_insurance":true,"insurance_coverage":100,"insurance_fee":0},
 {"id":"rt-4","rate_id":"RT-4","amount":70,"currency":"EUR","carrier_name":"FedEx","carrier_rate_description":"Intl","insurance_fee":5}
]}`

func terminalRequest() QuoteRequest {
	return QuoteRequest{From: addr("NG", "100001"), To: addr("US", "94107"), Parcel: DefaultParcel("dress"), Currency: "USD", International: true, InsuredCents: 500_00,
		Customs: []Item{{Description: "Ankara dress", HSCode: "620442", OriginCountry: "NG", Quantity: 1, DeclaredCents: 500_00}}}
}

func TestTerminalQuoteBuildsTheShipmentAndKeepsOnlyRatesThatInsureTheDeclaredValue(t *testing.T) {
	calls := &terminalCalls{}
	tm := newTerminal(t, terminalRates, calls)
	rates, err := tm.Quote(context.Background(), terminalRequest())
	if err != nil {
		t.Fatal(err)
	}
	if got := strings.Join(calls.paths, ","); got != "GET /states,POST /addresses,GET /states,POST /addresses,POST /packaging,POST /parcels,POST /shipments,GET /rates/shipment,POST /insurance/premium" {
		t.Fatalf("calls: %s", got)
	}
	item := calls.body["POST /parcels"]["items"].([]any)[0].(map[string]any)
	if item["hs_code"] != "620442" || item["value"] != float64(500) || item["quantity"] != float64(1) {
		t.Errorf("customs line: %v", item)
	}
	if calls.body["POST /shipments"]["shipment_purpose"] != "commercial" || calls.body["POST /shipments"]["address_from"] != "AD-1" {
		t.Errorf("shipment: %v", calls.body["POST /shipments"])
	}
	// DHL: fee priced and coverage 2000 covers 500. Aramex: no insurance at all
	// (InsuredCents 0, so the service refuses it). UPS: includes it, but its
	// coverage of 100 is under 500 (InsuredCents 0). FedEx: wrong currency, dropped.
	// Aramex and UPS carry no usable insurance of their own, so they are insured through Terminal's premium table:
	// the 7.50 it answered for 500, added at cost with no margin.
	if len(rates) != 3 || rates[1].InsuredCents != 500_00 || rates[1].InsuranceCents != 750 || rates[2].InsuredCents != 500_00 || rates[2].InsuranceCents != 750 {
		t.Fatalf("%d rates: %+v", len(rates), rates)
	}
	if p := calls.body["POST /insurance/premium"]; p["currency"] != "USD" || p["parcel_value"] != float64(500) || p["insurance_type"] != "export" {
		t.Fatalf("premium request: %v", p)
	}
	r := rates[0]
	if r.ID != "terminal:SH-1:RT-1:"+fingerprint(terminalRequest().Parcel, terminalRequest().Customs) || r.EtaMinDays != 2 || r.EtaMaxDays != 4 || r.Carrier != "dhl express" || r.AmountCents != 12_050 || r.InsuranceCents != 1_525 || r.InsuredCents != 500_00 || r.Total() != 13_575 {
		t.Fatalf("rate %+v", r)
	}
}

func TestTerminalQuoteRefusesCurrenciesItDoesNotQuoteIn(t *testing.T) {
	calls := &terminalCalls{}
	tm := newTerminal(t, terminalRates, calls)
	q := terminalRequest()
	q.Currency = "XOF"
	if _, err := tm.Quote(context.Background(), q); !errors.Is(err, ErrNoRates) || len(calls.paths) != 0 {
		t.Fatalf("%v after %d calls", err, len(calls.paths))
	}
}

func TestTerminalBuyLabelBooksTheQuotedRateWithInsuranceAndReadsTheLabel(t *testing.T) {
	calls := &terminalCalls{}
	tm := newTerminal(t, terminalRates, calls)
	rate := Rate{ID: "terminal:SH-1:rt-1", Currency: "USD", AmountCents: 12_050, InsuranceCents: 1_525, InsuredCents: 500_00}
	label, err := tm.BuyLabel(context.Background(), LabelRequest{Reference: "o1", Rate: rate, International: true})
	if err != nil {
		t.Fatal(err)
	}
	book := calls.body["POST /shipments/pickup"]
	if book["rate_id"] != "rt-1" || book["shipment_id"] != "SH-1" || book["purchase_insurance"] != true || book["duty_payer"] != "receiver" {
		t.Errorf("booking: %v", book)
	}
	if label.TrackingNumber != "TRK123" || label.CarrierRef != "SH-1" || label.LabelURL != "https://files/label.pdf" || label.CostCents != 13_575 || label.TrackingURL != "https://t/x" || label.Carrier != "terminal" {
		t.Fatalf("label %+v", label)
	}
	if _, err := tm.BuyLabel(context.Background(), LabelRequest{Rate: Rate{ID: "dhl:P"}}); !errors.Is(err, ErrUnavailable) {
		t.Fatalf("another carrier's rate: %v", err)
	}
}

func TestTerminalTrackReadsTheShipmentByItsId(t *testing.T) {
	calls := &terminalCalls{}
	tm := newTerminal(t, terminalRates, calls)
	events, err := tm.Track(context.Background(), "TRK123", "SH-1")
	if err != nil || len(events) != 2 || events[1].Status != StatusInTransit || events[0].Status != StatusLabelCreated {
		t.Fatalf("%+v %v", events, err)
	}
	if _, err := tm.Track(context.Background(), "TRK123", ""); !errors.Is(err, ErrUnavailable) {
		t.Fatalf("no shipment id: %v", err)
	}
	for in, want := range map[string]string{"delivered": StatusDelivered, "in-transit": StatusInTransit, "cancelled": StatusException, "confirmed": StatusLabelCreated} {
		if terminalStatus(in) != want {
			t.Errorf("%s -> %s", in, terminalStatus(in))
		}
	}
}

func signTerminal(secret string, body []byte) string {
	m := hmac.New(sha512.New, []byte(secret))
	m.Write(body)
	return hex.EncodeToString(m.Sum(nil))
}

func TestTerminalWebhookIsCheckedAndAppliedOrIgnored(t *testing.T) {
	tm := NewTerminal(Config{WebhookSecret: "whsec"}, nil)
	tm.Now = func() time.Time { return time.Date(2026, 12, 12, 9, 0, 0, 0, time.UTC) }
	body := []byte(`{"event":"shipment.delivered","data":{"shipment_id":"SH-1","status":"delivered","extras":{"tracking_number":"TRK123"}}}`)
	if _, _, err := tm.ParseWebhook(body, "nope"); !errors.Is(err, ErrBadSignature) {
		t.Fatal("a bad signature must fail")
	}
	if _, _, err := NewTerminal(Config{}, nil).ParseWebhook(body, signTerminal("", body)); !errors.Is(err, ErrBadSignature) {
		t.Fatal("no secret fails closed")
	}
	tn, events, err := tm.ParseWebhook(body, signTerminal("whsec", body))
	if err != nil || tn != "TRK123" || Latest(events) != StatusDelivered {
		t.Fatalf("%q %+v %v", tn, events, err)
	}
	other := []byte(`{"event":"address.created","data":{"id":"a"}}`)
	if tn, events, err := tm.ParseWebhook(other, signTerminal("whsec", other)); err != nil || tn != "" || events != nil {
		t.Fatalf("an event about something else is acknowledged and ignored: %q %v %v", tn, events, err)
	}
}

func TestOpenPicksTheLiveAdaptersAndTheyAdmitTheyAreUnverified(t *testing.T) {
	for _, name := range []string{"dhl", "terminal"} {
		c, err := Open(Config{Carrier: name, APIKey: "k", APISecret: "s", AccountNumber: "a"})
		u, ok := c.(Unverified)
		if err != nil || c.Name() != name || !ok || !u.Unverified() {
			t.Errorf("%s: %T %v", name, c, err)
		}
	}
	c, _ := Open(Config{Carrier: "fake"})
	if u, ok := c.(Unverified); !ok || u.Unverified() {
		t.Error("the fake needs no warning")
	}
}

func TestTerminalReadsTheDaysOutOfItsDeliveryTime(t *testing.T) {
	for in, want := range map[string][2]int{
		"2 - 4 days": {2, 4}, "3 days": {3, 3}, "1-2 business days": {1, 2}, "48 hours": {2, 2}, "6 hrs": {1, 1}, "1 week": {7, 7}, "1 - 2 weeks": {7, 14},
		"4 - 2 days": {2, 4}, "": {0, 0}, "next day": {0, 0},
	} {
		if lo, hi := parseEta(in); lo != want[0] || hi != want[1] {
			t.Errorf("%q: %d-%d, want %d-%d", in, lo, hi, want[0], want[1])
		}
	}
}

func terminalLabelRequest(tm *Terminal, parcel Parcel, expiresIn time.Duration) LabelRequest {
	q := terminalRequest()
	rates, _ := tm.Quote(context.Background(), q)
	rate := rates[0]
	rate.ExpiresAt = tm.Now().Add(expiresIn)
	return LabelRequest{Reference: "o1", Rate: rate, From: q.From, To: q.To, Parcel: parcel, Customs: q.Customs, International: true}
}

func TestTerminalQuotesAgainWhenTheDraftHasExpiredAndBuysTheSameServiceNoDearer(t *testing.T) {
	calls := &terminalCalls{}
	tm := newTerminal(t, terminalRates, calls)
	l := terminalLabelRequest(tm, terminalRequest().Parcel, -time.Minute) // the label is bought long after the 15 minutes
	label, err := tm.BuyLabel(context.Background(), l)
	if err != nil {
		t.Fatal(err)
	}
	if calls.drafts != 2 || len(calls.pickups) != 1 || calls.pickups[0]["shipment_id"] != "SH-2" || calls.pickups[0]["rate_id"] != "RT-1" {
		t.Fatalf("the label must be bought from the fresh draft: %d drafts, pickups %v", calls.drafts, calls.pickups)
	}
	if label.CarrierRef != "SH-2" || label.Carrier != "dhl express" {
		t.Fatalf("label %+v", label)
	}
}

func TestTerminalQuotesAgainForTheParcelTheDesignerEditedAndSendsIt(t *testing.T) {
	calls := &terminalCalls{}
	tm := newTerminal(t, terminalRates, calls)
	heavier := terminalRequest().Parcel
	heavier.WeightG, heavier.LengthCM = 2400, 55
	l := terminalLabelRequest(tm, terminalRequest().Parcel, time.Hour) // still within its draft life, but for another parcel
	l.Parcel = heavier
	if _, err := tm.BuyLabel(context.Background(), l); err != nil {
		t.Fatal(err)
	}
	if calls.drafts != 2 || calls.pickups[0]["shipment_id"] != "SH-2" {
		t.Fatalf("a parcel edited after the quote was bought as quoted: %d drafts, %v", calls.drafts, calls.pickups)
	}
	pack := calls.packages[len(calls.packages)-1]
	item := calls.parcels[len(calls.parcels)-1]["items"].([]any)[0].(map[string]any)
	if pack["length"] != float64(55) || item["weight"] != 2.4 {
		t.Fatalf("the edited parcel did not reach Terminal: packaging %v item %v", pack, item)
	}
}

func TestTerminalBuysAgainWhenTheDraftIsGoneAndNeverBuysADearerRate(t *testing.T) {
	calls := &terminalCalls{gonePickups: 1}
	tm := newTerminal(t, terminalRates, calls)
	l := terminalLabelRequest(tm, terminalRequest().Parcel, time.Hour)
	if _, err := tm.BuyLabel(context.Background(), l); err != nil {
		t.Fatal(err)
	}
	if len(calls.pickups) != 2 || calls.pickups[1]["shipment_id"] != "SH-2" {
		t.Fatalf("a 404 on the stale draft must re-quote once: %v", calls.pickups)
	}
	// What was paid is less than the fresh rate: the label is refused, not bought dearer.
	l.Rate.AmountCents -= 1_000
	l.Rate.ExpiresAt = tm.Now().Add(-time.Minute)
	if _, err := tm.BuyLabel(context.Background(), l); !errors.Is(err, ErrRateGone) {
		t.Fatalf("a dearer fresh rate: %v", err)
	}
}

func TestTerminalSignsItsWebhooksInItsOwnHeader(t *testing.T) {
	if NewTerminal(Config{}, nil).SignatureHeader() != "X-Terminal-Signature" {
		t.Fatal("header")
	}
}

func TestTerminalSendsTheReceiversEmail(t *testing.T) {
	calls := &terminalCalls{}
	tm := newTerminal(t, terminalRates, calls)
	q := terminalRequest()
	q.To.Email = "amy@example.com"
	if _, err := tm.Quote(context.Background(), q); err != nil {
		t.Fatal(err)
	}
	if calls.body["POST /addresses"]["email"] != "amy@example.com" {
		t.Fatalf("the receiver's address: %v", calls.body["POST /addresses"])
	}
}

func TestTerminalFindLabelReadsBackBookedShipmentsOnly(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/shipments/SH-1":
			_, _ = w.Write([]byte(`{"status":true,"data":{"shipment_id":"SH-1","status":"confirmed","extras":{"tracking_number":"TRK9","shipping_label_url":"https://files/l.pdf","tracking_url":"https://t/9"}}}`))
		case "/shipments/SH-2":
			_, _ = w.Write([]byte(`{"status":true,"data":{"shipment_id":"SH-2","status":"draft","extras":{}}}`))
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	t.Cleanup(srv.Close)
	tm := NewTerminal(Config{APIKey: "k", BaseURL: srv.URL}, srv.Client())
	ctx := context.Background()
	l := LabelRequest{Rate: Rate{ID: "terminal:SH-2:rt-1:x", Carrier: "dhl express", AmountCents: 100, InsuranceCents: 5}}
	if got, err := tm.FindLabel(ctx, l); err != nil || got != nil {
		t.Fatalf("a draft is no purchase: %+v %v", got, err)
	}
	l.Tried = []string{"SH-3", "SH-1"}
	got, err := tm.FindLabel(ctx, l)
	if err != nil || got == nil || got.TrackingNumber != "TRK9" || got.CarrierRef != "SH-1" || got.CostCents != 105 || got.Carrier != "dhl express" {
		t.Fatalf("%+v %v", got, err)
	}
}

func TestTerminalReportsTheDraftItBuysFromBeforeBuying(t *testing.T) {
	calls := &terminalCalls{}
	tm := newTerminal(t, terminalRates, calls)
	var reported []string
	var pickupsThen int
	l := terminalLabelRequest(tm, terminalRequest().Parcel, -time.Minute)
	l.Progress = func(ref string) error { reported = append(reported, ref); pickupsThen = len(calls.pickups); return nil }
	if _, err := tm.BuyLabel(context.Background(), l); err != nil {
		t.Fatal(err)
	}
	if len(reported) != 1 || reported[0] != "SH-2" || pickupsThen != 0 {
		t.Fatalf("reported %v with %d pickups at the time", reported, pickupsThen)
	}
}

func TestTerminalDoesNotBookWhenTheDraftCannotBeKept(t *testing.T) {
	calls := &terminalCalls{}
	tm := newTerminal(t, terminalRates, calls)
	keep := errors.New("database down")
	l := terminalLabelRequest(tm, terminalRequest().Parcel, -time.Minute)
	l.Progress = func(string) error { return keep }
	if _, err := tm.BuyLabel(context.Background(), l); !errors.Is(err, keep) || len(calls.pickups) != 0 {
		t.Fatalf("%v after %d pickups", err, len(calls.pickups))
	}
}

// Terminal refuses a state that is not on its list, so a written name is matched to the listed one.
func TestMatchStateFindsTheNameTerminalLists(t *testing.T) {
	list := []string{"Ashanti Region", "Greater Accra", "Lagos", "Nairobi County"}
	for in, want := range map[string]string{
		"Greater Accra Region": "Greater Accra", "ashanti": "Ashanti Region", "Lagos State": "Lagos", "Nairobi": "Nairobi County",
		"Narnia": "Narnia", "": "",
	} {
		if got := matchState(list, in); got != want {
			t.Errorf("%q: %q, want %q", in, got, want)
		}
	}
	if got := matchState(nil, "Greater Accra Region"); got != "Greater Accra Region" {
		t.Errorf("no list sends the name as written: %q", got)
	}
}

func TestTerminalSendsTheStateNameItsOwnListUses(t *testing.T) {
	calls := &terminalCalls{}
	tm := newTerminal(t, terminalRates, calls)
	q := terminalRequest()
	q.From = Address{Name: "Kofi Maker", Phone: "+233201112222", Line1: "12 Oxford Street", City: "Accra", State: "Greater Accra Region", PostalCode: "GA-039-5028", Country: "GH"}
	q.To = q.From
	if _, err := tm.Quote(context.Background(), q); err != nil {
		t.Fatal(err)
	}
	if got := calls.body["POST /addresses"]["state"]; got != "Greater Accra" {
		t.Fatalf("the first address went out with state %v, not Terminal's own name", got)
	}
}

// A rate with no insurance of its own is insured by Terminal's premium for the declared value, and the pickup buys it.
func TestTerminalInsuresARateWithItsPremiumAndBuysItAtPickup(t *testing.T) {
	calls := &terminalCalls{premium: 12.34}
	tm := newTerminal(t, terminalRates, calls)
	q := terminalRequest()
	rates, err := tm.Quote(context.Background(), q)
	if err != nil {
		t.Fatal(err)
	}
	aramex := rates[1]
	if aramex.Carrier != "aramex" || aramex.InsuranceCents != 1234 || aramex.InsuredCents != q.InsuredCents || aramex.Total() != 8000+1234 {
		t.Fatalf("aramex %+v", aramex)
	}
	aramex.ExpiresAt = tm.Now().Add(time.Hour)
	if _, err := tm.BuyLabel(context.Background(), LabelRequest{Reference: "o2", Rate: aramex, From: q.From, To: q.To, Parcel: q.Parcel, Customs: q.Customs, International: true}); err != nil {
		t.Fatal(err)
	}
	if len(calls.pickups) != 1 || calls.pickups[0]["purchase_insurance"] != true {
		t.Fatalf("the pickup must buy the insurance: %v", calls.pickups)
	}
}

// A value Terminal will not insure leaves the rate uninsurable (the service then drops it); a premium table that is down is an outage, not a missing route.
func TestTerminalPremiumRefusedOrDown(t *testing.T) {
	calls := &terminalCalls{failPremium: 422}
	tm := newTerminal(t, terminalRates, calls)
	rates, err := tm.Quote(context.Background(), terminalRequest())
	if err != nil {
		t.Fatalf("a refused premium still returns the rates that insure themselves: %v", err)
	}
	if rates[1].InsuredCents != 0 || rates[2].InsuredCents != 0 || rates[0].InsuredCents != 500_00 {
		t.Fatalf("rates %+v", rates)
	}
	calls = &terminalCalls{failPremium: 503}
	tm = newTerminal(t, terminalRates, calls)
	if _, err := tm.Quote(context.Background(), terminalRequest()); !errors.Is(err, ErrUnavailable) {
		t.Fatalf("a premium table that is down: %v", err)
	}
}
