package model

import "time"

// The ads domain's JSON shapes (docs/api/openapi.yaml: AdCampaign and the
// schemas beside it). Every amount is minor units in the campaign's own
// currency (C37).

type AdRegion struct {
	Country string `json:"country"`
	State   string `json:"state,omitempty"`
	City    string `json:"city,omitempty"`
}

// AdAudience is a rule, never a list of people (D78).
type AdAudience struct {
	Kind      string     `json:"kind"`
	Regions   []AdRegion `json:"regions,omitempty"`
	StyleTags []string   `json:"style_tags,omitempty"`
}

type AdCreative struct {
	Kind            string  `json:"kind"`
	PostID          *string `json:"post_id,omitempty"`
	MediaID         *string `json:"media_id,omitempty"`
	MediaURL        *string `json:"media_url,omitempty"`
	Headline        *string `json:"headline,omitempty"`
	CTA             *string `json:"cta,omitempty"`
	ReviewState     string  `json:"review_state,omitempty"`
	RejectionReason *string `json:"rejection_reason,omitempty"`
}

type AdCPM struct {
	Feed  *int64 `json:"feed,omitempty"`
	Story *int64 `json:"story,omitempty"`
}

// AdVat is the VAT added on top of a budget (C67): the rate in basis points,
// the amount in the campaign's currency and the reason it reads on a receipt.
type AdVat struct {
	RateBps     int    `json:"rate_bps"`
	AmountMinor int64  `json:"amount_minor"`
	Reason      string `json:"reason"`
}

type AdCampaign struct {
	ID                 string     `json:"id"`
	Name               string     `json:"name"`
	Status             string     `json:"status"`
	PausedReason       *string    `json:"paused_reason,omitempty"`
	Placements         []string   `json:"placements"`
	Audience           AdAudience `json:"audience"`
	Creative           AdCreative `json:"creative"`
	Currency           string     `json:"currency"`
	BudgetMinor        int64      `json:"budget_minor"`
	SpentMinor         int64      `json:"spent_minor"`
	RemainingMinor     int64      `json:"remaining_minor"`
	PendingBudgetMinor *int64     `json:"pending_budget_minor,omitempty"`
	DailyCapMinor      *int64     `json:"daily_cap_minor"`
	FrequencyCap       int        `json:"frequency_cap_per_day"`
	CPMMinor           *AdCPM     `json:"cpm_minor,omitempty"`
	StartsAt           time.Time  `json:"starts_at"`
	EndsAt             time.Time  `json:"ends_at"`
	Paid               bool       `json:"paid"`
	CreatedAt          time.Time  `json:"created_at"`
	VAT                *AdVat     `json:"vat,omitempty"`
	TotalMinor         int64      `json:"total_minor"`
	// PaidVia is how the budget was first paid: paystack, stripe or apple_iap.
	PaidVia *string `json:"paid_via,omitempty"`

	// Not serialised: what the service needs after the read.
	AccountID  string `json:"-"`
	DesignerID string `json:"-"`
	VatRateBps int    `json:"-"`
	VatReason  string `json:"-"`
}

// AdCheckoutBody is the checkout of a charge. AmountMinor is what the provider
// takes: the budget plus VAT (C67); URL is the provider's hosted page.
type AdCheckoutBody struct {
	Provider    string `json:"provider"`
	Reference   string `json:"reference"`
	AmountMinor int64  `json:"amount_minor"`
	BudgetMinor int64  `json:"budget_minor"`
	VAT         *AdVat `json:"vat,omitempty"`
	Currency    string `json:"currency"`
	Email       string `json:"email,omitempty"`
	PublicKey   string `json:"public_key,omitempty"`
	URL         string `json:"url,omitempty"`
	// CreditMinor is the part of the budget promotion credit pays (R112);
	// BudgetMinor is the whole budget and AmountMinor only the cash, none
	// for a checkout the credit pays in full (provider promo_credit).
	CreditMinor int64 `json:"credit_minor"`
	// ProductID and AppAccountToken are set on an apple_iap checkout: the
	// consumable to buy and the id the purchase carries so Apple's signed
	// transaction names this charge.
	ProductID       string `json:"product_id,omitempty"`
	AppAccountToken string `json:"app_account_token,omitempty"`
}

type AdCheckout struct {
	Campaign *AdCampaign    `json:"campaign"`
	Checkout AdCheckoutBody `json:"checkout"`
}

type AdRatePlacement struct {
	Placement      string `json:"placement"`
	CPMMinor       int64  `json:"cpm_minor"`
	MinBudgetMinor int64  `json:"min_budget_minor"`
}

type AdSupportedCurrency struct {
	Currency  string `json:"currency"`
	Provider  string `json:"provider"`
	Available bool   `json:"available"`
}

type AdRateCard struct {
	Currency            string                `json:"currency"`
	SupportedCurrencies []AdSupportedCurrency `json:"supported_currencies"`
	Placements          []AdRatePlacement     `json:"placements"`
	MinBudgetMinor      int64                 `json:"min_budget_minor"`
}

type AdRange struct {
	Low  int64 `json:"low"`
	High int64 `json:"high"`
}

// AdReach is a range, or {under: 1000} for an audience too small to name (D78).
type AdReach struct {
	Low   *int64 `json:"low,omitempty"`
	High  *int64 `json:"high,omitempty"`
	Under *int64 `json:"under,omitempty"`
}

// AdAudienceSize is how many people an audience rule reaches: a figure
// rounded to the nearest 100, or "under" 1,000 and no number (D78).
type AdAudienceSize struct {
	About *int64 `json:"about,omitempty"`
	Under *int64 `json:"under,omitempty"`
}

type AdEstimate struct {
	Impressions AdRange `json:"impressions"`
	Reach       AdReach `json:"reach"`
	CPMMinor    AdCPM   `json:"cpm_minor"`
	VAT         AdVat   `json:"vat"`
	TotalMinor  int64   `json:"total_minor"`
}

type AdReportTotals struct {
	Impressions  int64   `json:"impressions"`
	Reach        int64   `json:"reach"`
	Clicks       int64   `json:"clicks"`
	Saves        int64   `json:"saves"`
	CTR          float64 `json:"ctr"`
	SpendMinor   int64   `json:"spend_minor"`
	Remaining    int64   `json:"remaining_minor"`
	AvgFrequency float64 `json:"avg_frequency"`
	Currency     string  `json:"currency"`
}

type AdReportRow struct {
	Day         *string `json:"day,omitempty"`
	Placement   *string `json:"placement,omitempty"`
	Impressions int64   `json:"impressions"`
	Reach       int64   `json:"reach"`
	Clicks      int64   `json:"clicks"`
	SpendMinor  int64   `json:"spend_minor"`
}

type AdReport struct {
	CampaignID string         `json:"campaign_id"`
	From       string         `json:"from"`
	To         string         `json:"to"`
	Totals     AdReportTotals `json:"totals"`
	Rows       []AdReportRow  `json:"rows"`
}

type AdReceipt struct {
	ID                string    `json:"id"`
	Number            string    `json:"number"`
	CampaignID        string    `json:"campaign_id"`
	AmountMinor       int64     `json:"amount_minor"`
	Currency          string    `json:"currency"`
	Provider          string    `json:"provider,omitempty"`
	ProviderReference string    `json:"provider_reference,omitempty"`
	IssuedAt          time.Time `json:"issued_at"`
	PDFURL            *string   `json:"pdf_url,omitempty"`
	VAT               AdVat     `json:"vat"`
	CampaignName      string    `json:"campaign_name"`
	// CreditMinor is the part of the budget promotion credit paid: with a cash
	// payment, beside AmountMinor (plus VAT); with provider promo_credit, all of
	// AmountMinor.
	CreditMinor int64 `json:"credit_minor"`
}

// AdCreditBalance is one currency of an account's promotion credit.
type AdCreditBalance struct {
	Currency     string `json:"currency"`
	BalanceMinor int64  `json:"balance_minor"`
}

// AdPreference is what a viewer lets ads use to pick them.
type AdPreference struct {
	UseFollows  bool `json:"use_follows"`
	UseLocation bool `json:"use_location"`
}

type AdWhy struct {
	Reasons []string `json:"reasons"`
}

// AdIAPProduct is one consumable promotion product an iOS build offers.
type AdIAPProduct struct {
	Tier        int    `json:"tier"`
	ProductID   string `json:"product_id"`
	BudgetMinor int64  `json:"budget_minor"`
}

// AdIAPProducts is GET /ads/iap/products.
type AdIAPProducts struct {
	Currency  string         `json:"currency"`
	Available bool           `json:"available"`
	Products  []AdIAPProduct `json:"products"`
}

// AdCredit is the promotion credit an account can spend (R112): unspent budget
// of a campaign paid with the App Store, per currency, net of what pending
// payments already count on.
type AdCredit struct {
	Balances []AdCreditBalance `json:"balances"`
	// Debts is what the account owes after Apple took back credit it had spent
	// (balance_minor is the amount owed); promotion purchases wait until it is paid.
	Debts []AdCreditBalance `json:"debts"`
}
