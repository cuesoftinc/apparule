package shipping

import (
	"context"
	"crypto/hmac"
	"crypto/sha512"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"strings"
	"time"
)

// Terminal is Terminal Africa's TShip API: one integration over DHL, UPS,
// Aramex, FedEx and local couriers, built for African origins.
//
// UNVERIFIED: the endpoints, methods, headers, the rate's insurance fields,
// the X-Terminal-Signature check (HMAC-SHA512 of the raw body) and the shipment
// statuses are from docs.terminal.africa/tship. Not documented there, and
// assumed here: the shape of a shipment event and of the webhook's data, the
// unit of the rate's `amount` (major units, transport only), the meaning of
// `insurance_coverage`, and where customs data goes (parcel item `hs_code`). It
// has been run only against hand-written fixtures, never against Terminal.
type Terminal struct {
	cfg    Config
	client *http.Client
	Now    func() time.Time
}

const terminalProduction = "https://api.terminal.africa/v1"

// terminalCurrencies are the currencies Terminal's rates come in.
var terminalCurrencies = map[string]bool{"AED": true, "AUD": true, "CAD": true, "CNY": true, "EUR": true, "GBP": true, "GHS": true, "HKD": true, "KES": true, "NGN": true, "TZS": true, "UGX": true, "USD": true, "ZAR": true}

func NewTerminal(c Config, client *http.Client) *Terminal {
	if c.BaseURL == "" {
		c.BaseURL = terminalProduction
	}
	return &Terminal{cfg: c, client: client, Now: time.Now}
}

func (*Terminal) Name() string     { return "terminal" }
func (*Terminal) Unverified() bool { return true }

func (t *Terminal) headers() map[string]string {
	return map[string]string{"Authorization": "Bearer " + t.cfg.APIKey}
}

func (t *Terminal) call(ctx context.Context, method, path string, in, out any) error {
	return doJSON(ctx, t.client, method, t.cfg.BaseURL+path, t.headers(), in, out)
}

// terminalData wraps the one id or object Terminal answers with.
type terminalData[T any] struct {
	Status  bool   `json:"status"`
	Message string `json:"message"`
	Data    T      `json:"data"`
}

func (t *Terminal) address(ctx context.Context, a Address) (string, error) {
	first, last, _ := strings.Cut(a.Name, " ")
	if last == "" {
		last = first
	}
	body := map[string]any{
		"first_name": first, "last_name": last, "name": a.Name, "phone": a.Phone, "line1": a.Line1,
		"city": a.City, "state": a.State, "country": a.Country, "zip": a.PostalCode, "is_residential": true,
	}
	if a.Line2 != nil {
		body["line2"] = *a.Line2
	}
	var res terminalData[struct {
		AddressID string `json:"address_id"`
		ID        string `json:"id"`
	}]
	if err := t.call(ctx, http.MethodPost, "/addresses", body, &res); err != nil {
		return "", err
	}
	if res.Data.ID == "" {
		return "", fmt.Errorf("%w: Terminal returned no address id", ErrUnavailable)
	}
	return res.Data.ID, nil
}

// Quote creates the addresses, the packaging, the parcel with its customs
// items and a draft shipment, then asks for its rates. The rate id carries the
// shipment id, since the label is bought against the same draft.
func (t *Terminal) Quote(ctx context.Context, q QuoteRequest) ([]Rate, error) {
	if q.Parcel.WeightG <= 0 || !terminalCurrencies[q.Currency] {
		return nil, ErrNoRates
	}
	from, err := t.address(ctx, q.From)
	if err != nil {
		return nil, err
	}
	to, err := t.address(ctx, q.To)
	if err != nil {
		return nil, err
	}
	var pack terminalData[struct {
		ID string `json:"id"`
	}]
	if err := t.call(ctx, http.MethodPost, "/packaging", map[string]any{
		"name": "Apparule garment pack", "type": "box", "length": q.Parcel.LengthCM, "width": q.Parcel.WidthCM, "height": q.Parcel.HeightCM,
		"size_unit": "cm", "weight": 0.1, "weight_unit": "kg",
	}, &pack); err != nil {
		return nil, err
	}
	items := []map[string]any{}
	perItem := float64(q.Parcel.WeightG) / 1000
	if len(q.Customs) > 0 {
		perItem /= float64(len(q.Customs))
	}
	for _, it := range q.Customs {
		items = append(items, map[string]any{
			"name": it.Description, "description": it.Description, "type": "parcel", "currency": q.Currency,
			"value": major(it.DeclaredCents, q.Currency), "weight": perItem, "quantity": it.Quantity, "hs_code": it.HSCode,
		})
	}
	if len(items) == 0 { // a home delivery has no customs line: the parcel is its declared value
		items = append(items, map[string]any{"name": "Garment", "description": "Made to measure garment", "type": "parcel", "currency": q.Currency,
			"value": major(q.InsuredCents, q.Currency), "weight": perItem, "quantity": 1})
	}
	var parcel terminalData[struct {
		ID string `json:"id"`
	}]
	if err := t.call(ctx, http.MethodPost, "/parcels", map[string]any{"packaging": pack.Data.ID, "weight_unit": "kg", "items": items, "description": "Garment"}, &parcel); err != nil {
		return nil, err
	}
	purpose := "personal"
	if q.International {
		purpose = "commercial"
	}
	var ship terminalData[struct {
		ShipmentID string `json:"shipment_id"`
		ID         string `json:"id"`
	}]
	if err := t.call(ctx, http.MethodPost, "/shipments", map[string]any{"address_from": from, "address_to": to, "parcel": parcel.Data.ID, "shipment_purpose": purpose}, &ship); err != nil {
		return nil, err
	}
	var rates terminalData[[]struct {
		ID                string  `json:"id"`
		RateID            string  `json:"rate_id"`
		Amount            float64 `json:"amount"`
		Currency          string  `json:"currency"`
		CarrierName       string  `json:"carrier_name"`
		Description       string  `json:"carrier_rate_description"`
		DeliveryTime      string  `json:"delivery_time"`
		IncludesInsurance bool    `json:"includes_insurance"`
		InsuranceCoverage float64 `json:"insurance_coverage"`
		InsuranceFee      float64 `json:"insurance_fee"`
	}]
	path := "/rates/shipment?" + url.Values{"shipment_id": {ship.Data.ID}, "currency": {q.Currency}}.Encode()
	if err := t.call(ctx, http.MethodGet, path, nil, &rates); err != nil {
		return nil, err
	}
	expires := t.Now().Add(15 * time.Minute) // Terminal's quotes last about 15 minutes
	var out []Rate
	for _, r := range rates.Data {
		if r.Currency != q.Currency {
			continue
		}
		rate := Rate{
			ID: "terminal:" + ship.Data.ID + ":" + r.ID, Carrier: strings.ToLower(r.CarrierName), Service: r.Description, Currency: q.Currency,
			AmountCents: minor(r.Amount, q.Currency), InsuranceCents: minor(r.InsuranceFee, q.Currency), ExpiresAt: expires,
		}
		if rate.Service == "" {
			rate.Service = r.CarrierName
		}
		// Insured at the declared value: the rate says it carries insurance, or prices a fee, and its coverage reaches the value.
		if (r.IncludesInsurance || r.InsuranceFee > 0) && (r.InsuranceCoverage == 0 || minor(r.InsuranceCoverage, q.Currency) >= q.InsuredCents) {
			rate.InsuredCents = q.InsuredCents
		}
		out = append(out, rate)
	}
	if len(out) == 0 {
		return nil, ErrNoRates
	}
	return out, nil
}

func splitTerminalRate(id string) (shipment, rate string, ok bool) {
	parts := strings.SplitN(id, ":", 3)
	if len(parts) != 3 || parts[0] != "terminal" {
		return "", "", false
	}
	return parts[1], parts[2], true
}

// BuyLabel arranges pickup and delivery for the quoted rate, with insurance,
// the receiver paying duties on delivery, then reads the label and tracking.
func (t *Terminal) BuyLabel(ctx context.Context, l LabelRequest) (Label, error) {
	shipment, rate, ok := splitTerminalRate(l.Rate.ID)
	if !ok {
		return Label{}, fmt.Errorf("%w: not a Terminal rate", ErrUnavailable)
	}
	duty := "receiver"
	if !l.International {
		duty = "sender"
	}
	var booked terminalData[terminalShipment]
	if err := t.call(ctx, http.MethodPost, "/shipments/pickup", map[string]any{
		"rate_id": rate, "shipment_id": shipment, "purchase_insurance": l.Rate.InsuranceCents > 0 || l.Rate.InsuredCents > 0, "duty_payer": duty,
	}, &booked); err != nil {
		return Label{}, err
	}
	extras := booked.Data.Extras
	if extras.ShippingLabelURL == "" {
		var got terminalData[terminalShipment]
		if err := t.call(ctx, http.MethodGet, "/shipments/"+url.PathEscape(shipment), nil, &got); err == nil {
			extras = got.Data.Extras
		}
	}
	if extras.TrackingNumber == "" {
		return Label{}, fmt.Errorf("%w: Terminal returned no tracking number", ErrUnavailable)
	}
	return Label{Carrier: "terminal", CarrierRef: shipment, TrackingNumber: extras.TrackingNumber, LabelURL: extras.ShippingLabelURL, CostCents: l.Rate.Total()}, nil
}

type terminalShipment struct {
	ShipmentID string `json:"shipment_id"`
	Status     string `json:"status"`
	Extras     struct {
		TrackingNumber   string `json:"tracking_number"`
		ShippingLabelURL string `json:"shipping_label_url"`
	} `json:"extras"`
	Events []terminalEvent `json:"events"`
}

type terminalEvent struct {
	ID          string `json:"id"`
	Status      string `json:"status"`
	Description string `json:"description"`
	Location    string `json:"location"`
	CreatedAt   string `json:"created_at"`
}

// terminalStatus maps Terminal's shipment statuses (draft, cancelled,
// confirmed, pending, delivered, in-transit) onto ours.
func terminalStatus(s string) string {
	switch strings.ToLower(strings.ReplaceAll(s, "_", "-")) {
	case "delivered":
		return StatusDelivered
	case "out-for-delivery":
		return StatusOutForDelivery
	case "in-transit":
		return StatusInTransit
	case "cancelled", "failed", "exception":
		return StatusException
	case "returned":
		return StatusReturned
	case "confirmed", "pending", "draft":
		return StatusLabelCreated
	}
	return StatusInTransit
}

func (t *Terminal) events(s terminalShipment, now time.Time) []Event {
	var out []Event
	for _, e := range s.Events {
		at, err := time.Parse(time.RFC3339, e.CreatedAt)
		if err != nil {
			at = now
		}
		key := e.ID
		if key == "" {
			key = e.Status + "@" + e.CreatedAt
		}
		out = append(out, Event{Key: key, Status: terminalStatus(e.Status), Description: e.Description, Location: e.Location, OccurredAt: at.UTC()})
	}
	if len(out) == 0 && s.Status != "" { // a shipment with no event list still has a status
		out = append(out, Event{Key: "status:" + s.Status, Status: terminalStatus(s.Status), Description: s.Status, OccurredAt: now.UTC()})
	}
	return out
}

func (t *Terminal) Track(ctx context.Context, _, carrierRef string) ([]Event, error) {
	if carrierRef == "" {
		return nil, fmt.Errorf("%w: no Terminal shipment id", ErrUnavailable)
	}
	var res terminalData[terminalShipment]
	if err := t.call(ctx, http.MethodGet, "/shipments/"+url.PathEscape(carrierRef), nil, &res); err != nil {
		return nil, err
	}
	return t.events(res.Data, t.Now()), nil
}

// ParseWebhook checks X-Terminal-Signature (HMAC-SHA512 of the raw body, hex,
// with the webhook secret) and reads the shipment the event carries.
func (t *Terminal) ParseWebhook(body []byte, signature string) (string, []Event, error) {
	if t.cfg.WebhookSecret == "" {
		return "", nil, ErrBadSignature
	}
	m := hmac.New(sha512.New, []byte(t.cfg.WebhookSecret))
	m.Write(body)
	if !hmac.Equal([]byte(hex.EncodeToString(m.Sum(nil))), []byte(strings.ToLower(signature))) {
		return "", nil, ErrBadSignature
	}
	var w struct {
		Event string           `json:"event"`
		Data  terminalShipment `json:"data"`
	}
	if err := json.Unmarshal(body, &w); err != nil {
		return "", nil, fmt.Errorf("shipping: unreadable webhook")
	}
	if !strings.HasPrefix(w.Event, "shipment.") || w.Data.Extras.TrackingNumber == "" {
		return "", nil, nil // an event about something else is acknowledged and ignored
	}
	events := t.events(w.Data, t.Now())
	if w.Event == "shipment.delivered" && Latest(events) != StatusDelivered {
		events = append(events, Event{Key: "delivered:" + w.Data.ShipmentID, Status: StatusDelivered, Description: "Delivered", OccurredAt: t.Now().UTC()})
	}
	return w.Data.Extras.TrackingNumber, events, nil
}
