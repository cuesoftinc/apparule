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

// stripeRecipientCountries are the countries a Connect Express account with
// the transfers capability can be opened in under Stripe's recipient service
// agreement, for a platform in the United States (Stripe's docs endpoint
// get-requirement-selections-for-platform-country, 9 Dec 2026). Nigeria is
// left out: Paystack pays it.
var stripeRecipientCountries = map[string]bool{
	"AE": true, "AG": true, "AL": true, "AM": true, "AO": true, "AR": true, "AT": true, "AU": true,
	"AZ": true, "BA": true, "BD": true, "BE": true, "BG": true, "BH": true, "BJ": true, "BN": true,
	"BO": true, "BS": true, "BT": true, "BW": true, "CA": true, "CH": true, "CI": true, "CL": true,
	"CO": true, "CR": true, "CY": true, "CZ": true, "DE": true, "DK": true, "DO": true, "DZ": true,
	"EC": true, "EE": true, "EG": true, "ES": true, "ET": true, "FI": true, "FR": true, "GA": true,
	"GB": true, "GH": true, "GM": true, "GR": true, "GT": true, "GY": true, "HK": true, "HR": true,
	"HU": true, "ID": true, "IE": true, "IL": true, "IN": true, "IS": true, "IT": true, "JM": true,
	"JO": true, "JP": true, "KE": true, "KH": true, "KR": true, "KW": true, "KZ": true, "LA": true,
	"LC": true, "LI": true, "LK": true, "LT": true, "LU": true, "LV": true, "MA": true, "MC": true,
	"MD": true, "MG": true, "MK": true, "MN": true, "MO": true, "MT": true, "MU": true, "MX": true,
	"MY": true, "MZ": true, "NA": true, "NE": true, "NL": true, "NO": true, "NZ": true, "OM": true,
	"PA": true, "PE": true, "PH": true, "PK": true, "PL": true, "PT": true, "PY": true, "QA": true,
	"RO": true, "RS": true, "RW": true, "SA": true, "SE": true, "SG": true, "SI": true, "SK": true,
	"SM": true, "SN": true, "SV": true, "TH": true, "TN": true, "TR": true, "TT": true, "TW": true,
	"TZ": true, "UY": true, "UZ": true, "VN": true, "ZA": true,
}

// stripeFullOnlyCountries take Express accounts only under the full service
// agreement: the platform's own country and Gibraltar.
var stripeFullOnlyCountries = map[string]bool{"GI": true, "US": true}

// For is the route of an ISO 3166 alpha-2 country; an empty or unknown
// country has none.
func For(country string) Route {
	c := strings.ToUpper(strings.TrimSpace(country))
	if _, ok := paystackBankCountries[c]; ok {
		return Paystack
	}
	if stripeRecipientCountries[c] || stripeFullOnlyCountries[c] {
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
	out := make([]string, 0, len(stripeRecipientCountries)+len(stripeFullOnlyCountries))
	for c := range stripeRecipientCountries {
		out = append(out, c)
	}
	for c := range stripeFullOnlyCountries {
		out = append(out, c)
	}
	return out
}

// RecipientAgreement reports whether a Connect account in the country can be
// opened under the recipient service agreement.
func RecipientAgreement(country string) bool {
	return stripeRecipientCountries[strings.ToUpper(strings.TrimSpace(country))]
}
