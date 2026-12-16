package service

import (
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/payroute"
)

func TestAPayoutSetupNamesTheCurrencyAndProviderOfTheDesignersCountry(t *testing.T) {
	for place, want := range map[string]payoutSetup{
		"NG":      {payroute.Paystack, "NGN", "paystack"},
		"Nigeria": {payroute.Paystack, "NGN", "paystack"},
		" ng ":    {payroute.Paystack, "NGN", "paystack"},
		"US":      {payroute.Stripe, "USD", "stripe"},
		"GB":      {payroute.Stripe, "GBP", "stripe"},
		"DE":      {payroute.Stripe, "EUR", "stripe"},
		"CA":      {payroute.Stripe, "CAD", "stripe"},
		"CH":      {payroute.Stripe, "CHF", "stripe"},
		"Germany": {payroute.Stripe, "EUR", "stripe"},
		"KE":      {payroute.Stripe, "KES", "stripe"},
	} {
		got, err := payoutSetupOf(place)
		if err != nil || got != want {
			t.Errorf("payoutSetupOf(%q) = %+v, %v; want %+v", place, got, err, want)
		}
	}
	for _, place := range []string{"", "  ", "ZZ", "Atlantis"} {
		if _, err := payoutSetupOf(place); err == nil {
			t.Errorf("payoutSetupOf(%q) must have no setup", place)
		}
	}
}

// Only a Paystack-paid designer is in naira, and no other designer is: a
// naira charge is what a Paystack payout (naira, no currency field) can pay,
// and any other charge is what a Stripe Connect transfer pays in kind.
func TestOnlyAPaystackPaidDesignerIsInNaira(t *testing.T) {
	for _, c := range payroute.StripeCountries() {
		got, err := payoutSetupOf(c)
		if err != nil {
			continue // a country with no currency in the table has no setup, so no order
		}
		if got.Currency == "NGN" || got.Provider != "stripe" {
			t.Errorf("%s: %+v must be a Stripe, non-naira setup", c, got)
		}
	}
	got, _ := payoutSetupOf("NG")
	if got.Currency != "NGN" || got.Provider != "paystack" {
		t.Fatalf("Nigeria: %+v", got)
	}
}

// The test that fails if a Paystack-payout designer's order can be charged on
// Stripe (which recreates the payout gap), or the reverse, under any
// configuration of the two providers and of Paystack's currency list.
func TestADesignerOrderIsNeverChargedOnTheOtherProvider(t *testing.T) {
	places := append([]string{"NG", "Nigeria"}, payroute.StripeCountries()...)
	for _, place := range places {
		setup, err := payoutSetupOf(place)
		if err != nil {
			continue
		}
		for _, paystack := range []bool{false, true} {
			for _, stripe := range []bool{false, true} {
				for _, list := range [][]string{{"NGN"}, {"NGN", "USD", "EUR", "GBP", "GHS", "KES", "ZAR", "XOF"}, nil} {
					s := &Services{Config: &config.Config{}}
					if paystack {
						s.Config.Paystack.PublicKey = "pk_test_x"
					}
					if stripe {
						s.Config.Ads.Stripe = config.Stripe{SecretKey: "sk_test_x", WebhookSecret: "whsec_x"}
					}
					s.Config.Ads.PaystackCurrencies = list
					got := s.designerOrderProvider(setup)
					switch setup.Route {
					case payroute.Paystack:
						if got == "stripe" || (paystack && got != "paystack") {
							t.Fatalf("%s (paystack route) charged on %q with paystack=%v stripe=%v list=%v", place, got, paystack, stripe, list)
						}
					default:
						if got == "paystack" || (stripe && got != "stripe") {
							t.Fatalf("%s (stripe route, %s) charged on %q with paystack=%v stripe=%v list=%v", place, setup.Currency, got, paystack, stripe, list)
						}
					}
				}
			}
		}
	}
}

func TestAPriceInAnotherCurrencyThanThePayoutIsRefused(t *testing.T) {
	ng, _ := payoutSetupOf("NG")
	if cur, err := pricedIn("", ng); err != nil || cur != "NGN" {
		t.Fatalf("no currency is filled in: %q %v", cur, err)
	}
	if cur, err := pricedIn(" ngn ", ng); err != nil || cur != "NGN" {
		t.Fatalf("a matching currency is kept: %q %v", cur, err)
	}
	_, err := pricedIn("USD", ng)
	e, ok := err.(*Error)
	if !ok || e.Status != 422 || e.Code != "price_currency_mismatch" {
		t.Fatalf("USD for a naira designer: %#v", err)
	}
}
