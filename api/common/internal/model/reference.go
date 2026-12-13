package model

import "time"

// ── Reference data: countries, exchange rates and payout banks ──────────

// Country is one ISO 3166 country with its name and the currency it uses
// (ISO 4217; empty where CLDR names none).
type Country struct {
	Code     string `json:"code"`
	Name     string `json:"name"`
	Currency string `json:"currency"`
}

// FxRate is the price of one whole unit of Currency in the base currency.
type FxRate struct {
	Currency string    `json:"currency"`
	PerUnit  float64   `json:"per_unit"`
	AsOf     time.Time `json:"as_of"`
}

// FxRates is GET /fx-rates: indicative rates until the daily exchange rate
// lands (C37), the same rates the ads rate card is derived from.
type FxRates struct {
	Base  string   `json:"base"`
	Rates []FxRate `json:"rates"`
}

// Bank is one bank the payment provider pays out to in a country.
type Bank struct {
	Code    string `json:"code"`
	Name    string `json:"name"`
	Country string `json:"country"`
}

// PayoutBanks is GET /designer/banks: the designer's own country (ISO 3166,
// "" when the profile names none), whether a payout account can be added
// there today, and the provider's banks when it can.
type PayoutBanks struct {
	Country   string `json:"country"`
	Available bool   `json:"available"`
	// Route is how a designer in Country is paid: paystack, stripe or none.
	// Banks are listed only for paystack.
	Route string `json:"route"`
	Items []Bank `json:"items"`
}
