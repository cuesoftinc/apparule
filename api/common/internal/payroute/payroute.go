// Package payroute decides how a designer is paid: by the country of the
// designer's profile. Paystack pays the countries it lists here; Stripe
// Connect pays the rest of the countries Stripe supports; any other country
// has no payout route yet. This is the one place the lists live (R39).
package payroute

import "strings"

// Route is how a designer is paid.
type Route string

const (
	// Paystack pays by bank transfer to a verified recipient.
	Paystack Route = "paystack"
	// Stripe pays by transfer to a Connect Express account.
	Stripe Route = "stripe"
	// None means no provider pays that country yet.
	None Route = "none"
)

// paystackBankCountries are the countries Paystack pays out to, by the name
// its bank list takes. Only Nigeria is wired end to end (NUBAN account
// resolution), so another Paystack market is added here with its resolution.
var paystackBankCountries = map[string]string{"NG": "nigeria"}

// stripeConnectCountries are the countries a Connect Express account can be
// opened in for a platform paying by transfer. Paystack's countries are never
// in it.
var stripeConnectCountries = map[string]bool{
	"AE": true, "AT": true, "AU": true, "BE": true, "BG": true, "BR": true, "CA": true, "CH": true,
	"CY": true, "CZ": true, "DE": true, "DK": true, "EE": true, "ES": true, "FI": true, "FR": true,
	"GB": true, "GI": true, "GR": true, "HK": true, "HR": true, "HU": true, "ID": true, "IE": true,
	"IT": true, "JP": true, "LI": true, "LT": true, "LU": true, "LV": true, "MT": true, "MX": true,
	"MY": true, "NL": true, "NO": true, "NZ": true, "PL": true, "PT": true, "RO": true, "SE": true,
	"SG": true, "SI": true, "SK": true, "TH": true, "US": true,
}

// For is the route of an ISO 3166 alpha-2 country; an empty or unknown
// country has none.
func For(country string) Route {
	c := strings.ToUpper(strings.TrimSpace(country))
	if _, ok := paystackBankCountries[c]; ok {
		return Paystack
	}
	if stripeConnectCountries[c] {
		return Stripe
	}
	return None
}

// PaystackBankSlug is the name Paystack's bank list takes for a country it
// pays out to.
func PaystackBankSlug(country string) (string, bool) {
	slug, ok := paystackBankCountries[strings.ToUpper(strings.TrimSpace(country))]
	return slug, ok
}

// StripeCountries lists the Connect countries, for a check that none of them
// is also a Paystack country.
func StripeCountries() []string {
	out := make([]string, 0, len(stripeConnectCountries))
	for c := range stripeConnectCountries {
		out = append(out, c)
	}
	return out
}
