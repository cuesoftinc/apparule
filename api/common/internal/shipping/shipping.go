// Package shipping is the carrier seam for cross-border orders (R48): quotes,
// labels and tracking behind one interface, with a fake for local and tests.
package shipping

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"net/http"
	"sort"
	"strings"
	"time"
)

// Statuses a shipment passes through; the carrier's own words map onto these.
const (
	StatusQuoted         = "quoted"
	StatusSelected       = "selected"
	StatusLabelCreated   = "label_created"
	StatusInTransit      = "in_transit"
	StatusOutForDelivery = "out_for_delivery"
	StatusDelivered      = "delivered"
	StatusException      = "exception"
	StatusReturned       = "returned"
)

// Duties payers.
const (
	DutiesNone     = "none"              // domestic: no customs
	DutiesBuyerPay = "buyer_at_delivery" // the carrier collects them from the buyer
	DutiesIncluded = "included"          // the rate already carries them
)

type Address struct {
	Name       string  `json:"name"`
	Phone      string  `json:"phone"`
	Line1      string  `json:"line1"`
	Line2      *string `json:"line2,omitempty"`
	City       string  `json:"city"`
	State      string  `json:"state"`
	PostalCode string  `json:"postal_code"`
	Country    string  `json:"country"`
	// Email, Company and TaxID go on the carrier's customs forms; none is required.
	Email   string `json:"email,omitempty"`
	Company string `json:"company,omitempty"`
	TaxID   string `json:"tax_id,omitempty"`
}

type Parcel struct {
	GarmentType string `json:"garment_type"`
	WeightG     int    `json:"weight_g"`
	LengthCM    int    `json:"length_cm"`
	WidthCM     int    `json:"width_cm"`
	HeightCM    int    `json:"height_cm"`
}

// Item is one line of the customs declaration.
type Item struct {
	Description   string `json:"description"`
	HSCode        string `json:"hs_code"`
	OriginCountry string `json:"origin_country"`
	Quantity      int    `json:"quantity"`
	DeclaredCents int64  `json:"declared_cents"`
}

type Rate struct {
	ID      string `json:"id"`
	Carrier string `json:"carrier"`
	Service string `json:"service"`
	// AmountCents is the carrier's transport rate exactly: no margin is added (R57).
	AmountCents int64 `json:"amount_cents"`
	// InsuranceCents is the carrier's price to insure the parcel at InsuredCents (R58).
	InsuranceCents int64     `json:"insurance_cents"`
	InsuredCents   int64     `json:"insured_cents"`
	Currency       string    `json:"currency"`
	EtaMinDays     int       `json:"eta_min_days"`
	EtaMaxDays     int       `json:"eta_max_days"`
	DutiesIncluded bool      `json:"duties_included"`
	ExpiresAt      time.Time `json:"expires_at"`
}

type Event struct {
	Key         string    `json:"key"`
	Status      string    `json:"status"`
	Description string    `json:"description"`
	Location    string    `json:"location"`
	OccurredAt  time.Time `json:"occurred_at"`
}

// Total is what the shopper pays the carrier through us: transport and insurance.
func (r Rate) Total() int64 { return r.AmountCents + r.InsuranceCents }

type QuoteRequest struct {
	// InsuredCents is the value every parcel is insured at: its declared value (R58).
	InsuredCents  int64
	From, To      Address
	Parcel        Parcel
	Customs       []Item
	Currency      string
	International bool
	// ContentsType and Incoterm go on the customs declaration; empty means merchandise and DAP.
	ContentsType string
	Incoterm     string
}

type LabelRequest struct {
	Reference     string // the order id: a repeated call must not buy a second label
	Rate          Rate
	From, To      Address
	Parcel        Parcel
	Customs       []Item
	International bool
	ContentsType  string
	Incoterm      string
	// Key is the idempotency key of this purchase, the same on every try for one order; an adapter
	// whose carrier takes one sends it.
	Key string
	// Tried lists the carrier's own ids of drafts an earlier try made, so a lookup can find a purchase
	// bought from a draft the rate does not name.
	Tried []string
	// Progress, when set, is called with the carrier's id of a draft the adapter is about to buy, before it
	// buys, so the caller can keep it for a lookup after a crash. An error from it stops the purchase.
	Progress func(carrierRef string) error
}

type Label struct {
	// Adapter is the adapter that bought the label; the router sets it. Carrier is the courier's name.
	Adapter        string
	Carrier        string
	CarrierRef     string
	TrackingNumber string
	LabelURL       string
	CostCents      int64
	// InvoiceURL is the commercial invoice, TrackingURL the carrier's public tracking page and
	// LabelFormat the label's file type (PDF, PNG or ZPL); each is empty when the carrier gives none.
	InvoiceURL  string
	TrackingURL string
	LabelFormat string
}

var (
	ErrUnavailable  = errors.New("shipping: carrier unavailable")
	ErrNoRates      = errors.New("shipping: no rates for this route")
	ErrBadSignature = errors.New("shipping: bad webhook signature")
	// ErrRateGone says a quoted rate can no longer be bought and no equal or cheaper rate
	// of the same carrier and service replaces it.
	ErrRateGone = errors.New("shipping: the quoted rate is no longer available")
	// ErrNoLookup says the carrier cannot be asked whether a purchase went through.
	ErrNoLookup = errors.New("shipping: this carrier cannot look a purchase up")
)

// LabelFinder is implemented by an adapter that can read back a purchase: the label bought for a request
// from the drafts its rate and its earlier tries name. It answers nil and no error only when the carrier
// confirms nothing was bought; an answer it cannot get is an error.
type LabelFinder interface {
	FindLabel(ctx context.Context, l LabelRequest) (*Label, error)
}

// FindLabelWith asks the carrier whether the purchase of l went through.
func FindLabelWith(ctx context.Context, c Carrier, l LabelRequest) (*Label, error) {
	if f, ok := c.(LabelFinder); ok {
		return f.FindLabel(ctx, l)
	}
	return nil, ErrNoLookup
}

// Definite says a purchase error means the carrier bought nothing: it refused the request or the
// rate was gone. Any other failure (a timeout, a server error) leaves the purchase unknown.
func Definite(err error) bool {
	if errors.Is(err, ErrRateGone) || errors.Is(err, ErrNoRates) {
		return true
	}
	var ae *apiError
	return errors.As(err, &ae) && ae.Status >= 400 && ae.Status < 500 && ae.Status != http.StatusRequestTimeout && ae.Status != http.StatusTooManyRequests
}

// Contents types and incoterms a declaration may carry.
var (
	ContentsTypes = []string{"merchandise", "gift", "sample", "returned_goods", "documents", "other"}
	Incoterms     = []string{"DAP"} // DDP waits for a duty calculator: until the duty is priced the buyer pays it at delivery
)

// ValidContents and ValidIncoterm accept the empty string, which means the default.
func ValidContents(v string) bool { return v == "" || contains(ContentsTypes, v) }
func ValidIncoterm(v string) bool { return v == "" || contains(Incoterms, v) }

func contains(list []string, v string) bool {
	for _, x := range list {
		if x == v {
			return true
		}
	}
	return false
}

// Carrier is what a live adapter (DHL Express, Terminal Africa) implements.
// Amounts come back in the currency asked for.
type Carrier interface {
	Name() string
	Quote(ctx context.Context, q QuoteRequest) ([]Rate, error)
	BuyLabel(ctx context.Context, l LabelRequest) (Label, error)
	// Track reads a parcel's events; carrierRef is the id the carrier gave the shipment at label purchase.
	Track(ctx context.Context, trackingNumber, carrierRef string) ([]Event, error)
	// ParseWebhook checks the signature and returns the tracking number and its events.
	ParseWebhook(body []byte, signature string) (string, []Event, error)
}

// fingerprint is a short hash of what a rate was quoted for, the parcel and the
// customs lines; an adapter that finds it changed at label time quotes again.
func fingerprint(p Parcel, items []Item) string {
	h := sha256.New()
	fmt.Fprintf(h, "%s|%d|%d|%d|%d", p.GarmentType, p.WeightG, p.LengthCM, p.WidthCM, p.HeightCM)
	for _, it := range items {
		fmt.Fprintf(h, "|%s/%s/%s/%d/%d", it.Description, it.HSCode, it.OriginCountry, it.Quantity, it.DeclaredCents)
	}
	return hex.EncodeToString(h.Sum(nil))[:10]
}

// Coverer is implemented by an adapter that knows the routes it can quote; an
// adapter without it is asked about every route.
type Coverer interface {
	Covers(origin, destination string) bool
}

// SignatureHeader is implemented by an adapter whose webhook carries its
// signature in a header of its own.
type SignatureHeader interface {
	SignatureHeader() string
}

// legacySignatureHeader is what the first webhook sender used, and the fake still uses.
const legacySignatureHeader = "X-Shipping-Signature"

// Routed is a Carrier that fronts several adapters and sends label, tracking
// and webhooks to the one that issued the shipment.
type Routed interface {
	Carrier
	// TrackVia reads a shipment's events from the named adapter.
	TrackVia(ctx context.Context, adapter, tracking, carrierRef string) ([]Event, error)
	// WebhookVia checks a push from the named adapter ("" is the default one) against its own signature header.
	WebhookVia(adapter string, body []byte, h http.Header) (string, []Event, error)
}

// TrackWith reads tracking through the adapter that bought the label.
func TrackWith(ctx context.Context, c Carrier, adapter, tracking, carrierRef string) ([]Event, error) {
	if r, ok := c.(Routed); ok {
		return r.TrackVia(ctx, adapter, tracking, carrierRef)
	}
	return c.Track(ctx, tracking, carrierRef)
}

// WebhookWith verifies and reads a carrier push from its HTTP headers.
func WebhookWith(c Carrier, adapter string, body []byte, h http.Header) (string, []Event, error) {
	if r, ok := c.(Routed); ok {
		return r.WebhookVia(adapter, body, h)
	}
	return c.ParseWebhook(body, signatureOf(c, h))
}

// signatureOf reads the signature from the header the adapter names, then from the legacy one.
func signatureOf(c Carrier, h http.Header) string {
	if s, ok := c.(SignatureHeader); ok {
		if v := h.Get(s.SignatureHeader()); v != "" {
			return v
		}
	}
	return h.Get(legacySignatureHeader)
}

// Order ranks statuses so an older event never moves a shipment back.
func Rank(status string) int {
	switch status {
	case StatusQuoted:
		return 0
	case StatusSelected:
		return 1
	case StatusLabelCreated:
		return 2
	case StatusInTransit:
		return 3
	case StatusOutForDelivery:
		return 4
	case StatusException:
		return 4
	case StatusReturned:
		return 5
	case StatusDelivered:
		return 6
	}
	return -1
}

// Latest is the status the newest of events reports; empty when none.
func Latest(events []Event) string {
	var at time.Time
	var status string
	for _, e := range events {
		if status == "" || e.OccurredAt.After(at) {
			at, status = e.OccurredAt, e.Status
		}
	}
	return status
}

// Credentials are one adapter's settings.
type Credentials struct {
	APIKey        string
	APISecret     string
	AccountNumber string // DHL Express account number
	BaseURL       string // overrides the carrier's production URL (a sandbox)
	WebhookSecret string
	// Origins lists the origin countries the adapter is asked about; empty asks it about every one.
	Origins []string
}

// Config is how a deployment names its carriers. Adapters marked unverified
// have only been run against fixtures written from the carrier's published
// documentation, never against the live service.
type Config struct {
	// Carrier is one adapter name or a comma list: "fake", "dhl" or "terminal".
	Carrier string
	// The flat fields are the settings of a deployment with one carrier; With holds
	// the settings of each adapter by name and wins over them.
	APIKey        string
	APISecret     string
	AccountNumber string
	BaseURL       string
	WebhookSecret string
	With          map[string]Credentials
}

// Names lists the adapters a deployment runs, in the order named, without repeats.
func (c Config) Names() []string {
	var out []string
	seen := map[string]bool{}
	for _, n := range strings.Split(c.Carrier, ",") {
		if n = strings.ToLower(strings.TrimSpace(n)); n != "" && !seen[n] {
			seen[n] = true
			out = append(out, n)
		}
	}
	return out
}

// credentials is an adapter's settings: its own, else the flat ones when it is the only carrier.
func (c Config) credentials(name string, only bool) Credentials {
	cr := Credentials{}
	if only {
		cr = Credentials{APIKey: c.APIKey, APISecret: c.APISecret, AccountNumber: c.AccountNumber, BaseURL: c.BaseURL, WebhookSecret: c.WebhookSecret}
	}
	w := c.With[name]
	for _, f := range []struct {
		dst *string
		src string
	}{{&cr.APIKey, w.APIKey}, {&cr.APISecret, w.APISecret}, {&cr.AccountNumber, w.AccountNumber}, {&cr.BaseURL, w.BaseURL}, {&cr.WebhookSecret, w.WebhookSecret}} {
		if f.src != "" {
			*f.dst = f.src
		}
	}
	cr.Origins = w.Origins
	return cr
}

// Unverified is implemented by adapters not yet exercised against the live
// carrier; the server says so in its log at start.
type Unverified interface{ Unverified() bool }

// Known lists the adapter names Open accepts.
var Known = []string{"dhl", "fake", "terminal"}

// Open builds the carrier a deployment runs: "" is off; a name or a comma list
// picks adapters, put behind a router. An unknown name, or a live adapter with
// no API key, is an error the server stops at start with.
func Open(c Config) (Carrier, error) {
	names := c.Names()
	if len(names) == 0 {
		return nil, nil
	}
	var adapters []Carrier
	origins := map[string][]string{}
	for _, n := range names {
		cr := c.credentials(n, len(names) == 1)
		a, err := openAdapter(n, cr, c)
		if err != nil {
			return nil, err
		}
		adapters = append(adapters, a)
		origins[n] = cr.Origins
	}
	r, err := NewRouter(origins, adapters...)
	if err != nil {
		return nil, err
	}
	return r, nil
}

func openAdapter(name string, cr Credentials, c Config) (Carrier, error) {
	need := func(env string, vals ...string) error {
		for _, v := range vals {
			if v == "" {
				return fmt.Errorf("shipping: carrier %q needs its API key (%s)", name, env)
			}
		}
		return nil
	}
	flat := cr.APIKey
	envKey := "SHIPPING_API_KEY or SHIPPING_" + strings.ToUpper(name) + "_API_KEY"
	switch name {
	case "fake":
		return NewFake(cr.WebhookSecret), nil
	case "dhl":
		if err := need(envKey, flat); err != nil {
			return nil, err
		}
		if cr.APISecret == "" || cr.AccountNumber == "" {
			return nil, fmt.Errorf("shipping: carrier %q needs its API secret and account number", name)
		}
		return NewDHL(Config{Carrier: name, APIKey: cr.APIKey, APISecret: cr.APISecret, AccountNumber: cr.AccountNumber, BaseURL: cr.BaseURL, WebhookSecret: cr.WebhookSecret}, nil), nil
	case "terminal":
		if err := need(envKey, flat); err != nil {
			return nil, err
		}
		return NewTerminal(Config{Carrier: name, APIKey: cr.APIKey, AccountNumber: cr.AccountNumber, BaseURL: cr.BaseURL, WebhookSecret: cr.WebhookSecret}, nil), nil
	}
	known := append([]string(nil), Known...)
	sort.Strings(known)
	return nil, fmt.Errorf("shipping: unknown carrier %q (known: %s)", name, strings.Join(known, ", "))
}

// liveDefaults are the adapters whose default base URL is the carrier's live API.
var liveDefaults = map[string]string{"terminal": terminalProduction, "dhl": dhlProduction}

// LiveSettings names the settings that would make an adapter call its carrier's live API, resolved exactly as Open
// resolves them: no base URL (the live default) or the live host. A deployment that is not
// production refuses to start on any of them. Values are never returned, only setting names.
func (c Config) LiveSettings() []string {
	names := c.Names()
	only := len(names) == 1
	var out []string
	for _, n := range names {
		cr := c.credentials(n, only)
		own := c.With[n]
		setting := func(field, ownValue string) string {
			if ownValue != "" || !only {
				return "SHIPPING_" + strings.ToUpper(n) + "_" + field
			}
			return "SHIPPING_" + field
		}
		if live, ok := liveDefaults[n]; ok {
			base := strings.TrimRight(strings.ToLower(strings.TrimSpace(cr.BaseURL)), "/")
			if base == "" || strings.HasPrefix(base, strings.TrimRight(live, "/")) || hostOf(base) == hostOf(live) {
				out = append(out, setting("BASE_URL", own.BaseURL)+" (carrier "+n+" would call its live API)")
			}
		}
	}
	return out
}

func hostOf(raw string) string {
	raw = strings.TrimPrefix(strings.TrimPrefix(raw, "https://"), "http://")
	if i := strings.IndexAny(raw, "/:"); i >= 0 {
		raw = raw[:i]
	}
	return raw
}
