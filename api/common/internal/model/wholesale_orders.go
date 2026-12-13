package model

import "time"

// WholesaleOrderLine is one size of one look in an order; the price is the designer's at the moment of the request.
type WholesaleOrderLine struct {
	ID                     string  `json:"id"`
	PostID                 string  `json:"post_id"`
	Caption                string  `json:"caption"`
	ImageURL               *string `json:"image_url"`
	SizeLabel              string  `json:"size_label"`
	Quantity               int     `json:"quantity"`
	UnitPriceMinor         int64   `json:"unit_price_minor"`
	AcceptedUnitPriceMinor *int64  `json:"accepted_unit_price_minor"`

	ImageKey *string `json:"-"`
}

// WholesaleOrder is a buyer's bulk or multi-size order; nothing is paid through it.
type WholesaleOrder struct {
	ID           string               `json:"id"`
	State        string               `json:"state"`
	As           string               `json:"as"`
	Buyer        PersonRef            `json:"buyer"`
	StoreName    string               `json:"store_name"`
	Designer     PersonRef            `json:"designer"`
	InquiryID    *string              `json:"inquiry_id"`
	Currency     string               `json:"currency"`
	Note         string               `json:"note"`
	DecisionNote string               `json:"decision_note"`
	LeadTimeDays *int                 `json:"lead_time_days"`
	TotalUnits   int                  `json:"total_units"`
	TotalMinor   int64                `json:"total_minor"`
	Lines        []WholesaleOrderLine `json:"lines"`
	CreatedAt    time.Time            `json:"created_at"`
	DecidedAt    *time.Time           `json:"decided_at"`
	FulfilledAt  *time.Time           `json:"fulfilled_at"`
	CancelledAt  *time.Time           `json:"cancelled_at"`
}

// SampleRequest is a buyer's ask for one sample of a look in one size.
type SampleRequest struct {
	ID           string     `json:"id"`
	State        string     `json:"state"`
	As           string     `json:"as"`
	Buyer        PersonRef  `json:"buyer"`
	StoreName    string     `json:"store_name"`
	Designer     PersonRef  `json:"designer"`
	PostID       string     `json:"post_id"`
	Caption      string     `json:"caption"`
	ImageURL     *string    `json:"image_url"`
	SizeLabel    string     `json:"size_label"`
	Note         string     `json:"note"`
	DecisionNote string     `json:"decision_note"`
	CreatedAt    time.Time  `json:"created_at"`
	DecidedAt    *time.Time `json:"decided_at"`
	ShippedAt    *time.Time `json:"shipped_at"`

	ImageKey *string `json:"-"`
}
