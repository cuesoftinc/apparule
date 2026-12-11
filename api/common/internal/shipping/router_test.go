package shipping

import (
	"context"
	"errors"
	"net/http"
	"strings"
	"testing"
	"time"
)

// stub is a second carrier: it answers what it is told, covers the origins it lists and signs in a header of its own.
type stub struct {
	name    string
	origins []string
	rates   []Rate
	err     error
	header  string
	bought  []LabelRequest
	tracked []string
}

func (s *stub) Name() string { return s.name }
func (s *stub) Covers(origin, _ string) bool {
	for _, o := range s.origins {
		if o == origin {
			return true
		}
	}
	return false
}
func (s *stub) SignatureHeader() string { return s.header }
func (s *stub) Quote(context.Context, QuoteRequest) ([]Rate, error) {
	return append([]Rate(nil), s.rates...), s.err
}
func (s *stub) BuyLabel(_ context.Context, l LabelRequest) (Label, error) {
	s.bought = append(s.bought, l)
	return Label{Carrier: "Courier of " + s.name, TrackingNumber: "T-" + s.name, CarrierRef: "ref-" + s.name}, nil
}
func (s *stub) Track(_ context.Context, tracking, ref string) ([]Event, error) {
	s.tracked = append(s.tracked, tracking+"/"+ref)
	return []Event{{Key: "e", Status: StatusInTransit}}, nil
}
func (s *stub) ParseWebhook(_ []byte, sig string) (string, []Event, error) {
	if sig != "ok-"+s.name {
		return "", nil, ErrBadSignature
	}
	return "T-" + s.name, []Event{{Key: "w", Status: StatusDelivered}}, nil
}

func quoteFrom(origin string) QuoteRequest {
	return QuoteRequest{From: addr(origin, "100001"), To: addr("GB", "SW1A 1AA"), Parcel: DefaultParcel("dress"), Currency: "USD", InsuredCents: 100_00, International: true}
}

func twoCarriers(t *testing.T) (*Router, *Fake, *stub) {
	t.Helper()
	fake := NewFake("sec")
	fake.Origins = []string{"NG", "GH"}
	other := &stub{name: "other", origins: []string{"GH", "KE"}, header: "X-Other-Sig",
		rates: []Rate{{ID: "x1", Carrier: "ups", Service: "Saver", AmountCents: 40_00, InsuredCents: 100_00, Currency: "USD"}}}
	r, err := NewRouter(nil, fake, other)
	if err != nil {
		t.Fatal(err)
	}
	return r, fake, other
}

func TestQuoteAsksOnlyTheCarriersThatCoverTheOriginAndTagsEachRate(t *testing.T) {
	r, _, _ := twoCarriers(t)
	ctx := context.Background()
	rates, err := r.Quote(ctx, quoteFrom("NG"))
	if err != nil || len(rates) != 2 {
		t.Fatalf("Nigeria is the fake's alone: %+v %v", rates, err)
	}
	for _, rt := range rates {
		if !strings.HasPrefix(rt.ID, "fake~fake-") {
			t.Errorf("untagged rate %q", rt.ID)
		}
	}
	rates, err = r.Quote(ctx, quoteFrom("KE"))
	if err != nil || len(rates) != 1 || rates[0].ID != "other~x1" {
		t.Fatalf("Kenya is the other's alone: %+v %v", rates, err)
	}
	rates, err = r.Quote(ctx, quoteFrom("GH"))
	if err != nil || len(rates) != 3 || !strings.HasPrefix(rates[0].ID, "fake~") || rates[2].ID != "other~x1" {
		t.Fatalf("Ghana is covered by both, merged in the order named: %+v %v", rates, err)
	}
	if _, err := r.Quote(ctx, quoteFrom("ZA")); !errors.Is(err, ErrNoRates) {
		t.Fatalf("an origin nobody covers: %v", err)
	}
}

func TestQuoteSurvivesOneCarrierFailingAndReportsWhenAllFail(t *testing.T) {
	r, fake, other := twoCarriers(t)
	ctx := context.Background()
	fake.FailQuote = ErrUnavailable
	rates, err := r.Quote(ctx, quoteFrom("GH"))
	if err != nil || len(rates) != 1 || rates[0].ID != "other~x1" {
		t.Fatalf("one carrier down: %+v %v", rates, err)
	}
	other.err = ErrUnavailable
	if _, err := r.Quote(ctx, quoteFrom("GH")); !errors.Is(err, ErrUnavailable) {
		t.Fatalf("every carrier down is unavailable, not no rates: %v", err)
	}
	fake.FailQuote, other.err, other.rates = ErrNoRates, ErrNoRates, nil
	if _, err := r.Quote(ctx, quoteFrom("GH")); !errors.Is(err, ErrNoRates) {
		t.Fatalf("every carrier without rates: %v", err)
	}
}

func TestConfiguredOriginsNarrowAnAdapter(t *testing.T) {
	fake := NewFake("")
	r, err := NewRouter(map[string][]string{"fake": {"ke"}}, fake)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := r.Quote(context.Background(), quoteFrom("NG")); !errors.Is(err, ErrNoRates) {
		t.Fatalf("Nigeria is not on the fake's list: %v", err)
	}
	if rates, err := r.Quote(context.Background(), quoteFrom("KE")); err != nil || len(rates) != 2 {
		t.Fatalf("Kenya is: %v %v", rates, err)
	}
}

func TestLabelTrackingAndWebhooksGoToTheAdapterThatIssuedTheShipment(t *testing.T) {
	r, _, other := twoCarriers(t)
	ctx := context.Background()
	label, err := r.BuyLabel(ctx, LabelRequest{Reference: "o1", Rate: Rate{ID: "other~x1"}})
	if err != nil || label.Adapter != "other" || label.Carrier != "Courier of other" || len(other.bought) != 1 || other.bought[0].Rate.ID != "x1" {
		t.Fatalf("%+v %v bought %+v", label, err, other.bought)
	}
	fl, err := r.BuyLabel(ctx, LabelRequest{Reference: "o2", Rate: Rate{ID: "fake~fake-international-standard"}})
	if err != nil || fl.Adapter != "fake" || fl.Carrier != "fake" {
		t.Fatalf("%+v %v", fl, err)
	}
	if _, err := r.BuyLabel(ctx, LabelRequest{Rate: Rate{ID: "fake-international-standard"}}); !errors.Is(err, ErrUnavailable) {
		t.Fatalf("an untagged id among two carriers belongs to nobody: %v", err)
	}
	if _, err := r.BuyLabel(ctx, LabelRequest{Rate: Rate{ID: "ghost~x"}}); !errors.Is(err, ErrUnavailable) {
		t.Fatalf("an unknown adapter: %v", err)
	}

	if _, err := r.TrackVia(ctx, "other", "TN", "REF"); err != nil || len(other.tracked) != 1 || other.tracked[0] != "TN/REF" {
		t.Fatalf("tracking read from the wrong adapter: %v %v", other.tracked, err)
	}
	if _, err := r.TrackVia(ctx, "ghost", "TN", "REF"); !errors.Is(err, ErrUnavailable) {
		t.Fatalf("an adapter that is not running: %v", err)
	}

	h := http.Header{"X-Other-Sig": {"ok-other"}}
	if tn, ev, err := r.WebhookVia("other", nil, h); err != nil || tn != "T-other" || len(ev) != 1 {
		t.Fatalf("%q %v %v", tn, ev, err)
	}
	if _, _, err := r.WebhookVia("fake", nil, h); !errors.Is(err, ErrBadSignature) {
		t.Fatalf("another adapter's header does not sign for the fake: %v", err)
	}
	if _, _, err := r.WebhookVia("ghost", nil, h); !errors.Is(err, ErrBadSignature) {
		t.Fatalf("an unknown adapter: %v", err)
	}
	// The legacy header still reaches an adapter that names none of its own in the request.
	body := []byte(`{"tracking_number":"FK1","events":[{"id":"1","status":"delivered","occurred_at":"2026-12-09T10:00:00Z"}]}`)
	legacy := http.Header{"X-Shipping-Signature": {Sign("sec", body)}}
	if tn, _, err := r.WebhookVia("", body, legacy); err != nil || tn != "FK1" {
		t.Fatalf("the default adapter in the legacy header: %q %v", tn, err)
	}
}

func TestARateStoredBeforeTheRouterStillReachesALoneAdapter(t *testing.T) {
	r, err := NewRouter(nil, NewFake(""))
	if err != nil {
		t.Fatal(err)
	}
	label, err := r.BuyLabel(context.Background(), LabelRequest{Reference: "o", Rate: Rate{ID: "fake-international-standard", AmountCents: 100}})
	if err != nil || label.Adapter != "fake" {
		t.Fatalf("%+v %v", label, err)
	}
}

func TestARouterRefusesNameClashes(t *testing.T) {
	if _, err := NewRouter(nil, NewFake(""), NewFake("")); err == nil {
		t.Error("two adapters with one name")
	}
	if _, err := NewRouter(nil); err == nil {
		t.Error("no adapter")
	}
	if _, err := NewRouter(nil, &stub{name: "a~b"}); err == nil {
		t.Error("a name that breaks the rate tag")
	}
}

func TestFakeCoversOnlyItsOrigins(t *testing.T) {
	f := NewFake("")
	f.Origins = []string{"NG"}
	f.Now = func() time.Time { return time.Date(2026, 12, 1, 0, 0, 0, 0, time.UTC) }
	if _, err := f.Quote(context.Background(), quoteFrom("KE")); !errors.Is(err, ErrNoRates) {
		t.Fatalf("an uncovered origin: %v", err)
	}
}

func TestFindLabelGoesToTheAdapterThatIssuedTheRateAndAnAdapterWithNoLookupSaysSo(t *testing.T) {
	r, fake, _ := twoCarriers(t)
	ctx := context.Background()
	fake.Origins = nil
	label, err := r.BuyLabel(ctx, LabelRequest{Reference: "o1", Rate: Rate{ID: "fake~fake-international-standard"}})
	if err != nil {
		t.Fatal(err)
	}
	got, err := r.FindLabel(ctx, LabelRequest{Reference: "o1", Rate: Rate{ID: "fake~fake-international-standard"}})
	if err != nil || got == nil || got.TrackingNumber != label.TrackingNumber || got.Adapter != "fake" {
		t.Fatalf("%+v %v", got, err)
	}
	if got, err := r.FindLabel(ctx, LabelRequest{Reference: "nobody", Rate: Rate{ID: "fake~fake-international-standard"}}); err != nil || got != nil {
		t.Fatalf("a reference nothing was bought for: %+v %v", got, err)
	}
	if _, err := r.FindLabel(ctx, LabelRequest{Reference: "o1", Rate: Rate{ID: "other~x1"}}); !errors.Is(err, ErrNoLookup) {
		t.Fatalf("the stub cannot look a purchase up: %v", err)
	}
	if name, ok := r.AdapterOf("other~x1"); !ok || name != "other" {
		t.Fatalf("%q %v", name, ok)
	}
}

func TestOnlyARefusalMeansNothingWasBought(t *testing.T) {
	for err, want := range map[error]bool{
		ErrRateGone: true, ErrNoRates: true,
		&apiError{Status: 422}: true, &apiError{Status: 404}: true,
		&apiError{Status: 500}: false, &apiError{Status: 429}: false, &apiError{Status: 408}: false,
		errors.New("connection reset"): false, ErrUnavailable: false, context.DeadlineExceeded: false,
	} {
		if got := Definite(err); got != want {
			t.Errorf("%v: %v, want %v", err, got, want)
		}
	}
}

func TestFakeFindLabelReadsTheCarriersRecord(t *testing.T) {
	f := NewFake("")
	f.NoDedupe = true
	ctx := context.Background()
	f.DropReply = errors.New("lost")
	if _, err := f.BuyLabel(ctx, LabelRequest{Reference: "o"}); err == nil {
		t.Fatal("the reply is dropped")
	}
	f.DropReply = nil
	got, err := f.FindLabel(ctx, LabelRequest{Reference: "o"})
	if err != nil || got == nil || f.Purchases != 1 {
		t.Fatalf("%+v %v after %d purchases", got, err, f.Purchases)
	}
	f.FailFind = errors.New("down")
	if _, err := f.FindLabel(ctx, LabelRequest{Reference: "o"}); err == nil {
		t.Fatal("a lookup that cannot be answered is an error")
	}
}

func TestValidEmailAndDHLCarriesTheReceiversEmail(t *testing.T) {
	for in, want := range map[string]bool{"amy@example.com": true, " amy@example.com ": true, "": false, "amy": false, "a b@c.d": false} {
		if ValidEmail(in) != want {
			t.Errorf("%q", in)
		}
	}
	a := addr("GB", "SW1A 1AA")
	if _, ok := dhlAddress(a)["contactInformation"].(map[string]string)["email"]; ok {
		t.Error("no email, none sent")
	}
	a.Email = "amy@example.com"
	if got := dhlAddress(a)["contactInformation"].(map[string]string)["email"]; got != "amy@example.com" {
		t.Errorf("email %q", got)
	}
}
