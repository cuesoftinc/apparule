package model

import "time"

// Verification is the state of a press or buyer account's check by staff.
type Verification struct {
	Status       string     `json:"status"`
	Badge        bool       `json:"badge"`
	EvidenceURL  string     `json:"evidence_url,omitempty"`
	EvidenceNote string     `json:"evidence_note,omitempty"`
	DecisionNote string     `json:"decision_note,omitempty"`
	RequestedAt  *time.Time `json:"requested_at"`
	DecidedAt    *time.Time `json:"decided_at"`
}

// PressProfile is a journalist's outlet and badge.
type PressProfile struct {
	Person       PersonRef    `json:"person"`
	Outlet       string       `json:"outlet"`
	OutletURL    string       `json:"outlet_url"`
	JobTitle     string       `json:"job_title"`
	Country      string       `json:"country"`
	Bio          string       `json:"bio"`
	Verification Verification `json:"verification"`
}

// BuyerProfile is a retail buyer's or boutique's store details.
type BuyerProfile struct {
	Person       PersonRef    `json:"person"`
	StoreName    string       `json:"store_name"`
	StoreType    string       `json:"store_type"`
	City         string       `json:"city"`
	Country      string       `json:"country"`
	Website      string       `json:"website"`
	About        string       `json:"about"`
	Verification Verification `json:"verification"`
}

// VerificationDetail is what staff read beside the evidence: the outlet or the store.
type VerificationDetail struct {
	URL     string `json:"url"`
	Role    string `json:"role"`
	City    string `json:"city"`
	Country string `json:"country"`
	About   string `json:"about"`
}

// VerificationItem is a row of the staff queue.
type VerificationItem struct {
	Kind         string             `json:"kind"`
	Person       PersonRef          `json:"person"`
	Name         string             `json:"name"`
	Detail       VerificationDetail `json:"detail"`
	Verification Verification       `json:"verification"`
}

// Accreditation is a press request for an event; the pass exists once it is approved.
type Accreditation struct {
	ID           string        `json:"id"`
	EventID      string        `json:"event_id"`
	State        string        `json:"state"`
	Note         string        `json:"note"`
	DecisionNote string        `json:"decision_note"`
	PassCode     *string       `json:"pass_code"`
	CreatedAt    time.Time     `json:"created_at"`
	DecidedAt    *time.Time    `json:"decided_at"`
	Press        *PressProfile `json:"press,omitempty"`
	Event        *EventBrief   `json:"event,omitempty"`
}

// EventBrief is the event a pass is for.
type EventBrief struct {
	ID       string      `json:"id"`
	Title    string      `json:"title"`
	StartsAt time.Time   `json:"starts_at"`
	EndsAt   time.Time   `json:"ends_at"`
	Venue    *EventVenue `json:"venue,omitempty"`
	CoverKey *string     `json:"-"`
	CoverURL *string     `json:"cover_url"`
}

// PressKit is what a designer or an event offers journalists.
type PressKit struct {
	ID          string          `json:"id"`
	Published   bool            `json:"published"`
	Bio         string          `json:"bio"`
	Contact     *PressContact   `json:"contact"`
	ContactHeld bool            `json:"contact_held"`
	Images      []PressKitImage `json:"images"`
	Lookbook    []PressKitImage `json:"lookbook"`
	// Downloadable is true for the kit's owner, staff and verified press: they may fetch the originals.
	Downloadable bool       `json:"downloadable"`
	CanEdit      bool       `json:"can_edit"`
	UpdatedAt    *time.Time `json:"updated_at"`
}

type PressContact struct {
	Name  string `json:"name"`
	Email string `json:"email"`
	Phone string `json:"phone"`
}

type PressKitImage struct {
	ID       string  `json:"id"`
	Caption  string  `json:"caption"`
	URL      *string `json:"url"`
	MediaKey *string `json:"-"`
}

// PressKitFile is one original-resolution file of a kit, signed for a short while.
type PressKitFile struct {
	ID        string    `json:"id"`
	Kind      string    `json:"kind"`
	Caption   string    `json:"caption"`
	Filename  string    `json:"filename"`
	URL       string    `json:"url"`
	ExpiresAt time.Time `json:"expires_at"`
}

// PressKitDownloads is the bundle list of a kit: the designer or event bio and every file.
type PressKitDownloads struct {
	KitID     string         `json:"kit_id"`
	Bio       string         `json:"bio"`
	ExpiresAt time.Time      `json:"expires_at"`
	Files     []PressKitFile `json:"files"`
}

// WholesaleTerms is what a designer offers buyers.
type WholesaleTerms struct {
	Enabled       bool       `json:"enabled"`
	MinOrderUnits int        `json:"min_order_units"`
	MinOrderMinor *int64     `json:"min_order_minor"`
	Currency      *string    `json:"currency"`
	LeadTimeDays  int        `json:"lead_time_days"`
	Terms         string     `json:"terms"`
	UpdatedAt     *time.Time `json:"updated_at"`
}

// WholesaleLook is a look offered wholesale; the price is held back from an unverified buyer.
type WholesaleLook struct {
	PostID     string  `json:"post_id"`
	Caption    string  `json:"caption"`
	ImageURL   *string `json:"image_url"`
	ImageKey   *string `json:"-"`
	PriceMinor *int64  `json:"price_minor"`
	Currency   string  `json:"currency"`
	MinUnits   int     `json:"min_units"`
	Visible    bool    `json:"visible"`
}

// WholesaleCollection is the buyer's view of a designer's collection.
type WholesaleCollection struct {
	Designer     PersonRef       `json:"designer"`
	Terms        WholesaleTerms  `json:"terms"`
	Looks        []WholesaleLook `json:"looks"`
	PricesLocked bool            `json:"prices_locked"`
}

// WholesaleQuote is the designer's priced answer inside a thread.
type WholesaleQuote struct {
	MinUnits       int    `json:"min_units"`
	UnitPriceMinor int64  `json:"unit_price_minor"`
	Currency       string `json:"currency"`
	LeadTimeDays   int    `json:"lead_time_days"`
}

type WholesaleMessage struct {
	ID        string          `json:"id"`
	SenderID  string          `json:"sender_id"`
	Body      string          `json:"body"`
	Quote     *WholesaleQuote `json:"quote"`
	PostIDs   []string        `json:"post_ids"`
	CreatedAt time.Time       `json:"created_at"`
}

type WholesaleInquiry struct {
	ID            string             `json:"id"`
	Subject       string             `json:"subject"`
	State         string             `json:"state"`
	As            string             `json:"as"`
	Buyer         PersonRef          `json:"buyer"`
	BuyerStatus   string             `json:"buyer_status"`
	StoreName     string             `json:"store_name"`
	Designer      PersonRef          `json:"designer"`
	CreatedAt     time.Time          `json:"created_at"`
	LastMessageAt time.Time          `json:"last_message_at"`
	LastMessage   string             `json:"last_message"`
	Messages      []WholesaleMessage `json:"messages,omitempty"`
}
