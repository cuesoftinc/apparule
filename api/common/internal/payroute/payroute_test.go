package payroute

import "testing"

func TestForChoosesTheRouteByCountry(t *testing.T) {
	for in, want := range map[string]Route{
		"NG": Paystack, "ng": Paystack, " NG ": Paystack,
		"US": Stripe, "GB": Stripe, "de": Stripe, "AU": Stripe, "KE": Stripe, "ZA": Stripe, "IN": Stripe, "GI": Stripe,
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

func TestRecipientAgreementExcludesTheFullOnlyCountries(t *testing.T) {
	for in, want := range map[string]bool{"KE": true, "gb": true, "US": false, "GI": false, "NG": false, "": false} {
		if got := RecipientAgreement(in); got != want {
			t.Errorf("RecipientAgreement(%q) = %v, want %v", in, got, want)
		}
	}
}
