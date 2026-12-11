package shipping

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"math"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"sync"
	"time"

	"golang.org/x/text/unicode/norm"

	"github.com/cuesoftinc/apparule/api/common/internal/currency"
)

// EasyPost is the multi-carrier aggregator (R123): DHL Express, UPS, FedEx and
// others behind one REST API, with customs forms, labels, insurance and
// tracking, so shipping goes live before a DHL account of our own exists.
//
// UNVERIFIED. No account was opened and no call was made to EasyPost: every
// field below is from EasyPost's public API reference as known, run only
// against the httptest double in easypost_test.go.
//
// From the reference (as known):
//   - base URL https://api.easypost.com/v2; HTTP Basic auth with the API key as
//     the user name and an empty password; test keys start EZTK, production EZAK
//     (the same URL serves both, the key picks the mode).
//   - POST /shipments takes {shipment: {to_address, from_address, parcel,
//     customs_info, options}} and answers with id (shp_), rates [{id (rate_),
//     carrier, service, rate (a decimal string), currency, delivery_days}] and
//     messages; parcel length, width and height are inches, weight is ounces.
//   - customs_info: contents_type, customs_certify, customs_signer, eel_pfc,
//     non_delivery_option, restriction_type and customs_items [{description,
//     quantity, weight (oz), value, hs_tariff_number, origin_country}].
//   - address fields: name, company, street1, street2, city, state, zip,
//     country, phone, email, federal_tax_id.
//   - options: currency, label_format (PDF, PNG, ZPL), incoterm (DAP, DDP).
//   - POST /shipments/{id}/buy takes {rate: {id}, insurance: "100.00"} and
//     answers with tracking_code, postage_label {label_url, label_pdf_url,
//     label_file_type}, forms [{form_type, form_url}], tracker {id, public_url,
//     tracking_details}, selected_rate and fees [{type, amount}].
//   - GET /shipments/{id}, GET /trackers?tracking_code=.
//   - tracker statuses: pre_transit, in_transit, out_for_delivery, delivered,
//     available_for_pickup, return_to_sender, failure, cancelled, error, unknown.
//   - webhooks: an Event {description: "tracker.updated", result: Tracker};
//     header X-Hmac-Signature is "hmac-sha256-hex=" and the hex HMAC-SHA256 of
//     the raw body keyed with the webhook secret normalized to NFKD.
//
// Assumed, not found in the reference:
//   - a customs item's value is the line total (price times quantity) and is
//     in options.currency; its weight is the line's total weight.
//   - insurance is in US dollars only, costs 1 % of the insured value with a
//     one dollar minimum, and tops out at 5 000 dollars (insuranceCapUSDCents).
//     The premium actually charged is read from the buy answer's fees; any
//     difference from the premium the shopper paid is platform variance.
//   - a rate in a currency other than the order's is converted at the
//     deployment's indicative exchange rate (USDPer); with no rate for a
//     currency the rate is refused.
//   - a rate that cannot be bought later (the shipment was deleted, the rate
//     expired) answers 404 or a 4xx naming the rate; the label is then
//     re-quoted and the equal or cheaper rate of the same carrier and service bought.
//   - the buy answer's forms carry the commercial invoice as form_type
//     "commercial_invoice" for international DHL Express parcels.
//   - x-hmac-signature-v2 (timestamped) is not read: only the v1 signature is.
type EasyPost struct {
	cfg    Config
	client *http.Client
	Now    func() time.Time
	// USDPer reads US dollars per whole unit of a currency; nil means USD only.
	USDPer func(ctx context.Context, currency string) (float64, bool)

	mu     sync.Mutex
	bought map[string]Label
}

const (
	easypostProduction = "https://api.easypost.com/v2"
	// insuranceCapUSDCents is the most a parcel is insured for through EasyPost; a rate above it is refused (R58).
	insuranceCapUSDCents = 5_000_00
	insuranceMinUSDCents = 1_00
	insuranceBasisPoints = 100
	easypostRateLife     = 30 * time.Minute
)

func NewEasyPost(c Config, client *http.Client) *EasyPost {
	if c.BaseURL == "" {
		c.BaseURL = easypostProduction
	}
	return &EasyPost{cfg: c, client: client, Now: time.Now, bought: map[string]Label{}}
}

func (*EasyPost) Name() string     { return "easypost" }
func (*EasyPost) Unverified() bool { return true }

// TestMode says the API key is a test key: its labels are not real.
func (e *EasyPost) TestMode() bool { return strings.HasPrefix(e.cfg.APIKey, "EZTK") }

// SignatureHeader is the header EasyPost signs webhooks in.
func (*EasyPost) SignatureHeader() string { return "X-Hmac-Signature" }

func (e *EasyPost) headers() map[string]string {
	return map[string]string{"Authorization": "Basic " + base64.StdEncoding.EncodeToString([]byte(e.cfg.APIKey+":"))}
}

func (e *EasyPost) call(ctx context.Context, method, path string, in, out any) error {
	return doJSON(ctx, e.client, method, e.cfg.BaseURL+path, e.headers(), in, out)
}

// callKeyed is a POST that carries an idempotency key, so a repeat of it is answered with the first answer.
// UNVERIFIED: EasyPost's reference was not read for an Idempotency-Key header; if it ignores it, the lookup
// before a repeat purchase (FindLabel) is the guard.
func (e *EasyPost) callKeyed(ctx context.Context, path, key string, in, out any) error {
	h := e.headers()
	if key != "" {
		h["Idempotency-Key"] = key
	}
	return doJSON(ctx, e.client, http.MethodPost, e.cfg.BaseURL+path, h, in, out)
}

// epMoney reads EasyPost's decimal, sent as a string or a number.
type epMoney float64

func (m *epMoney) UnmarshalJSON(b []byte) error {
	s := strings.Trim(string(b), `"`)
	if s == "" || s == "null" {
		*m = 0
		return nil
	}
	f, err := strconv.ParseFloat(s, 64)
	if err != nil {
		return err
	}
	*m = epMoney(f)
	return nil
}

type epRate struct {
	ID           string  `json:"id"`
	Carrier      string  `json:"carrier"`
	Service      string  `json:"service"`
	Rate         epMoney `json:"rate"`
	Currency     string  `json:"currency"`
	DeliveryDays *int    `json:"delivery_days"`
	EstDays      *int    `json:"est_delivery_days"`
}

type epTracker struct {
	ID           string `json:"id"`
	TrackingCode string `json:"tracking_code"`
	Status       string `json:"status"`
	PublicURL    string `json:"public_url"`
	ShipmentID   string `json:"shipment_id"`
	UpdatedAt    string `json:"updated_at"`
	Details      []struct {
		Message     string `json:"message"`
		Description string `json:"description"`
		Status      string `json:"status"`
		Datetime    string `json:"datetime"`
		Location    struct {
			City    string `json:"city"`
			State   string `json:"state"`
			Country string `json:"country"`
		} `json:"tracking_location"`
	} `json:"tracking_details"`
}

type epShipment struct {
	ID           string   `json:"id"`
	TrackingCode string   `json:"tracking_code"`
	Rates        []epRate `json:"rates"`
	Messages     []struct {
		Carrier string `json:"carrier"`
		Message string `json:"message"`
	} `json:"messages"`
	PostageLabel struct {
		LabelURL     string `json:"label_url"`
		LabelPDFURL  string `json:"label_pdf_url"`
		LabelFileTyp string `json:"label_file_type"`
	} `json:"postage_label"`
	Forms []struct {
		FormType string `json:"form_type"`
		FormURL  string `json:"form_url"`
	} `json:"forms"`
	Tracker      *epTracker `json:"tracker"`
	SelectedRate *epRate    `json:"selected_rate"`
	Fees         []struct {
		Type   string  `json:"type"`
		Amount epMoney `json:"amount"`
	} `json:"fees"`
}

const (
	ozPerGram = 1 / 28.349523125
	inchPerCm = 1 / 2.54
)

func round2(f float64) float64 { return math.Round(f*100) / 100 }

func (e *EasyPost) address(a Address) map[string]any {
	out := map[string]any{"name": a.Name, "street1": a.Line1, "city": a.City, "state": a.State, "zip": a.PostalCode, "country": a.Country, "phone": a.Phone}
	if a.Line2 != nil && *a.Line2 != "" {
		out["street2"] = *a.Line2
	}
	if a.Company != "" {
		out["company"] = a.Company
	}
	if a.Email != "" {
		out["email"] = a.Email
	}
	if a.TaxID != "" {
		out["federal_tax_id"] = a.TaxID
	}
	return out
}

// shipmentBody is the draft shipment for a route and a parcel.
func (e *EasyPost) shipmentBody(from, to Address, p Parcel, customs []Item, international bool, cur, contents, incoterm, insuredFallback, reference string, insured int64) map[string]any {
	if contents == "" {
		contents = "merchandise"
	}
	if incoterm == "" {
		incoterm = "DAP"
	}
	totalOz := round2(float64(p.WeightG) * ozPerGram)
	body := map[string]any{
		"to_address":   e.address(to),
		"from_address": e.address(from),
		"parcel": map[string]any{
			"length": round2(float64(p.LengthCM) * inchPerCm), "width": round2(float64(p.WidthCM) * inchPerCm),
			"height": round2(float64(p.HeightCM) * inchPerCm), "weight": totalOz,
		},
		"options": map[string]any{"currency": cur, "label_format": "PDF", "incoterm": incoterm},
	}
	if reference != "" {
		body["reference"] = reference
	}
	if international {
		items := []map[string]any{}
		n := len(customs)
		var given float64
		for i, it := range customs {
			w := round2(totalOz / float64(max(n, 1)))
			if i == n-1 { // the last line takes the rounding, so the lines add up to the parcel
				w = round2(totalOz - given)
			}
			given += w
			items = append(items, map[string]any{
				"description": it.Description, "quantity": it.Quantity, "weight": w, "hs_tariff_number": it.HSCode,
				"origin_country": it.OriginCountry, "value": major(it.DeclaredCents*int64(max(it.Quantity, 1)), cur),
			})
		}
		if n == 0 { // no line declared: the parcel is its insured value
			items = append(items, map[string]any{"description": insuredFallback, "quantity": 1, "weight": totalOz, "value": major(insured, cur), "origin_country": from.Country})
		}
		signer := from.Name
		body["customs_info"] = map[string]any{
			"contents_type": contents, "customs_certify": true, "customs_signer": signer,
			"non_delivery_option": "return", "restriction_type": "none", "eel_pfc": "NOEEI 30.37(a)", "customs_items": items,
		}
	}
	return body
}

// usd reads how many US dollars one whole unit of cur is worth.
func (e *EasyPost) usd(ctx context.Context, cur string) (float64, bool) {
	if cur == "USD" {
		return 1, true
	}
	if e.USDPer == nil {
		return 0, false
	}
	v, ok := e.USDPer(ctx, cur)
	return v, ok && v > 0
}

// convert turns minor units of one currency into minor units of another, rounding up.
func (e *EasyPost) convert(ctx context.Context, cents int64, from, to string) (int64, bool) {
	if from == to {
		return cents, true
	}
	f, ok1 := e.usd(ctx, from)
	t, ok2 := e.usd(ctx, to)
	if !ok1 || !ok2 {
		return 0, false
	}
	// Rounded up to the minor unit; the epsilon keeps float noise from adding a unit to an exact figure.
	return int64(math.Ceil(major(cents, from)*f/t*math.Pow10(currency.Exponent(to)) - 1e-6)), true
}

// insuredUSD is the dollar amount a parcel insured at insured minor units of cur is insured for, rounded up to the cent.
func (e *EasyPost) insuredUSD(ctx context.Context, insured int64, cur string) (int64, bool) {
	v, ok := e.convert(ctx, insured, cur, "USD")
	if !ok || v <= 0 || v > insuranceCapUSDCents {
		return 0, false
	}
	return v, true
}

// premium is EasyPost's price to insure usd cents, in dollars.
func premiumUSD(usd int64) int64 {
	return max(insuranceMinUSDCents, (usd*insuranceBasisPoints+9999)/10000)
}

// epRateID carries the draft shipment, the rate and a fingerprint of the parcel and customs it was quoted for.
func epRateID(shipment, rate, fp string) string {
	return "easypost:" + shipment + ":" + rate + ":" + fp
}

func splitEPRate(id string) (shipment, rate, fp string, ok bool) {
	parts := strings.SplitN(id, ":", 4)
	if len(parts) < 3 || parts[0] != "easypost" {
		return "", "", "", false
	}
	if len(parts) == 4 {
		fp = parts[3]
	}
	return parts[1], parts[2], fp, true
}

// Quote creates the draft shipment and keeps its rates, each carrying the
// premium to insure the parcel at its declared value.
func (e *EasyPost) Quote(ctx context.Context, q QuoteRequest) ([]Rate, error) {
	if q.Parcel.WeightG <= 0 || !currency.Known(q.Currency) {
		return nil, ErrNoRates
	}
	var ship epShipment
	body := e.shipmentBody(q.From, q.To, q.Parcel, q.Customs, q.International, q.Currency, q.ContentsType, q.Incoterm, "Made to measure garment", "", q.InsuredCents)
	if err := e.call(ctx, http.MethodPost, "/shipments", map[string]any{"shipment": body}, &ship); err != nil {
		return nil, err
	}
	rates := e.rates(ctx, ship, q.Currency, q.InsuredCents, fingerprint(q.Parcel, q.Customs))
	if len(rates) == 0 {
		return nil, ErrNoRates
	}
	return rates, nil
}

// rates reads a draft shipment's rates in cur, with the premium to insure insured.
func (e *EasyPost) rates(ctx context.Context, ship epShipment, cur string, insured int64, fp string) []Rate {
	var out []Rate
	usd, canInsure := e.insuredUSD(ctx, insured, cur)
	var premium int64
	if canInsure {
		premium, canInsure = e.convert(ctx, premiumUSD(usd), "USD", cur)
	}
	for _, r := range ship.Rates {
		amount, ok := e.convert(ctx, minor(float64(r.Rate), r.Currency), r.Currency, cur)
		if !ok || amount <= 0 {
			continue
		}
		rate := Rate{ID: epRateID(ship.ID, r.ID, fp), Carrier: r.Carrier, Service: r.Service, Currency: cur, AmountCents: amount, ExpiresAt: e.Now().Add(easypostRateLife)}
		if rate.Service == "" {
			rate.Service = r.Carrier
		}
		if days := firstDays(r.DeliveryDays, r.EstDays); days > 0 {
			rate.EtaMinDays, rate.EtaMaxDays = days, days
		}
		if canInsure { // a rate that cannot insure the declared value carries no insurance, and the service refuses it
			rate.InsuranceCents, rate.InsuredCents = premium, insured
		}
		out = append(out, rate)
	}
	return out
}

func firstDays(ds ...*int) int {
	for _, d := range ds {
		if d != nil && *d > 0 {
			return *d
		}
	}
	return 0
}

// BuyLabel buys the quoted rate with insurance at the declared value. When the
// draft or its rate is gone it quotes the parcel again and buys the equal or
// cheaper rate of the same carrier and service, else it answers ErrRateGone.
func (e *EasyPost) BuyLabel(ctx context.Context, l LabelRequest) (Label, error) {
	shipment, rate, fp, ok := splitEPRate(l.Rate.ID)
	if !ok {
		return Label{}, fmt.Errorf("%w: not an EasyPost rate", ErrUnavailable)
	}
	e.mu.Lock()
	if got, done := e.bought[l.Reference]; done && l.Reference != "" {
		e.mu.Unlock()
		return got, nil
	}
	e.mu.Unlock()

	// A parcel or declaration changed since the quote is priced again, never bought as quoted.
	var res epShipment
	var err error
	stale := fp != "" && fp != fingerprint(l.Parcel, l.Customs)
	if !stale {
		res, err = e.buy(ctx, shipment, rate, l.Rate, l.Key)
	}
	if stale || (err != nil && gone(err)) {
		res, err = e.rebuy(ctx, l)
	}
	if err != nil {
		return Label{}, err
	}
	label, err := e.label(ctx, res, l.Rate)
	if err != nil {
		return Label{}, err
	}
	if l.Reference != "" {
		e.mu.Lock()
		e.bought[l.Reference] = label
		e.mu.Unlock()
	}
	return label, nil
}

func (e *EasyPost) buy(ctx context.Context, shipment, rate string, quoted Rate, key string) (epShipment, error) {
	in := map[string]any{"rate": map[string]string{"id": rate}}
	if quoted.InsuredCents > 0 {
		usd, ok := e.insuredUSD(ctx, quoted.InsuredCents, quoted.Currency)
		if !ok {
			return epShipment{}, fmt.Errorf("%w: cannot insure %s", ErrNoRates, currency.Format(quoted.InsuredCents, quoted.Currency))
		}
		in["insurance"] = strconv.FormatFloat(major(usd, "USD"), 'f', 2, 64)
	}
	var res epShipment
	err := e.callKeyed(ctx, "/shipments/"+url.PathEscape(shipment)+"/buy", keyed(key, "buy:"+shipment), in, &res)
	if err == nil {
		return res, nil
	}
	// A purchase that went through on an earlier try answers that the postage exists: read it back.
	if ae, ok := err.(*apiError); ok && (ae.Status == http.StatusBadRequest || ae.Status == http.StatusUnprocessableEntity) && strings.Contains(strings.ToLower(ae.Body), "postage") {
		var got epShipment
		if e.call(ctx, http.MethodGet, "/shipments/"+url.PathEscape(shipment), nil, &got) == nil && got.TrackingCode != "" {
			return got, nil
		}
	}
	return epShipment{}, err
}

// rebuy quotes the parcel again and buys what the stale rate was: the same
// carrier and service, at the price paid or less.
func (e *EasyPost) rebuy(ctx context.Context, l LabelRequest) (epShipment, error) {
	cur := l.Rate.Currency
	body := e.shipmentBody(l.From, l.To, l.Parcel, l.Customs, l.International, cur, l.ContentsType, l.Incoterm, "Made to measure garment", l.Reference, l.Rate.InsuredCents)
	var ship epShipment
	if err := e.callKeyed(ctx, "/shipments", keyed(l.Key, "draft"), map[string]any{"shipment": body}, &ship); err != nil {
		return epShipment{}, err
	}
	fresh := e.rates(ctx, ship, cur, l.Rate.InsuredCents, fingerprint(l.Parcel, l.Customs))
	var best *Rate
	for i, r := range fresh {
		if !strings.EqualFold(r.Carrier, l.Rate.Carrier) || !strings.EqualFold(r.Service, l.Rate.Service) || r.Total() > l.Rate.Total() {
			continue
		}
		if l.Rate.InsuredCents > 0 && r.InsuredCents != l.Rate.InsuredCents {
			continue
		}
		if best == nil || r.Total() < best.Total() {
			best = &fresh[i]
		}
	}
	if best == nil {
		return epShipment{}, ErrRateGone
	}
	s, rate, _, _ := splitEPRate(best.ID)
	if l.Progress != nil {
		if err := l.Progress(s); err != nil { // kept before the purchase, so a lookup after a crash can find it
			return epShipment{}, err
		}
	}
	return e.buy(ctx, s, rate, *best, l.Key)
}

func (e *EasyPost) label(ctx context.Context, s epShipment, quoted Rate) (Label, error) {
	if s.TrackingCode == "" || (s.PostageLabel.LabelURL == "" && s.PostageLabel.LabelPDFURL == "") {
		return Label{}, fmt.Errorf("%w: EasyPost returned no label", ErrUnavailable)
	}
	label := Label{Carrier: quoted.Carrier, CarrierRef: s.ID, TrackingNumber: s.TrackingCode, LabelURL: s.PostageLabel.LabelURL, LabelFormat: "PDF", CostCents: quoted.Total()}
	if s.PostageLabel.LabelPDFURL != "" {
		label.LabelURL = s.PostageLabel.LabelPDFURL
	}
	switch strings.ToLower(s.PostageLabel.LabelFileTyp) {
	case "image/png", "png":
		label.LabelFormat = "PNG"
	case "application/zpl", "zpl", "application/x-zpl":
		label.LabelFormat = "ZPL"
	}
	if s.SelectedRate != nil && s.SelectedRate.Carrier != "" {
		label.Carrier = s.SelectedRate.Carrier
	}
	if s.Tracker != nil {
		label.TrackingURL = s.Tracker.PublicURL
	}
	for _, f := range s.Forms {
		if f.FormType == "commercial_invoice" && f.FormURL != "" {
			label.InvoiceURL = f.FormURL
		}
	}
	// What EasyPost billed: the rate and the insurance fee, in the order's currency. A bill we cannot
	// read keeps the rate paid, so the shopper's price is never second guessed.
	if s.SelectedRate != nil {
		if transport, ok := e.convert(ctx, minor(float64(s.SelectedRate.Rate), s.SelectedRate.Currency), s.SelectedRate.Currency, quoted.Currency); ok && transport > 0 {
			insurance := quoted.InsuranceCents
			for _, f := range s.Fees {
				if strings.EqualFold(f.Type, "InsuranceFee") {
					if v, ok := e.convert(ctx, minor(float64(f.Amount), "USD"), "USD", quoted.Currency); ok {
						insurance = v
					}
				}
			}
			label.CostCents = transport + insurance
		}
	}
	return label, nil
}

// epStatus maps a tracker status onto ours; ok is false for one that says nothing.
func epStatus(s string) (string, bool) {
	switch strings.ToLower(s) {
	case "pre_transit":
		return StatusLabelCreated, true
	case "in_transit":
		return StatusInTransit, true
	case "out_for_delivery", "available_for_pickup":
		return StatusOutForDelivery, true
	case "delivered":
		return StatusDelivered, true
	case "return_to_sender":
		return StatusReturned, true
	case "failure", "cancelled", "error":
		return StatusException, true
	}
	return "", false // unknown
}

func (e *EasyPost) events(t epTracker) []Event {
	var out []Event
	for _, d := range t.Details {
		st, ok := epStatus(d.Status)
		if !ok {
			continue
		}
		at, err := time.Parse(time.RFC3339, d.Datetime)
		if err != nil {
			continue
		}
		desc := d.Message
		if desc == "" {
			desc = d.Description
		}
		var place []string
		for _, p := range []string{d.Location.City, d.Location.State, d.Location.Country} {
			if p != "" {
				place = append(place, p)
			}
		}
		out = append(out, Event{Key: d.Status + "@" + d.Datetime, Status: st, Description: desc, Location: strings.Join(place, ", "), OccurredAt: at.UTC()})
	}
	// A tracker that says delivered with no delivered checkpoint still delivered the parcel.
	if st, _ := epStatus(t.Status); st == StatusDelivered && Latest(out) != StatusDelivered {
		at, err := time.Parse(time.RFC3339, t.UpdatedAt)
		if err != nil {
			at = e.Now()
		}
		out = append(out, Event{Key: "delivered:" + t.ID, Status: StatusDelivered, Description: "Delivered", OccurredAt: at.UTC()})
	}
	return out
}

// Track reads the shipment's tracker, or finds it by tracking code when no shipment id is kept.
func (e *EasyPost) Track(ctx context.Context, tracking, carrierRef string) ([]Event, error) {
	if carrierRef != "" {
		var s epShipment
		if err := e.call(ctx, http.MethodGet, "/shipments/"+url.PathEscape(carrierRef), nil, &s); err != nil {
			return nil, err
		}
		if s.Tracker != nil {
			return e.events(*s.Tracker), nil
		}
	}
	var res struct {
		Trackers []epTracker `json:"trackers"`
	}
	if err := e.call(ctx, http.MethodGet, "/trackers?"+url.Values{"tracking_code": {tracking}}.Encode(), nil, &res); err != nil {
		return nil, err
	}
	if len(res.Trackers) == 0 {
		return nil, nil
	}
	return e.events(res.Trackers[0]), nil
}

// ParseWebhook checks the X-Hmac-Signature value ("hmac-sha256-hex=" and the
// hex HMAC-SHA256 of the raw body) and reads a tracker.updated event.
func (e *EasyPost) ParseWebhook(body []byte, signature string) (string, []Event, error) {
	if e.cfg.WebhookSecret == "" {
		return "", nil, ErrBadSignature
	}
	m := hmac.New(sha256.New, norm.NFKD.Bytes([]byte(e.cfg.WebhookSecret)))
	m.Write(body)
	want := "hmac-sha256-hex=" + hex.EncodeToString(m.Sum(nil))
	if !hmac.Equal([]byte(want), []byte(strings.ToLower(strings.TrimSpace(signature)))) {
		return "", nil, ErrBadSignature
	}
	var ev struct {
		Description string    `json:"description"`
		Result      epTracker `json:"result"`
	}
	if err := json.Unmarshal(body, &ev); err != nil {
		return "", nil, fmt.Errorf("shipping: unreadable webhook")
	}
	if !strings.HasPrefix(ev.Description, "tracker.") || ev.Result.TrackingCode == "" {
		return "", nil, nil // an event about something else is acknowledged and ignored
	}
	return ev.Result.TrackingCode, e.events(ev.Result), nil
}

// keyed is the idempotency key of one call of a purchase; empty when the purchase has none.
func keyed(key, call string) string {
	if key == "" {
		return ""
	}
	return key + ":" + call
}

// FindLabel reads back a purchase: the draft the rate names and the drafts earlier tries made are read, and one
// that carries a tracking code and a label was bought. A draft EasyPost no longer has was not bought.
func (e *EasyPost) FindLabel(ctx context.Context, l LabelRequest) (*Label, error) {
	var drafts []string
	if shipment, _, _, ok := splitEPRate(l.Rate.ID); ok {
		drafts = append(drafts, shipment)
	}
	drafts = append(drafts, l.Tried...)
	for _, id := range drafts {
		var s epShipment
		err := e.call(ctx, http.MethodGet, "/shipments/"+url.PathEscape(id), nil, &s)
		if ae, ok := err.(*apiError); ok && ae.Status == http.StatusNotFound {
			continue
		}
		if err != nil {
			return nil, err
		}
		if s.TrackingCode == "" || (s.PostageLabel.LabelURL == "" && s.PostageLabel.LabelPDFURL == "") {
			continue
		}
		label, err := e.label(ctx, s, l.Rate)
		if err != nil {
			return nil, err
		}
		return &label, nil
	}
	return nil, nil
}
