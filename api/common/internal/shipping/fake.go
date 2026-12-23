package shipping

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"sync"
	"time"
)

// Fake prices by route class and weight, buys labels without a network and
// keeps tracking events a test or the mock pushes in.
type Fake struct {
	secret string
	// FailLabel, when set, makes BuyLabel return it.
	FailLabel error
	// LabelCostDelta is added to the rate when a label is bought, as a carrier
	// reweigh or surcharge would.
	LabelCostDelta int64
	// InsuredAt, when set, is the value the fake can insure parcels at, whatever was asked.
	InsuredAt int64
	// FailQuote, when set, makes Quote return it.
	FailQuote error
	// NoDedupe makes the fake buy a label on every call, as a carrier with no idempotency would; Purchases
	// counts them, and the carrier-side record FindLabel reads is kept either way.
	NoDedupe  bool
	Purchases int
	// BuyDelay holds every purchase for this long before it is made.
	BuyDelay time.Duration
	// DraftRef, when set, makes a purchase come from a draft of that id: the fake reports it through Progress
	// before buying and keeps the purchase under it, so FindLabel finds it only when the draft is in Tried.
	DraftRef string
	// DropReply makes a purchase go through at the carrier and then fail on the way back, as a timeout does.
	DropReply error
	// FailFind, when set, makes FindLabel return it.
	FailFind error
	// LastQuote and LastLabel are the newest requests the fake was given, for a test to read.
	LastQuote QuoteRequest
	LastLabel LabelRequest
	// Inline makes the label and the invoice come back as data URLs, as DHL's do.
	Inline bool
	// Alias, when set, is the name the fake answers to, so a router can front two of them.
	Alias string
	// FailTrack, when set, makes Track return it.
	FailTrack error
	// Origins, when set, are the only origin countries the fake covers; a route from another is ErrNoRates.
	Origins []string
	Now     func() time.Time

	mu      sync.Mutex
	events  map[string][]Event
	bought  map[string]Label
	byRef   map[string]Label
	byDraft map[string]Label
}

func NewFake(webhookSecret string) *Fake {
	return &Fake{secret: webhookSecret, Now: time.Now, events: map[string][]Event{}, bought: map[string]Label{}, byRef: map[string]Label{}, byDraft: map[string]Label{}}
}

func (f *Fake) Name() string {
	if f.Alias != "" {
		return f.Alias
	}
	return "fake"
}

// Covers says whether the fake quotes a route: any, unless Origins narrows it.
func (f *Fake) Covers(origin, _ string) bool {
	if len(f.Origins) == 0 {
		return true
	}
	for _, o := range f.Origins {
		if o == origin {
			return true
		}
	}
	return false
}

// SignatureHeader is the header the fake's webhook is signed in.
func (*Fake) SignatureHeader() string { return legacySignatureHeader }

// usdPer is a minor-unit multiplier per USD cent, rough and fixed: the fake
// needs plausible numbers in the shopper's currency, nothing more.
var usdPer = map[string]float64{"USD": 1, "EUR": 0.92, "GBP": 0.79, "NGN": 1500, "GHS": 15, "KES": 130, "ZAR": 18, "XOF": 600, "CAD": 1.37, "AUD": 1.5, "AED": 3.67}

var region = map[string]string{
	"NG": "WA", "GH": "WA", "SN": "WA", "CI": "WA", "BJ": "WA", "TG": "WA",
	"KE": "EA", "TZ": "EA", "UG": "EA", "RW": "EA", "ET": "EA",
	"ZA": "SA", "ZW": "SA", "ZM": "SA", "BW": "SA", "NA": "SA", "MZ": "SA",
}

func routeClass(from, to string) (string, int, int, int64) {
	switch {
	case from == to:
		return "domestic", 1, 3, 800
	case region[from] != "" && region[from] == region[to]:
		return "regional", 3, 6, 2400
	case region[from] != "" && region[to] != "":
		return "pan_african", 4, 8, 3600
	}
	return "international", 3, 7, 5200
}

func (f *Fake) Quote(_ context.Context, q QuoteRequest) ([]Rate, error) {
	f.mu.Lock()
	f.LastQuote = q
	f.mu.Unlock()
	if f.FailQuote != nil {
		return nil, f.FailQuote
	}
	if q.From.Country == "" || q.To.Country == "" || q.Parcel.WeightG <= 0 || !f.Covers(q.From.Country, q.To.Country) {
		return nil, ErrNoRates
	}
	mult, ok := usdPer[q.Currency]
	if !ok {
		mult = 1
	}
	class, lo, hi, base := routeClass(q.From.Country, q.To.Country)
	// A dimensional weight rule: the heavier of real and volumetric, per 500 g.
	vol := q.Parcel.LengthCM * q.Parcel.WidthCM * q.Parcel.HeightCM * 1000 / 5000
	w := max(q.Parcel.WeightG, vol)
	units := int64((w + 499) / 500)
	usd := base + units*(base/4)
	now := f.Now().UTC()
	price := func(factor float64) int64 { return int64(float64(usd) * factor * mult) }
	exp := now.Add(24 * time.Hour)
	// The fake carrier insures at 1.5 % of the declared value, with the cost of its own ceiling.
	insured := q.InsuredCents
	if f.InsuredAt != 0 {
		insured = f.InsuredAt
	}
	insure := func() int64 { return insured * 15 / 1000 }
	return []Rate{
		{ID: "fake-" + class + "-express", Carrier: "fake", Service: "Express", AmountCents: price(1.6), InsuranceCents: insure(), InsuredCents: insured, Currency: q.Currency, EtaMinDays: max(1, lo-2), EtaMaxDays: max(2, hi-3), ExpiresAt: exp},
		{ID: "fake-" + class + "-standard", Carrier: "fake", Service: "Standard", AmountCents: price(1), InsuranceCents: insure(), InsuredCents: insured, Currency: q.Currency, EtaMinDays: lo, EtaMaxDays: hi, ExpiresAt: exp},
	}, nil
}

func (f *Fake) BuyLabel(_ context.Context, l LabelRequest) (Label, error) {
	if f.FailLabel != nil {
		// The fake stands for a carrier, so its failure is the carrier's answer, as a real adapter's would be.
		if errors.Is(f.FailLabel, ErrUnavailable) || errors.Is(f.FailLabel, ErrRateGone) || errors.Is(f.FailLabel, ErrNoRates) {
			return Label{}, f.FailLabel
		}
		return Label{}, fmt.Errorf("%w: %w", ErrUnavailable, f.FailLabel)
	}
	if f.BuyDelay > 0 {
		time.Sleep(f.BuyDelay)
	}
	if f.DraftRef != "" && l.Progress != nil {
		if err := l.Progress(f.DraftRef); err != nil {
			return Label{}, err
		}
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	if got, ok := f.bought[l.Reference]; ok && !f.NoDedupe {
		return got, nil
	}
	f.Purchases++
	f.LastLabel = l
	sum := sha256.Sum256([]byte(l.Reference))
	tn := "FK" + strings.ToUpper(hex.EncodeToString(sum[:5]))
	if f.NoDedupe {
		tn += fmt.Sprintf("-%d", f.Purchases)
	}
	label := Label{Carrier: f.Name(), CarrierRef: "shp_" + tn, TrackingNumber: tn, LabelURL: "https://labels.apparule.invalid/" + tn + ".pdf", LabelFormat: "PDF",
		TrackingURL: "https://track.apparule.invalid/" + tn, CostCents: l.Rate.Total() + f.LabelCostDelta}
	if l.International {
		label.InvoiceURL = "https://labels.apparule.invalid/" + tn + "-invoice.pdf"
	}
	if f.Inline {
		label.LabelURL = "data:application/pdf;base64," + base64.StdEncoding.EncodeToString([]byte("%PDF-label "+tn))
		if l.International {
			label.InvoiceURL = "data:application/pdf;base64," + base64.StdEncoding.EncodeToString([]byte("%PDF-invoice "+tn))
		}
	}
	f.bought[l.Reference] = label
	if f.DraftRef != "" {
		f.byDraft[f.DraftRef] = label
	} else {
		f.byRef[l.Reference] = label
	}
	if f.DropReply != nil {
		return Label{}, f.DropReply
	}
	return label, nil
}

// FindLabel reads the carrier's own record of what was bought for a reference.
func (f *Fake) FindLabel(_ context.Context, l LabelRequest) (*Label, error) {
	if f.FailFind != nil {
		return nil, f.FailFind
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	if got, ok := f.byRef[l.Reference]; ok {
		return &got, nil
	}
	for _, d := range l.Tried {
		if got, ok := f.byDraft[d]; ok {
			return &got, nil
		}
	}
	return nil, nil
}

// Push adds tracking events, as a carrier would.
func (f *Fake) Push(tracking string, events ...Event) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.events[tracking] = append(f.events[tracking], events...)
}

func (f *Fake) Track(_ context.Context, tracking, _ string) ([]Event, error) {
	if f.FailTrack != nil {
		return nil, f.FailTrack
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	return append([]Event(nil), f.events[tracking]...), nil
}

type webhookBody struct {
	TrackingNumber string `json:"tracking_number"`
	Events         []struct {
		ID          string    `json:"id"`
		Status      string    `json:"status"`
		Description string    `json:"description"`
		Location    string    `json:"location"`
		OccurredAt  time.Time `json:"occurred_at"`
	} `json:"events"`
}

// Sign is the fake carrier's webhook signature: hex HMAC-SHA256 of the body.
func Sign(secret string, body []byte) string {
	m := hmac.New(sha256.New, []byte(secret))
	m.Write(body)
	return hex.EncodeToString(m.Sum(nil))
}

func (f *Fake) ParseWebhook(body []byte, signature string) (string, []Event, error) {
	if f.secret == "" || !hmac.Equal([]byte(Sign(f.secret, body)), []byte(strings.ToLower(signature))) {
		return "", nil, ErrBadSignature
	}
	var w webhookBody
	if err := json.Unmarshal(body, &w); err != nil || w.TrackingNumber == "" {
		return "", nil, fmt.Errorf("shipping: unreadable webhook")
	}
	var out []Event
	for _, e := range w.Events {
		out = append(out, Event{Key: e.ID, Status: e.Status, Description: e.Description, Location: e.Location, OccurredAt: e.OccurredAt.UTC()})
	}
	return w.TrackingNumber, out, nil
}
