// Package eptest is an httptest double of the EasyPost API for the tests of
// the adapter and of the service on top of it. It speaks the shapes the
// adapter's header lists, written from the public reference; it is not a recording.
package eptest

import (
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"sync"
	"testing"
)

// Key is the API key the double accepts, as basic auth with no password.
const Key = "EZTKkey"

// Rate is a rate the double offers.
type Rate struct {
	ID, Carrier, Service, Amount, Currency string
	Days                                   int
}

func (r Rate) JSON() string {
	out, _ := json.Marshal(struct {
		ID           string `json:"id"`
		Carrier      string `json:"carrier"`
		Service      string `json:"service"`
		Rate         string `json:"rate"`
		Currency     string `json:"currency"`
		DeliveryDays int    `json:"delivery_days"`
	}{r.ID, r.Carrier, r.Service, r.Amount, r.Currency, r.Days})
	return string(out)
}

// Double is the server. Rates holds the rates of each draft shipment in turn
// (the first quote reads Rates[0], a re-quote Rates[1]); the last list repeats.
type Double struct {
	URL string
	// Gone makes the first draft shipment unbuyable, as a deleted or expired draft answers 404.
	Gone  bool
	Rates [][]Rate
	// Tracker is the tracker JSON a shipment and a tracking lookup answer with.
	Tracker string

	mu        sync.Mutex
	shipments int
	// Calls lists "METHOD /path" in order; Bodies keeps each call's decoded body.
	Calls  []string
	Bodies map[string][]map[string]any
	// Headers keeps the headers of each call, in the order of Bodies.
	Headers map[string][]http.Header
	Buys    int
	bought  map[string]string // shipment id to the rate bought from it
}

// DefaultTracker is a tracker in transit with an unknown checkpoint EasyPost sends.
const DefaultTracker = `{"id":"trk_1","tracking_code":"EZTRACK","status":"in_transit","public_url":"https://track.easypost.com/x","tracking_details":[
 {"message":"Shipment information received","status":"pre_transit","datetime":"2026-12-09T08:00:00Z","tracking_location":{"city":"Lagos","state":"LA","country":"NG"}},
 {"message":"Departed facility","status":"in_transit","datetime":"2026-12-09T14:30:00Z","tracking_location":{"city":"Lagos","country":"NG"}},
 {"message":"No idea","status":"unknown","datetime":"2026-12-09T15:00:00Z"}]}`

// New starts the double and stops it with the test.
func New(t *testing.T, rates ...[]Rate) *Double {
	t.Helper()
	d := &Double{Rates: rates, Tracker: DefaultTracker, Bodies: map[string][]map[string]any{}, Headers: map[string][]http.Header{}, bought: map[string]string{}}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { d.serve(t, w, r) }))
	t.Cleanup(srv.Close)
	d.URL = srv.URL
	return d
}

// Body returns the nth decoded body sent to "METHOD /path".
func (d *Double) Body(call string, n int) map[string]any {
	d.mu.Lock()
	defer d.mu.Unlock()
	if n >= len(d.Bodies[call]) {
		return nil
	}
	return d.Bodies[call][n]
}

// Header returns the headers of the nth call to "METHOD /path".
func (d *Double) Header(call string, n int) http.Header {
	d.mu.Lock()
	defer d.mu.Unlock()
	if n >= len(d.Headers[call]) {
		return nil
	}
	return d.Headers[call][n]
}

// Count says how many times "METHOD /path" was called.
func (d *Double) Count(call string) int {
	d.mu.Lock()
	defer d.mu.Unlock()
	return len(d.Bodies[call])
}

func (d *Double) shipment(n int) string {
	list := d.Rates[min(n, len(d.Rates))-1]
	rates := make([]json.RawMessage, len(list))
	for i, r := range list {
		rates[i] = json.RawMessage(r.JSON())
	}
	out, _ := json.Marshal(struct {
		ID       string            `json:"id"`
		Rates    []json.RawMessage `json:"rates"`
		Messages []string          `json:"messages"`
	}{fmt.Sprintf("shp_%d", n), rates, []string{}})
	return string(out)
}

func (d *Double) serve(t *testing.T, w http.ResponseWriter, r *http.Request) {
	d.mu.Lock()
	defer d.mu.Unlock()
	w.Header().Set("Content-Type", "application/json")
	key := r.Method + " " + r.URL.Path
	d.Calls = append(d.Calls, key)
	if u, p, ok := r.BasicAuth(); !ok || u != Key || p != "" {
		t.Errorf("basic auth: %q %q %v", u, p, ok)
	}
	var in map[string]any
	raw, _ := io.ReadAll(r.Body)
	_ = json.Unmarshal(raw, &in)
	d.Bodies[key] = append(d.Bodies[key], in)
	d.Headers[key] = append(d.Headers[key], r.Header.Clone())
	switch {
	case key == "POST /shipments":
		d.shipments++
		_, _ = w.Write([]byte(d.shipment(d.shipments)))
	case strings.HasSuffix(r.URL.Path, "/buy"):
		d.Buys++
		id := strings.TrimSuffix(strings.TrimPrefix(r.URL.Path, "/shipments/"), "/buy")
		if d.Gone && id == "shp_1" {
			w.WriteHeader(http.StatusNotFound)
			_, _ = w.Write([]byte(`{"error":{"code":"SHIPMENT.NOT_FOUND","message":"The requested resource could not be found."}}`))
			return
		}
		rate := in["rate"].(map[string]any)["id"].(string)
		fee := "0.00"
		if ins, ok := in["insurance"].(string); ok { // 1 % of the insured value, one dollar at least
			v, _ := strconv.ParseFloat(ins, 64)
			fee = fmt.Sprintf("%.2f", max(1, v/100))
		}
		d.bought[id] = rate
		_, _ = w.Write([]byte(d.purchased(id, rate, fee)))
	case strings.HasPrefix(r.URL.Path, "/shipments/") && r.Method == http.MethodGet && d.bought[strings.TrimPrefix(r.URL.Path, "/shipments/")] != "":
		id := strings.TrimPrefix(r.URL.Path, "/shipments/")
		_, _ = w.Write([]byte(d.purchased(id, d.bought[id], "1.00")))
	case strings.HasPrefix(r.URL.Path, "/shipments/") && r.Method == http.MethodGet && d.Gone && strings.TrimPrefix(r.URL.Path, "/shipments/") == "shp_1":
		w.WriteHeader(http.StatusNotFound)
		_, _ = w.Write([]byte(`{"error":{"code":"SHIPMENT.NOT_FOUND","message":"The requested resource could not be found."}}`))
	case strings.HasPrefix(r.URL.Path, "/shipments/") && r.Method == http.MethodGet:
		_, _ = w.Write([]byte(`{"id":"shp_1","tracker":` + d.Tracker + `}`))
	case r.URL.Path == "/trackers":
		_, _ = w.Write([]byte(`{"trackers":[` + d.Tracker + `]}`))
	default:
		t.Errorf("unexpected call %s", key)
		w.WriteHeader(http.StatusNotFound)
	}
}

// purchased is a shipment as EasyPost answers once its rate was bought: the label, the forms, the tracker and the fees.
func (d *Double) purchased(id, rate, fee string) string {
	postage, unit := "120.50", "USD"
	for _, list := range d.Rates {
		for _, rt := range list {
			if rt.ID == rate {
				postage, unit = rt.Amount, rt.Currency
			}
		}
	}
	return fmt.Sprintf(`{"id":%q,"tracking_code":"EZ%s","postage_label":{"label_url":"https://files/%s.png","label_pdf_url":"https://files/%s.pdf","label_file_type":"application/pdf"},
		"forms":[{"form_type":"commercial_invoice","form_url":"https://files/%s-ci.pdf"},{"form_type":"other","form_url":"https://files/x"}],
		"tracker":{"id":"trk_1","public_url":"https://track.easypost.com/%s"},
		"selected_rate":{"id":%q,"carrier":"DHLExpress","service":"ExpressWorldwide","rate":%q,"currency":%q},
		"fees":[{"type":"LabelFee","amount":"0.00"},{"type":"InsuranceFee","amount":%q}]}`, id, id, id, id, id, id, rate, postage, unit, fee)
}
