package model

import "time"

// EventTicketing is the ticket summary an event carries; null when it sells none.
type EventTicketing struct {
	FromMinor int64  `json:"from_minor"`
	Currency  string `json:"currency"`
	SoldOut   bool   `json:"sold_out"`
	HasTiers  bool   `json:"has_tiers"`
}

// EventMyInvite is the invite the reading designer holds for the event.
type EventMyInvite struct {
	ID    string `json:"id"`
	State string `json:"state"`
}

type TicketTier struct {
	ID         string `json:"id"`
	EventID    string `json:"event_id"`
	Name       string `json:"name"`
	PriceMinor int64  `json:"price_minor"`
	Currency   string `json:"currency"`
	Quantity   int    `json:"quantity"`
	Sold       int    `json:"sold"`
	Remaining  int    `json:"remaining"`
}

type TicketOrder struct {
	ID          string      `json:"id"`
	Status      string      `json:"status"`
	Quantity    int         `json:"quantity"`
	AmountMinor int64       `json:"amount_minor"`
	Currency    string      `json:"currency"`
	Reference   string      `json:"reference"`
	Tier        *TicketTier `json:"tier,omitempty"`
	EventID     string      `json:"event_id"`
	CreatedAt   time.Time   `json:"created_at"`
	PaidAt      *time.Time  `json:"paid_at"`
}

type TicketCheckout struct {
	Provider string  `json:"provider"`
	URL      *string `json:"url"`
}

// TicketCheckoutResult is the answer of POST /events/{id}/tickets/checkout.
type TicketCheckoutResult struct {
	Order    TicketOrder    `json:"order"`
	Checkout TicketCheckout `json:"checkout"`
	Tickets  []TicketCode   `json:"tickets"`
}

type TicketCode struct {
	ID   string `json:"id"`
	Code string `json:"code"`
}

// TicketVerified is the answer of POST /ticket-orders/{id}/verify-payment.
type TicketVerified struct {
	Order   TicketOrder  `json:"order"`
	Tickets []TicketCode `json:"tickets"`
}

type EventSummary struct {
	ID       string    `json:"id"`
	Title    string    `json:"title"`
	StartsAt time.Time `json:"starts_at"`
	// EndsAt lets a list say an event that has started and not ended is on now.
	EndsAt   time.Time  `json:"ends_at"`
	CoverURL *string    `json:"cover_url"`
	Host     *PersonRef `json:"host,omitempty"`
	CoverKey *string    `json:"-"`
}

// MyTicket is a row of GET /me/tickets.
type MyTicket struct {
	Ticket    TicketCode   `json:"ticket"`
	Order     TicketOrder  `json:"order"`
	Event     EventSummary `json:"event"`
	CreatedAt time.Time    `json:"created_at"`
}

type TierSales struct {
	Tier       TicketTier `json:"tier"`
	Sold       int        `json:"sold"`
	GrossMinor int64      `json:"gross_minor"`
}

type EventSales struct {
	Sold       int         `json:"sold"`
	GrossMinor int64       `json:"gross_minor"`
	Currency   string      `json:"currency"`
	ByTier     []TierSales `json:"by_tier"`
}

type EventInvite struct {
	ID          string     `json:"id"`
	EventID     string     `json:"event_id"`
	State       string     `json:"state"`
	Message     string     `json:"message"`
	Invitee     PersonRef  `json:"invitee"`
	InvitedBy   string     `json:"invited_by"`
	CreatedAt   time.Time  `json:"created_at"`
	RespondedAt *time.Time `json:"responded_at"`
}

// MyEventInvite is a row of GET /me/event-invites.
type MyEventInvite struct {
	ID        string       `json:"id"`
	State     string       `json:"state"`
	Message   string       `json:"message"`
	Event     EventSummary `json:"event"`
	CreatedAt time.Time    `json:"created_at"`
}

type ModelSizes struct {
	BustCm  *int   `json:"bust_cm,omitempty"`
	WaistCm *int   `json:"waist_cm,omitempty"`
	HipCm   *int   `json:"hip_cm,omitempty"`
	ShoeEU  *int   `json:"shoe_eu,omitempty"`
	Dress   string `json:"dress,omitempty"`
}

type PortfolioItem struct {
	ID         string    `json:"id"`
	Kind       string    `json:"kind"`
	Title      string    `json:"title"`
	OccurredOn string    `json:"occurred_on"`
	EventID    *string   `json:"event_id"`
	MediaID    *string   `json:"media_id"`
	MediaURL   *string   `json:"media_url"`
	CreatedAt  time.Time `json:"created_at"`
	MediaKey   *string   `json:"-"`
}

// ModelProfile is the portfolio of GET /models/{username} and /me/model-profile.
type ModelProfile struct {
	Person           PersonRef       `json:"person"`
	Headline         string          `json:"headline"`
	Bio              string          `json:"bio"`
	HeightCm         *int            `json:"height_cm"`
	Sizes            ModelSizes      `json:"sizes"`
	City             string          `json:"city"`
	Bookable         bool            `json:"bookable"`
	RateNote         string          `json:"rate_note"`
	WalksCount       int             `json:"walks_count"`
	ShootsCount      int             `json:"shoots_count"`
	Portfolio        []PortfolioItem `json:"portfolio"`
	TaggedPostsCount int             `json:"tagged_posts_count"`
	MyBookingOpen    bool            `json:"my_booking_open"`
	UpdatedAt        time.Time       `json:"updated_at"`
}

// ModelCard is a row of GET /models.
type ModelCard struct {
	Person      PersonRef `json:"person"`
	Headline    string    `json:"headline"`
	HeightCm    *int      `json:"height_cm"`
	City        string    `json:"city"`
	Bookable    bool      `json:"bookable"`
	WalksCount  int       `json:"walks_count"`
	ShootsCount int       `json:"shoots_count"`
}

type Booking struct {
	ID             string        `json:"id"`
	State          string        `json:"state"`
	StartsOn       string        `json:"starts_on"`
	EndsOn         string        `json:"ends_on"`
	Note           string        `json:"note"`
	RateOfferMinor *int64        `json:"rate_offer_minor"`
	Currency       *string       `json:"currency"`
	Model          PersonRef     `json:"model"`
	Requester      PersonRef     `json:"requester"`
	Event          *EventSummary `json:"event"`
	CreatedAt      time.Time     `json:"created_at"`
	RespondedAt    *time.Time    `json:"responded_at"`
}
