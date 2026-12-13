package model

import "time"

// ClientShare is a client's consent to let one designer read their newest
// saved measurements (R5). Status is pending (asked, not yet agreed), active,
// revoked (the client or the designer ended it) or declined.
type ClientShare struct {
	ID          string     `json:"id"`
	Status      string     `json:"status"`
	RequestedBy string     `json:"requested_by"`
	Username    string     `json:"username"`
	DisplayName string     `json:"display_name"`
	AvatarURL   *string    `json:"avatar_url"`
	ConsentedAt *time.Time `json:"consented_at"`
	RevokedAt   *time.Time `json:"revoked_at"`
}

// Client is one entry of a designer's client book (R21).
type Client struct {
	ID       string  `json:"id"`
	Name     string  `json:"name"`
	Contact  string  `json:"contact"`
	Notes    string  `json:"notes"`
	Template *string `json:"template"`
	// Origin is manual (the designer made the entry) or shared (the client
	// shared their Apparule measurements and the entry came from that).
	Origin string `json:"origin"`
	// Share is the link to the client's own Apparule account, nil when none.
	Share *ClientShare `json:"share"`
	// MeasuredAt is the newest measurement session, the designer's own or the
	// client's shared one; nil before any.
	MeasuredAt   *time.Time `json:"measured_at"`
	SessionCount int        `json:"session_count"`
	OrderCount   int        `json:"order_count"`
	CreatedAt    time.Time  `json:"created_at"`
	UpdatedAt    time.Time  `json:"updated_at"`
}

// ClientSession is a measurement session of a client book entry. Source is
// tailor (taken or typed by the designer) or shared (the client's own).
type ClientSession struct {
	ID            string        `json:"id"`
	Source        string        `json:"source"`
	Method        string        `json:"method"`
	Status        string        `json:"status"`
	InputHeightCM *float64      `json:"input_height_cm"`
	InputWeightKG *float64      `json:"input_weight_kg"`
	WeightMissing bool          `json:"weight_missing"`
	Measurements  []Measurement `json:"measurements"`
	CreatedAt     time.Time     `json:"created_at"`
}

// ClientOrder is an order the client placed with the designer.
type ClientOrder struct {
	ID          string    `json:"id"`
	OrderNumber string    `json:"order_number"`
	Caption     string    `json:"caption"`
	Status      string    `json:"status"`
	QuoteCents  *int64    `json:"quote_cents"`
	Currency    string    `json:"currency"`
	CreatedAt   time.Time `json:"created_at"`
}

// ClientDetail is a client book entry with its newest measurements, its
// history and its orders with the designer.
type ClientDetail struct {
	Client
	Latest   []Measurement   `json:"latest"`
	Sessions []ClientSession `json:"sessions"`
	Orders   []ClientOrder   `json:"orders"`
}

// MeasurementShare is what a client sees of a share: the designer it names
// and its state.
type MeasurementShare struct {
	ID          string     `json:"id"`
	Status      string     `json:"status"`
	RequestedBy string     `json:"requested_by"`
	Username    string     `json:"username"`
	DisplayName string     `json:"display_name"`
	AvatarURL   *string    `json:"avatar_url"`
	ConsentedAt *time.Time `json:"consented_at"`
	RevokedAt   *time.Time `json:"revoked_at"`
	CreatedAt   time.Time  `json:"created_at"`
}
