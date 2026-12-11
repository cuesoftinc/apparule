package shipping

import (
	"math"
	"strings"
	"testing"
)

func addr(country, postal string) Address {
	return Address{Name: "Ada Obi", Phone: "+234 803 123 4567", Line1: "1 Marina", City: "Lagos", State: "Lagos", PostalCode: postal, Country: country}
}

func fields(errs []FieldError) map[string]bool {
	m := map[string]bool{}
	for _, e := range errs {
		m[e.Field] = true
	}
	return m
}

func TestAddressRequiresRealCountryPhoneAndFields(t *testing.T) {
	a := addr("XX", "")
	a.Phone, a.Name, a.Line1 = "abc", "", ""
	f := fields(Validate(a))
	for _, want := range []string{"country", "phone", "name", "line1"} {
		if !f[want] {
			t.Errorf("missing error for %s: %v", want, f)
		}
	}
}

func TestHSCodeFollowsGarmentAndFibre(t *testing.T) {
	cases := []struct{ g, fabric, want string }{
		{"dress", "Ankara cotton", "620442"}, {"dress", "satin", "620443"}, {"dress", "silk", "620449"},
		{"agbada", "cotton", "621132"}, {"headwear", "", "650500"}, {"nonsense", "", "620449"},
	}
	for _, c := range cases {
		if got := HSCode(c.g, c.fabric); got != c.want {
			t.Errorf("%s/%s: %s want %s", c.g, c.fabric, got, c.want)
		}
	}
	if GuessGarment("Agbada set — royal blue") != "agbada" || GuessGarment("Wrap thing") != "dress" {
		t.Error("caption guess")
	}
}

func TestCustomsValidation(t *testing.T) {
	ok := []Item{{Description: "Cotton dress", HSCode: "6204.42", OriginCountry: "NG", Quantity: 1, DeclaredCents: 5000}}
	out, errs := ValidateCustoms(ok, 5000)
	if len(errs) != 0 || out[0].HSCode != "620442" {
		t.Fatalf("%v %v", out, errs)
	}
	bad := []Item{{Description: "x", HSCode: "12", OriginCountry: "ZZ", Quantity: 0, DeclaredCents: 0}}
	_, errs = ValidateCustoms(bad, 5000)
	if len(errs) != 5 {
		t.Fatalf("want 5 errors, got %v", errs)
	}
	if _, errs := ValidateCustoms(nil, 5000); len(errs) != 1 {
		t.Fatal("empty declaration must fail")
	}
}

func TestDutiesNoteIsHonest(t *testing.T) {
	if p, n := Duties(false, "NG", false); p != DutiesNone || n != "" {
		t.Error("domestic has no duties")
	}
	p, n := Duties(true, "US", false)
	if p != DutiesBuyerPay || n == "" {
		t.Error("international default is buyer at delivery")
	}
	if p, _ := Duties(true, "US", true); p != DutiesIncluded {
		t.Error("included only when the carrier says so")
	}
}

func TestOpenPicksTheCarriers(t *testing.T) {
	if c, err := Open(Config{}); c != nil || err != nil {
		t.Error("off")
	}
	c, err := Open(Config{Carrier: "fake", WebhookSecret: "s"})
	if err != nil || c.Name() != "fake" {
		t.Error("fake", err)
	}
	if _, err := Open(Config{Carrier: "pigeon"}); err == nil || !strings.Contains(err.Error(), `unknown carrier "pigeon"`) {
		t.Errorf("an unknown carrier stops the server at start: %v", err)
	}
	if _, err := Open(Config{Carrier: "fake,fake"}); err != nil {
		t.Errorf("a repeated name is read once: %v", err)
	}
	for _, name := range []string{"dhl", "terminal"} {
		if _, err := Open(Config{Carrier: name}); err == nil || !strings.Contains(err.Error(), "API") {
			t.Errorf("%s with no key must refuse to start: %v", name, err)
		}
	}
	if _, err := Open(Config{Carrier: "fake,terminal", With: map[string]Credentials{"terminal": {APIKey: "k"}}}); err != nil {
		t.Errorf("a carrier's own settings count: %v", err)
	}
	if _, err := Open(Config{Carrier: "fake,terminal", APIKey: "k"}); err == nil {
		t.Error("the flat key belongs to a lone carrier only")
	}
}

func TestCustomsCannotDeclareMoreThanTheOrderIsWorth(t *testing.T) {
	line := Item{Description: "Ankara dress", HSCode: "620442", OriginCountry: "NG", Quantity: 2, DeclaredCents: 3000}
	if _, errs := ValidateCustoms([]Item{line}, 6000); len(errs) != 0 {
		t.Fatalf("a declaration equal to the price: %v", errs)
	}
	if _, errs := ValidateCustoms([]Item{line}, 5999); len(errs) != 1 || errs[0].Field != "customs" {
		t.Fatalf("a declaration above the price: %v", errs)
	}
	if _, errs := ValidateCustoms([]Item{line}, 0); len(errs) != 1 {
		t.Fatalf("with no price to hold it to: %v", errs)
	}
}

func TestCustomsCapsLinesPiecesAndValue(t *testing.T) {
	line := Item{Description: "Ankara dress", HSCode: "620442", OriginCountry: "NG", Quantity: 1, DeclaredCents: 1000}
	many := make([]Item, MaxCustomsLines+1)
	for i := range many {
		many[i] = line
	}
	if _, errs := ValidateCustoms(many, 1<<40); len(errs) != 1 {
		t.Fatalf("%d lines: %v", len(many), errs)
	}
	if _, errs := ValidateCustoms([]Item{{Description: "Ankara dress", HSCode: "620442", OriginCountry: "NG", Quantity: 100, DeclaredCents: 1}}, 1<<40); len(errs) != 1 {
		t.Fatalf("100 pieces on one line: %v", errs)
	}
	if _, errs := ValidateCustoms([]Item{{Description: "Ankara dress", HSCode: "620442", OriginCountry: "NG", Quantity: 1, DeclaredCents: MaxDeclaredCents + 1}}, math.MaxInt64); len(errs) != 1 {
		t.Fatalf("a piece worth more than any garment: %v", errs)
	}
}

func TestCustomsTotalNeverOverflows(t *testing.T) {
	if got, ok := CustomsTotal([]Item{{Quantity: 3, DeclaredCents: 100}, {Quantity: 1, DeclaredCents: 50}}); !ok || got != 350 {
		t.Fatalf("%d %v", got, ok)
	}
	for name, items := range map[string][]Item{
		"a line that overflows":   {{Quantity: 99, DeclaredCents: math.MaxInt64 / 2}},
		"lines that sum past max": {{Quantity: 1, DeclaredCents: math.MaxInt64 - 5}, {Quantity: 1, DeclaredCents: 10}},
		"a negative piece":        {{Quantity: 1, DeclaredCents: -1}},
		"a negative count":        {{Quantity: -1, DeclaredCents: 1}},
	} {
		if _, ok := CustomsTotal(items); ok {
			t.Errorf("%s was summed", name)
		}
	}
	if _, errs := ValidateCustoms([]Item{{Description: "Ankara dress", HSCode: "620442", OriginCountry: "NG", Quantity: 1, DeclaredCents: math.MaxInt64}}, math.MaxInt64); len(errs) == 0 {
		t.Error("an absurd declaration was accepted")
	}
}

func TestAddressNewFieldsAreCheckedWhenGiven(t *testing.T) {
	a := addr("NG", "100001")
	if errs := Validate(a); len(errs) != 0 {
		t.Fatalf("the fields are optional: %v", errs)
	}
	a.Email, a.Company, a.TaxID = "ife@example.com", "Ife Studio Ltd", "NG-TIN 123/45"
	if errs := Validate(a); len(errs) != 0 {
		t.Fatalf("good values: %v", errs)
	}
	a.Email, a.Company, a.TaxID = "not an email", strings.Repeat("x", 81), "!!"
	got := fields(Validate(a))
	if !got["email"] || !got["company"] || !got["tax_id"] {
		t.Fatalf("every bad value is named: %v", got)
	}
}

// A deployment adds EasyPost beside its current carrier without renaming that carrier's settings: the flat
// SHIPPING_API_KEY and its companions stay with the first carrier that is not EasyPost.
func TestTheFlatSettingsStayWithTheCurrentCarrierWhenEasyPostIsAdded(t *testing.T) {
	cfg := Config{Carrier: "terminal,easypost", APIKey: "terminal-key", WebhookSecret: "terminal-hook",
		With: map[string]Credentials{"easypost": {APIKey: "ep-key", WebhookSecret: "ep-hook"}}}
	if got := cfg.credentials("terminal", false); got.APIKey != "terminal-key" || got.WebhookSecret != "terminal-hook" {
		t.Fatalf("the current carrier keeps the flat names: %+v", got)
	}
	if got := cfg.credentials("easypost", false); got.APIKey != "ep-key" || got.WebhookSecret != "ep-hook" {
		t.Fatalf("easypost reads its own: %+v", got)
	}
	if c, err := Open(cfg); err != nil || c == nil {
		t.Fatalf("both start: %v", err)
	}
	// EasyPost never takes the flat key, even listed first.
	if got := (Config{Carrier: "easypost,terminal", APIKey: "terminal-key"}).credentials("easypost", false); got.APIKey != "" {
		t.Fatalf("easypost took the flat key: %+v", got)
	}
	if _, err := Open(Config{Carrier: "terminal,easypost", APIKey: "terminal-key"}); err == nil {
		t.Fatal("easypost with no key of its own must stop the start")
	}
}
