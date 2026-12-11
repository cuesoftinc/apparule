package shipping

import (
	"context"
	"crypto/hmac"
	"crypto/sha512"
	"encoding/hex"
	"encoding/json"
	"errors"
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
}

func newTerminal(t *testing.T, rates string, calls *terminalCalls) *Terminal {
	t.Helper()
	calls.body = map[string]map[string]any{}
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
			_, _ = w.Write([]byte(`{"status":true,"data":{"id":"addr-` + in["country"].(string) + `","address_id":"AD-1"}}`))
		case r.URL.Path == "/packaging":
			_, _ = w.Write([]byte(`{"status":true,"data":{"id":"pack-1","packaging_id":"PA-1"}}`))
		case r.URL.Path == "/parcels":
			_, _ = w.Write([]byte(`{"status":true,"data":{"id":"parcel-1","parcel_id":"PC-1"}}`))
		case r.URL.Path == "/shipments" && r.Method == http.MethodPost:
			_, _ = w.Write([]byte(`{"status":true,"data":{"id":"SH-1","shipment_id":"SH-1","status":"draft"}}`))
		case r.URL.Path == "/rates/shipment":
			if r.URL.Query().Get("shipment_id") != "SH-1" || r.URL.Query().Get("currency") != "USD" {
				t.Errorf("rates query: %s", r.URL.RawQuery)
			}
			_, _ = w.Write([]byte(rates))
		case r.URL.Path == "/shipments/pickup":
			_, _ = w.Write([]byte(`{"status":true,"data":{"shipment_id":"SH-1","status":"confirmed","extras":{"tracking_number":"TRK123","tracking_url":"https://t/x"}}}`))
		case r.URL.Path == "/shipments/SH-1":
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
 {"id":"rt-1","rate_id":"RT-1","amount":120.5,"currency":"USD","carrier_name":"DHL Express","carrier_rate_description":"Express","includes_insurance":false,"insurance_coverage":2000,"insurance_fee":15.25},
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
	if got := strings.Join(calls.paths, ","); got != "POST /addresses,POST /addresses,POST /packaging,POST /parcels,POST /shipments,GET /rates/shipment" {
		t.Fatalf("calls: %s", got)
	}
	item := calls.body["POST /parcels"]["items"].([]any)[0].(map[string]any)
	if item["hs_code"] != "620442" || item["value"] != float64(500) || item["quantity"] != float64(1) {
		t.Errorf("customs line: %v", item)
	}
	if calls.body["POST /shipments"]["shipment_purpose"] != "commercial" || calls.body["POST /shipments"]["address_from"] != "addr-NG" {
		t.Errorf("shipment: %v", calls.body["POST /shipments"])
	}
	// DHL: fee priced and coverage 2000 covers 500. Aramex: no insurance at all
	// (InsuredCents 0, so the service refuses it). UPS: includes it, but its
	// coverage of 100 is under 500 (InsuredCents 0). FedEx: wrong currency, dropped.
	if len(rates) != 3 || rates[1].InsuredCents != 0 || rates[2].InsuredCents != 0 {
		t.Fatalf("%d rates: %+v", len(rates), rates)
	}
	r := rates[0]
	if r.ID != "terminal:SH-1:rt-1" || r.Carrier != "dhl express" || r.AmountCents != 12_050 || r.InsuranceCents != 1_525 || r.InsuredCents != 500_00 || r.Total() != 13_575 {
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
	if label.TrackingNumber != "TRK123" || label.CarrierRef != "SH-1" || label.LabelURL != "https://files/label.pdf" || label.CostCents != 13_575 {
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
