package shipping

import (
	"context"
	"crypto/hmac"
	"crypto/sha512"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"sync"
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
	mu     sync.Mutex
	states map[string][]string // Terminal's state names by country, read once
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

// SignatureHeader is the header Terminal signs webhooks in.
func (*Terminal) SignatureHeader() string { return "X-Terminal-Signature" }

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
		"city": a.City, "state": t.stateName(ctx, a.Country, a.State), "country": a.Country, "zip": a.PostalCode, "is_residential": true,
	}
	if a.Line2 != nil {
		body["line2"] = *a.Line2
	}
	if a.Email != "" {
		body["email"] = a.Email
	}
	var res terminalData[struct {
		AddressID string `json:"address_id"`
		ID        string `json:"id"`
	}]
	if err := t.call(ctx, http.MethodPost, "/addresses", body, &res); err != nil {
		return "", err
	}
	if id := firstID(res.Data.AddressID, res.Data.ID); id != "" {
		return id, nil
	}
	return "", fmt.Errorf("%w: Terminal returned no address id", ErrUnavailable)
}

// firstID is the first of the ids that is set: Terminal names every object by its own *_id, and also carries a database id.
func firstID(ids ...string) string {
	for _, id := range ids {
		if id != "" {
			return id
		}
	}
	return ""
}

// stateName is the name of a state or region as Terminal lists it for the country: Terminal refuses an address whose
// state is not on its list ("Greater Accra" for "Greater Accra Region"). A country it has no list for, or a name that
// matches nothing, is sent as it was written.
func (t *Terminal) stateName(ctx context.Context, country, name string) string {
	t.mu.Lock()
	list, ok := t.states[country]
	t.mu.Unlock()
	if !ok {
		var res terminalData[[]struct {
			Name string `json:"name"`
		}]
		if err := t.call(ctx, http.MethodGet, "/states?"+url.Values{"country_code": {country}}.Encode(), nil, &res); err == nil {
			for _, s := range res.Data {
				list = append(list, s.Name)
			}
		}
		t.mu.Lock()
		if t.states == nil {
			t.states = map[string][]string{}
		}
		t.states[country] = list
		t.mu.Unlock()
	}
	return matchState(list, name)
}

// matchState picks the listed name that is the written one, or contains it, or is contained in it, ignoring case and
// the words Region, State, Province and County; the written name when none does.
func matchState(list []string, name string) string {
	plain := func(s string) string {
		s = strings.ToLower(strings.TrimSpace(s))
		for _, w := range []string{" region", " state", " province", " county"} {
			s = strings.TrimSuffix(s, w)
		}
		return s
	}
	want := plain(name)
	if want == "" {
		return name
	}
	for _, n := range list {
		if plain(n) == want {
			return n
		}
	}
	for _, n := range list {
		if p := plain(n); strings.Contains(p, want) || strings.Contains(want, p) {
			return n
		}
	}
	return name
}

// Quote creates the addresses, the packaging, the parcel with its customs
// items and a draft shipment, then asks for its rates. The rate id carries the
// shipment id, since the label is bought against the same draft, and a
// fingerprint of the parcel and customs it was quoted for.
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
		PackagingID string `json:"packaging_id"`
		ID          string `json:"id"`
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
		ParcelID string `json:"parcel_id"`
		ID       string `json:"id"`
	}]
	if err := t.call(ctx, http.MethodPost, "/parcels", map[string]any{"packaging": firstID(pack.Data.PackagingID, pack.Data.ID), "weight_unit": "kg", "items": items, "description": "Garment"}, &parcel); err != nil {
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
	if err := t.call(ctx, http.MethodPost, "/shipments", map[string]any{"address_from": from, "address_to": to, "parcel": firstID(parcel.Data.ParcelID, parcel.Data.ID), "shipment_purpose": purpose}, &ship); err != nil {
		return nil, err
	}
	shipID := firstID(ship.Data.ShipmentID, ship.Data.ID)
	if shipID == "" {
		return nil, fmt.Errorf("%w: Terminal returned no shipment id", ErrUnavailable)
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
	path := "/rates/shipment?" + url.Values{"shipment_id": {shipID}, "currency": {q.Currency}}.Encode()
	if err := t.call(ctx, http.MethodGet, path, nil, &rates); err != nil {
		return nil, err
	}
	expires := t.Now().Add(terminalDraftLife)
	fp := fingerprint(q.Parcel, q.Customs)
	premium, premiumErr := t.premium(ctx, q)
	var out []Rate
	for _, r := range rates.Data {
		if r.Currency != q.Currency {
			continue
		}
		rate := Rate{
			ID: "terminal:" + shipID + ":" + firstID(r.RateID, r.ID) + ":" + fp, Carrier: strings.ToLower(r.CarrierName), Service: r.Description, Currency: q.Currency,
			AmountCents: minor(r.Amount, q.Currency), InsuranceCents: minor(r.InsuranceFee, q.Currency), ExpiresAt: expires,
		}
		rate.EtaMinDays, rate.EtaMaxDays = parseEta(r.DeliveryTime)
		if rate.Service == "" {
			rate.Service = r.CarrierName
		}
		covers := r.InsuranceCoverage == 0 || minor(r.InsuranceCoverage, q.Currency) >= q.InsuredCents
		switch {
		// The rate prices its own insurance, or says it carries it, and its coverage reaches the declared value.
		case (r.IncludesInsurance || r.InsuranceFee > 0) && covers:
			rate.InsuredCents = q.InsuredCents
		// Otherwise insured at the declared value through Terminal's own premium, bought at pickup (R58), added at cost (R57).
		case premiumErr == nil:
			rate.InsuranceCents = premium
			rate.InsuredCents = q.InsuredCents
		}
		out = append(out, rate)
	}
	if len(out) == 0 {
		return nil, ErrNoRates
	}
	// A premium Terminal could not give (not a refusal of this value) leaves rates uninsurable: say the carrier failed.
	if premiumErr != nil && !errors.Is(premiumErr, ErrNoRates) {
		return nil, premiumErr
	}
	return out, nil
}

// premium is what Terminal charges to insure q.InsuredCents of goods, read from its premium table (POST
// /insurance/premium, priced in the quote's currency, export for an international parcel): a stepped table of the
// declared value, not a flat percentage, so the quote asks for it instead of guessing it. A value Terminal refuses
// to insure is ErrNoRates.
func (t *Terminal) premium(ctx context.Context, q QuoteRequest) (int64, error) {
	kind := "local"
	if q.International {
		kind = "export"
	}
	var res terminalData[struct {
		Premium  float64 `json:"premium"`
		Currency string  `json:"currency"`
	}]
	err := t.call(ctx, http.MethodPost, "/insurance/premium", map[string]any{"currency": q.Currency, "parcel_value": major(q.InsuredCents, q.Currency), "insurance_type": kind}, &res)
	var refused *apiError
	if errors.As(err, &refused) && refused.Status >= 400 && refused.Status < 500 {
		return 0, fmt.Errorf("%w: Terminal will not insure this value: %v", ErrNoRates, err)
	}
	if err != nil {
		return 0, err
	}
	if res.Data.Currency != "" && res.Data.Currency != q.Currency || res.Data.Premium <= 0 {
		return 0, fmt.Errorf("%w: Terminal's premium answer is unusable", ErrUnavailable)
	}
	return minor(res.Data.Premium, q.Currency), nil
}

// terminalDraftLife is how long Terminal keeps a draft shipment and its rates.
const terminalDraftLife = 15 * time.Minute

var etaNumber = regexp.MustCompile(`\d+`)

// parseEta reads the days out of Terminal's delivery_time text: "2 - 4 days",
// "3 days", "1-2 business days", "48 hours", "1 week"; 0, 0 when it names none.
func parseEta(text string) (lo, hi int) {
	nums := etaNumber.FindAllString(text, -1)
	if len(nums) == 0 {
		return 0, 0
	}
	unit := 1
	lower := strings.ToLower(text)
	switch {
	case strings.Contains(lower, "week"):
		unit = 7
	case strings.Contains(lower, "hour") || strings.Contains(lower, "hr"):
		unit = 0 // read as hours below
	}
	days := func(n string) int {
		v, _ := strconv.Atoi(n)
		if unit == 0 {
			return max(1, (v+23)/24)
		}
		return v * unit
	}
	lo = days(nums[0])
	hi = lo
	if len(nums) > 1 {
		hi = days(nums[1])
	}
	if hi < lo {
		lo, hi = hi, lo
	}
	return lo, hi
}

func splitTerminalRate(id string) (shipment, rate, fp string, ok bool) {
	parts := strings.SplitN(id, ":", 4)
	if len(parts) < 3 || parts[0] != "terminal" {
		return "", "", "", false
	}
	if len(parts) == 4 {
		fp = parts[3]
	}
	return parts[1], parts[2], fp, true
}

// BuyLabel arranges pickup and delivery for the quoted rate, with insurance,
// the receiver paying duties on delivery, then reads the label and tracking.
// Terminal keeps a draft for 15 minutes and the label is bought days later, and
// the designer may have corrected the parcel since: so a draft that has expired
// or been quoted for another parcel is quoted again, and the rate of the same
// carrier and service is bought if it costs no more than the one paid.
func (t *Terminal) BuyLabel(ctx context.Context, l LabelRequest) (Label, error) {
	shipment, rate, fp, ok := splitTerminalRate(l.Rate.ID)
	if !ok {
		return Label{}, fmt.Errorf("%w: not a Terminal rate", ErrUnavailable)
	}
	requoted := false
	requote := func() error {
		var err error
		if shipment, rate, err = t.requote(ctx, l); err != nil {
			return err
		}
		if l.Progress != nil {
			if err := l.Progress(shipment); err != nil { // kept before the purchase, so a lookup after a crash can find it
				return err
			}
		}
		requoted = true
		return nil
	}
	if (fp != "" && fp != fingerprint(l.Parcel, l.Customs)) || (!l.Rate.ExpiresAt.IsZero() && !t.Now().Before(l.Rate.ExpiresAt)) {
		if err := requote(); err != nil {
			return Label{}, err
		}
	}
	booked, err := t.book(ctx, shipment, rate, l)
	if err != nil && gone(err) && !requoted {
		if err := requote(); err != nil {
			return Label{}, err
		}
		booked, err = t.book(ctx, shipment, rate, l)
	}
	if err != nil {
		return Label{}, err
	}
	extras := booked.Data.Extras
	if extras.ShippingLabelURL == "" {
		var got terminalData[terminalShipment]
		if err := t.call(ctx, http.MethodGet, "/shipments/"+url.PathEscape(shipment), nil, &got); err == nil {
			extras.ShippingLabelURL = got.Data.Extras.ShippingLabelURL
			if extras.TrackingNumber == "" {
				extras.TrackingNumber = got.Data.Extras.TrackingNumber
			}
			if extras.TrackingURL == "" {
				extras.TrackingURL = got.Data.Extras.TrackingURL
			}
		}
	}
	if extras.TrackingNumber == "" {
		return Label{}, fmt.Errorf("%w: Terminal returned no tracking number", ErrUnavailable)
	}
	courier := l.Rate.Carrier
	if courier == "" {
		courier = "terminal"
	}
	return Label{Carrier: courier, CarrierRef: shipment, TrackingNumber: extras.TrackingNumber, LabelURL: extras.ShippingLabelURL, TrackingURL: extras.TrackingURL, CostCents: l.Rate.Total()}, nil
}

func (t *Terminal) book(ctx context.Context, shipment, rate string, l LabelRequest) (terminalData[terminalShipment], error) {
	duty := "receiver"
	if !l.International {
		duty = "sender"
	}
	var booked terminalData[terminalShipment]
	err := t.call(ctx, http.MethodPost, "/shipments/pickup", map[string]any{
		"rate_id": rate, "shipment_id": shipment, "purchase_insurance": l.Rate.InsuranceCents > 0 || l.Rate.InsuredCents > 0, "duty_payer": duty,
	}, &booked)
	return booked, err
}

// requote makes a new draft for the parcel now to be shipped and picks the rate
// of the same carrier and service that costs no more than the rate paid.
func (t *Terminal) requote(ctx context.Context, l LabelRequest) (shipment, rate string, err error) {
	fresh, err := t.Quote(ctx, QuoteRequest{From: l.From, To: l.To, Parcel: l.Parcel, Customs: l.Customs, Currency: l.Rate.Currency, International: l.International, InsuredCents: l.Rate.InsuredCents})
	if err != nil {
		if errors.Is(err, ErrNoRates) {
			return "", "", ErrRateGone
		}
		return "", "", err
	}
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
		return "", "", ErrRateGone
	}
	shipment, rate, _, _ = splitTerminalRate(best.ID)
	return shipment, rate, nil
}

type terminalShipment struct {
	ShipmentID string `json:"shipment_id"`
	Status     string `json:"status"`
	Extras     struct {
		TrackingNumber   string `json:"tracking_number"`
		TrackingURL      string `json:"tracking_url"`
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

// FindLabel reads back a purchase: the draft the rate names and the drafts earlier tries made are read, and one
// whose shipment carries a tracking number was booked. Terminal has no idempotency key, so this read is what
// stands between a repeat call and a second purchase. UNVERIFIED like the rest: that a draft shows no tracking
// number until booked is assumed.
func (t *Terminal) FindLabel(ctx context.Context, l LabelRequest) (*Label, error) {
	var drafts []string
	if shipment, _, _, ok := splitTerminalRate(l.Rate.ID); ok {
		drafts = append(drafts, shipment)
	}
	drafts = append(drafts, l.Tried...)
	for _, id := range drafts {
		var got terminalData[terminalShipment]
		err := t.call(ctx, http.MethodGet, "/shipments/"+url.PathEscape(id), nil, &got)
		if ae, ok := err.(*apiError); ok && ae.Status == http.StatusNotFound {
			continue
		}
		if err != nil {
			return nil, err
		}
		x := got.Data.Extras
		if x.TrackingNumber == "" {
			continue
		}
		courier := l.Rate.Carrier
		if courier == "" {
			courier = "terminal"
		}
		return &Label{Carrier: courier, CarrierRef: id, TrackingNumber: x.TrackingNumber, LabelURL: x.ShippingLabelURL, TrackingURL: x.TrackingURL, CostCents: l.Rate.Total()}, nil
	}
	return nil, nil
}
