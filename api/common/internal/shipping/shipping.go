// Package shipping is the carrier seam for cross-border orders (R48): quotes,
// labels and tracking behind one interface, with a fake for local and tests.
package shipping

import (
	"context"
	"errors"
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
}

type LabelRequest struct {
	Reference     string // the order id: a repeated call must not buy a second label
	Rate          Rate
	From, To      Address
	Parcel        Parcel
	Customs       []Item
	International bool
}

type Label struct {
	Carrier        string
	CarrierRef     string
	TrackingNumber string
	LabelURL       string
	CostCents      int64
}

var (
	ErrUnavailable  = errors.New("shipping: carrier unavailable")
	ErrNoRates      = errors.New("shipping: no rates for this route")
	ErrBadSignature = errors.New("shipping: bad webhook signature")
)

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

// Config is how a deployment names its carrier. Adapters marked unverified
// have only been run against fixtures written from the carrier's published
// documentation, never against the live service.
type Config struct {
	Carrier       string // "", "fake", "dhl" or "terminal"
	APIKey        string
	APISecret     string
	AccountNumber string // DHL Express account number
	BaseURL       string // overrides the carrier's production URL (a sandbox)
	WebhookSecret string
}

// Unverified is implemented by adapters not yet exercised against the live
// carrier; the server says so in its log at start.
type Unverified interface{ Unverified() bool }

// Open picks the carrier a deployment runs: "" is off, "fake" the local fake,
// "dhl" and "terminal" the live adapters, anything else a carrier that
// answers unavailable.
func Open(c Config) Carrier {
	switch c.Carrier {
	case "":
		return nil
	case "fake":
		return NewFake(c.WebhookSecret)
	case "dhl":
		return NewDHL(c, nil)
	case "terminal":
		return NewTerminal(c, nil)
	}
	return unavailable{c.Carrier}
}

// New is Open for the carriers that need only a webhook secret.
func New(name, webhookSecret string) Carrier {
	return Open(Config{Carrier: name, WebhookSecret: webhookSecret})
}

type unavailable struct{ name string }

func (u unavailable) Name() string { return u.name }
func (unavailable) Quote(context.Context, QuoteRequest) ([]Rate, error) {
	return nil, ErrUnavailable
}
func (unavailable) BuyLabel(context.Context, LabelRequest) (Label, error) {
	return Label{}, ErrUnavailable
}
func (unavailable) Track(context.Context, string, string) ([]Event, error) {
	return nil, ErrUnavailable
}
func (unavailable) ParseWebhook([]byte, string) (string, []Event, error) {
	return "", nil, ErrUnavailable
}
