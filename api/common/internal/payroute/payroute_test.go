package payroute

import "testing"

func TestForChoosesTheRouteByCountry(t *testing.T) {
	for in, want := range map[string]Route{
		"NG": Paystack, "ng": Paystack, " NG ": Paystack,
		"US": Stripe, "GB": Stripe, "de": Stripe, "AU": Stripe,
		"": None, "ZZ": None, "KP": None,
	} {
		if got := For(in); got != want {
			t.Errorf("For(%q) = %s, want %s", in, got, want)
		}
	}
}

func TestNoCountryHasTwoRoutes(t *testing.T) {
	for _, c := range StripeCountries() {
		if _, ok := PaystackBankSlug(c); ok {
			t.Errorf("%s is in both lists", c)
		}
	}
	if slug, ok := PaystackBankSlug("ng"); !ok || slug != "nigeria" {
		t.Fatalf("slug %q %v", slug, ok)
	}
}
