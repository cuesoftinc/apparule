// State is on a payout the provider has not finished: "sent" when Paystack accepted the transfer and it lands the
// next working day (it is in the balance), "pending" when it is held for an OTP and not sent, and "failed" when the
// transfer is dead and no money left (neither is in the balance).
// Omitted on every other entry.
// Package model holds the JSON shapes of the HTTP API. They mirror the web
// models (web/src/models/entities), which with the mock server are the
// contract this service implements (system-design.md §7.3).
package model

import (
	"encoding/json"
	"github.com/cuesoftinc/apparule/api/common/internal/shipping"
	"regexp"
	"strings"
	"time"
)

// ── Accounts ────────────────────────────────────────────────────────────

type Location struct {
	City    string `json:"city"`
	State   string `json:"state"`
	Country string `json:"country"`
}

type Consent struct {
	Document string `json:"document"`
	Version  string `json:"version"`
	// Granted is false for a withdrawal; only model_training is ever withdrawn.
	Granted    bool      `json:"granted"`
	AcceptedAt time.Time `json:"accepted_at"`
}

// NotificationPrefs are the Settings notification switches of both clients:
// the phone's set and the web's (likes through ads_and_offers). A key missing
// from the stored row reads as its default, so an older row keeps what it had.
type NotificationPrefs struct {
	Quotes             bool `json:"quotes"`
	OrderStatus        bool `json:"order_status"`
	Social             bool `json:"social"`
	Payouts            bool `json:"payouts"`
	NewRequests        bool `json:"new_requests"`
	NewFollowers       bool `json:"new_followers"`
	FreshOutfits       bool `json:"fresh_outfits"`
	FreshnessReminders bool `json:"freshness_reminders"`
	EmailDigest        bool `json:"email_digest"`
	Likes              bool `json:"likes"`
	Comments           bool `json:"comments"`
	Messages           bool `json:"messages"`
	LiveStarted        bool `json:"live_started"`
	EventReminders     bool `json:"event_reminders"`
	AdsAndOffers       bool `json:"ads_and_offers"`
}

// DefaultNotificationPrefs is the state of an account that never opened Settings.
func DefaultNotificationPrefs() NotificationPrefs {
	return NotificationPrefs{Quotes: true, OrderStatus: true, Social: true, Payouts: true,
		NewRequests: true, NewFollowers: true, FreshOutfits: true, FreshnessReminders: true,
		Likes: true, Comments: true, Messages: true, LiveStarted: true, EventReminders: true}
}

func (p *NotificationPrefs) UnmarshalJSON(b []byte) error {
	type plain NotificationPrefs
	v := plain(DefaultNotificationPrefs())
	if err := json.Unmarshal(b, &v); err != nil {
		return err
	}
	*p = NotificationPrefs(v)
	return nil
}

// PrivacyPrefs are the Privacy switches of both clients. Model training and
// share links are opt-in: off until the person turns them on. Model training
// is read from the consent records (the latest decision wins), never stored here.
type PrivacyPrefs struct {
	NearbyRecommendations bool `json:"nearby_recommendations"`
	ModelTraining         bool `json:"model_training"`
	ShareLinks            bool `json:"share_links"`
	// AppearOnGuestLists lets the person show on the guest list of an event they go to; on until they turn it off.
	AppearOnGuestLists bool `json:"appear_on_guest_lists"`
}

func (p *PrivacyPrefs) UnmarshalJSON(b []byte) error {
	type plain PrivacyPrefs
	v := plain{NearbyRecommendations: true, AppearOnGuestLists: true}
	if err := json.Unmarshal(b, &v); err != nil {
		return err
	}
	*p = PrivacyPrefs(v)
	return nil
}

type DesignerFlags struct {
	Enabled     bool `json:"enabled"`
	KYCComplete bool `json:"kyc_complete"`
	// PayoutsAvailable is false for an account the API never pays (the store review account).
	PayoutsAvailable bool `json:"payouts_available"`
	// PausedAt is set while three escrow-timeout strikes in 90 days hold the designer's posts from new requests, until staff clear it.
	PausedAt *time.Time `json:"paused_at"`
}

// Sign-in methods an account is keyed on.
const (
	SignInGoogle = "google"
	SignInApple  = "apple"
	SignInEmail  = "email"
)

// SignInMethodFor names how the account signs in: the provider subject it
// holds, else the code-verified email.
func SignInMethodFor(googleSub string, hasAppleSub bool) string {
	switch {
	case googleSub != "":
		return SignInGoogle
	case hasAppleSub:
		return SignInApple
	default:
		return SignInEmail
	}
}

type Account struct {
	ID              string        `json:"id"`
	GoogleSub       string        `json:"google_sub"`
	Email           string        `json:"email"`
	Username        string        `json:"username"`
	DisplayName     string        `json:"display_name"`
	SignInMethod    string        `json:"sign_in_method"`
	AvatarURL       *string       `json:"avatar_url"`
	ProfileLocation *Location     `json:"profile_location"`
	Bio             string        `json:"bio"`
	DeletionState   string        `json:"deletion_state"`
	Designer        DesignerFlags `json:"designer"`
	// Roles lists the extra roles the account holds: organiser and model.
	Roles               []string          `json:"roles"`
	IsStaff             bool              `json:"is_staff"`
	MeasurementTemplate *string           `json:"measurement_template"`
	NotificationPrefs   NotificationPrefs `json:"notification_prefs"`
	PrivacyPrefs        PrivacyPrefs      `json:"privacy_prefs"`
	Consent             []Consent         `json:"consent"`
	// MessagingRestrictedUntil is null unless staff restricted messaging and the day has not come.
	MessagingRestrictedUntil *time.Time `json:"messaging_restricted_until"`
	// AgeBand is null until PUT /me/age-band; null is held to the 13_17 rules (D72).
	AgeBand *string `json:"age_band"`
	// ParentConsent is set only for a 13_17 account: whether a parent or
	// guardian approved it from the emailed link.
	ParentConsent *ParentConsent `json:"parent_consent"`
	// BodyChoice is the body the account's 3D models show: women, men or neutral (the unisex body). An account that never chose reads its measurement template's body, else neutral.
	BodyChoice string `json:"body_choice"`
	// BodyChosen is false until the account picks a body (the body step of onboarding, or Settings).
	BodyChosen bool `json:"body_chosen"`
	// BodyStepDone is true once the body step of onboarding ended: a body
	// chosen, or the step skipped, which leaves the body unchosen (BodyChosen
	// false) so the first portrait asks which body to show.
	BodyStepDone bool `json:"body_step_done"`
	// Language is the interface language the account picked (en, fr, pt, sw or ar); null until it picks one. Server text is written in it.
	Language *string `json:"language"`
	// MeasurementUnit is the length unit the account picked (cm or in); null until it picks one. Exports are written in it.
	MeasurementUnit *string   `json:"measurement_unit"`
	CreatedAt       time.Time `json:"created_at"`
}

// ParentConsent is a 13 to 17 account's approval (GET /me). State is pending
// until a parent or guardian opens the emailed link and approves or declines;
// until it is approved the account is held.
type ParentConsent struct {
	State string `json:"state"`
	// ParentEmail and SentAt are the newest request's; null when none was sent
	// (ParentEmail also once a replaced or expired address is forgotten).
	ParentEmail *string `json:"parent_email"`
	// ParentName is the name given for the parent; null with the address once it is forgotten.
	ParentName *string    `json:"parent_name"`
	SentAt     *time.Time `json:"sent_at"`
	// ExpiresAt is the newest link's expiry; Expired is true once it no longer
	// works (it ran out, or a newer link that was sent replaced it).
	ExpiresAt *time.Time `json:"expires_at"`
	Expired   bool       `json:"expired"`
	// DeclinedBy is the address of the parent or guardian who declined; once
	// set, a new link goes only to that address.
	DeclinedBy *string `json:"declined_by"`
	// AgreedVersions are the terms and privacy versions the parent's approval
	// covers; null until a parent approves.
	AgreedVersions map[string]string `json:"agreed_versions"`
}

// ── The vault ───────────────────────────────────────────────────────────

type Measurement struct {
	ID         string   `json:"id"`
	SessionID  string   `json:"session_id"`
	Name       string   `json:"name"`
	ValueCM    float64  `json:"value_cm"`
	Source     string   `json:"source"`
	Confidence *float64 `json:"confidence"`
	// LessCertain marks a photo reading its person may want to confirm (service photo_measures.go).
	LessCertain bool `json:"less_certain,omitempty"`
	// ToFloor marks a length typed as "to the floor, barefoot": a body measure, not a finished length.
	ToFloor bool `json:"to_floor,omitempty"`
	// CopyOf is the method, the measure list and the height ("method/list/height", a part empty for none) of the photo set a typed set's value only repeats; nil when it repeats none. Never served.
	CopyOf *string `json:"copy_of,omitempty"`
}

// QCFailure is a failed_qc session's verdict, with the retake copy
// (flows/vault.md §1).
type QCFailure struct {
	Code     string `json:"code"`
	Pose     string `json:"pose"`
	Message  string `json:"message"`
	Guidance string `json:"guidance"`
}

type Session struct {
	ID            string   `json:"id"`
	CustomerID    string   `json:"customer_id"`
	Method        string   `json:"method"`
	InputHeightCM *float64 `json:"input_height_cm"`
	// R38: the optional weight typed beside the height; null without one.
	InputWeightKG *float64 `json:"input_weight_kg"`
	// WeightMissing is true for a scan measured without a weight: its girths are less accurate.
	WeightMissing bool            `json:"weight_missing"`
	Status        string          `json:"status"`
	Measurements  []Measurement   `json:"measurements"`
	PipelineMeta  json.RawMessage `json:"pipeline_meta"`
	// Asynchronous capture (system-design.md §6.1).
	QC        *QCFailure        `json:"qc,omitempty"`
	Poses     map[string]string `json:"poses,omitempty"`
	ErrorCode *string           `json:"error_code,omitempty"`
	CreatedAt time.Time         `json:"created_at"`
}

// CaptureStarted answers POST /me/sessions for a capture: the session and
// the ticket for its upload to api/uploads. A retried create of a session
// that no longer waits for its photos carries no ticket.
type CaptureStarted struct {
	Session
	Upload *UploadTicket `json:"upload,omitempty"`
}

type UploadTicket struct {
	Ticket    string    `json:"ticket"`
	URL       string    `json:"url"`
	Fields    []string  `json:"fields"`
	MaxFiles  int       `json:"max_files"`
	MaxBytes  int64     `json:"max_bytes"`
	ExpiresAt time.Time `json:"expires_at"`
}

// BodyModel is the caller's 3D body: status is ready (model_url is a signed
// .glb, key names the build), building (the glb is being fitted; ask again),
// failed (reason says why; asking again after a short while starts a new
// build) or no_measurements. sex is the template the body
// is built for (women, men, or neutral when none is set) and look is the hair
// and skin it wears.
type BodyModel struct {
	Status     string     `json:"status"`
	ModelURL   string     `json:"model_url,omitempty"`
	Key        string     `json:"key,omitempty"`
	SessionID  string     `json:"session_id,omitempty"`
	MeasuredAt *time.Time `json:"measured_at,omitempty"`
	Sex        string     `json:"sex"`
	Look       BodyLook   `json:"look"`
	Reason     string     `json:"reason,omitempty"`
}

// BodyLook is what the 3D body wears: hair is a style id, hair_colour a hair
// colour (a fabric colour for a hijab or head wrap) and skin_tone one of
// eight tones; skin_tone_chosen is false until the customer picks a tone, and
// skin_tone_source says where the tone comes from: chosen by the customer,
// read from their front photo, or the default.
type BodyLook struct {
	Hair           string `json:"hair"`
	HairColour     string `json:"hair_colour"`
	SkinTone       string `json:"skin_tone"`
	SkinToneChosen bool   `json:"skin_tone_chosen"`
	SkinToneSource string `json:"skin_tone_source"`
}

// BodyLookInput is PUT /me/body/look: the fields sent replace the stored choices.
type BodyLookInput struct {
	Hair       *string `json:"hair"`
	HairColour *string `json:"hair_colour"`
	SkinTone   *string `json:"skin_tone"`
}

type Export struct {
	URL    string `json:"url"`
	Format string `json:"format"`
}

// ── Media ───────────────────────────────────────────────────────────────

type MediaBatch struct {
	ID         string           `json:"id"`
	Kind       string           `json:"kind"`
	Status     string           `json:"status"`
	Items      []MediaItem      `json:"items"`
	Upload     *UploadTicket    `json:"upload,omitempty"`
	Moderation *BatchModeration `json:"moderation,omitempty"`
}

// BatchModeration is the upload gate's last word on a batch that was refused:
// the message the person saw and where an appeal stands.
type BatchModeration struct {
	Outcome string  `json:"outcome"`
	Message *string `json:"message"`
	// Appeal is available, in_review, approved, dismissed or expired; null when
	// the refusal can't be appealed.
	Appeal    *string `json:"appeal"`
	CanAppeal bool    `json:"can_appeal"`
}

// Appeal answers POST /media/appeals.
type Appeal struct {
	BatchID string `json:"batch_id"`
	Status  string `json:"status"`
	Message string `json:"message"`
}

type MediaItem struct {
	ID     string `json:"id"`
	URL    string `json:"url"`
	Width  int    `json:"width"`
	Height int    `json:"height"`
}

// ── Social ──────────────────────────────────────────────────────────────

type PostDesigner struct {
	ID          string  `json:"id"`
	Username    string  `json:"username"`
	DisplayName string  `json:"display_name"`
	AvatarURL   *string `json:"avatar_url"`
	Verified    bool    `json:"verified"`
}

type PostMedia struct {
	ID       string `json:"id"`
	PostID   string `json:"post_id"`
	URL      string `json:"url"`
	Position int    `json:"position"`
	AltText  string `json:"alt_text"`
	Width    int    `json:"width"`
	Height   int    `json:"height"`
	// Variants are smaller copies of the picture at URL (WebP or JPEG), narrowest
	// first; a client shows the narrowest that covers its slot and falls back to
	// URL, the full-size master, when one fails to load.
	Variants []MediaVariant `json:"variants,omitempty"`
}

// MediaVariant is one rung of a picture's ladder.
type MediaVariant struct {
	Width  int    `json:"width"`
	Height int    `json:"height"`
	URL    string `json:"url"`
}

type Post struct {
	ID             string       `json:"id"`
	Designer       PostDesigner `json:"designer"`
	Caption        string       `json:"caption"`
	StyleTags      []string     `json:"style_tags"`
	BasePriceCents *int64       `json:"base_price_cents"`
	Currency       string       `json:"currency"`
	TurnaroundDays int          `json:"turnaround_days"`
	Media          []PostMedia  `json:"media"`
	LikeCount      int          `json:"like_count"`
	CommentCount   int          `json:"comment_count"`
	SaveCount      int          `json:"save_count"`
	ShareCount     int          `json:"share_count"`
	Liked          bool         `json:"liked"`
	Saved          bool         `json:"saved"`
	// TryOnReady is true once the post's 3D garment is ready: Try On is on.
	TryOnReady bool      `json:"try_on_ready"`
	CreatedAt  time.Time `json:"created_at"`
	// GarmentLengthCM is the length the seller gave, hem to the highest point; null when not given.
	GarmentLengthCM *float64 `json:"garment_length_cm"`
	// GarmentLengthWanted is true when the garment reader saw the hem cut off by the photo and no length is given: the app asks for it.
	GarmentLengthWanted bool `json:"garment_length_wanted"`
	// FrontPhotoWanted is true when every picture of the post shows only the back of the garment, so its 3D garment (and Try On) was refused: the app asks
	// the seller for a photo of the front.
	FrontPhotoWanted bool `json:"front_photo_wanted"`
	// ModelTags are the models the designer tagged as wearing the look.
	ModelTags []PersonRef `json:"model_tags"`
}

type CommentAuthor struct {
	ID            string  `json:"id"`
	Username      string  `json:"username"`
	AvatarURL     *string `json:"avatar_url"`
	PressVerified bool    `json:"press_verified,omitempty"`
	BuyerVerified bool    `json:"buyer_verified,omitempty"`
}

type Comment struct {
	ID                 string        `json:"id"`
	PostID             string        `json:"post_id"`
	ParentID           *string       `json:"parent_id"`
	Author             CommentAuthor `json:"author"`
	Body               string        `json:"body"`
	LikeCount          int           `json:"like_count"`
	Liked              bool          `json:"liked"`
	HiddenByModeration bool          `json:"hidden_by_moderation"`
	CreatedAt          time.Time     `json:"created_at"`
}

type PayoutAccount struct {
	ProviderRef *string `json:"provider_ref"`
	// BankCode is the provider's code of the bank as submitted; BankName
	// its name in the provider's list.
	BankCode     *string `json:"bank_code"`
	BankName     *string `json:"bank_name"`
	AccountLast4 *string `json:"account_last4"`
	// none | pending | verified | lapsed
	KYCState string `json:"kyc_state"`
	// Set while pending or after a failed attempt (B8 resolution states).
	AccountName *string `json:"account_name,omitempty"`
	Reason      *string `json:"reason,omitempty"`
	// Route is how this designer is paid, by the country of the profile:
	// paystack (a bank account), stripe (a Connect account) or none.
	Route string `json:"route,omitempty"`
	// Country is the profile's country (ISO 3166 alpha-2), null when it names none.
	Country *string `json:"country,omitempty"`
	// Currency is the currency of this designer's listings, quotes, orders
	// and payouts: NGN for the paystack route, else the country's currency.
	// Absent while the profile names no country.
	Currency string `json:"currency,omitempty"`
	// Connect is the Stripe Connect status; null unless the route is stripe.
	Connect *ConnectStatus `json:"connect,omitempty"`
	// Attempt is a new bank account submitted while a verified one keeps taking requests: checking while commerce
	// checks it, refused (with its reason) when it was turned down. Null when there is none; a designer with no
	// verified account is checked in the fields above instead (kyc_state pending).
	Attempt *PayoutAttempt `json:"attempt,omitempty"`
}

// PayoutAttempt is a replacement payout account and where its check stands: checking or refused. A refused one keeps
// only its reason; the verified account above is untouched either way.
type PayoutAttempt struct {
	State        string  `json:"state"`
	BankCode     *string `json:"bank_code,omitempty"`
	BankName     *string `json:"bank_name,omitempty"`
	AccountLast4 *string `json:"account_last4,omitempty"`
	Reason       *string `json:"reason,omitempty"`
}

// ConnectStatus is a designer's Stripe Connect Express account as Stripe last
// reported it: none (not started), pending (onboarding not finished or
// Stripe still checking), needs_info (Stripe asks for more) or active.
type ConnectStatus struct {
	State string `json:"state"`
	// Due names what Stripe still needs, as Stripe names it; empty unless needs_info.
	Due []string `json:"due"`
}

// ConnectLink is a one-time Stripe-hosted onboarding page.
type ConnectLink struct {
	URL       string    `json:"url"`
	ExpiresAt time.Time `json:"expires_at"`
}

// DashboardLink is a one-time sign-in to the designer's Stripe Express dashboard.
type DashboardLink struct {
	URL string `json:"url"`
}

type DesignerProfile struct {
	ID             string        `json:"id"`
	AccountID      string        `json:"account_id"`
	Username       string        `json:"username"`
	DisplayName    string        `json:"display_name"`
	Bio            string        `json:"bio"`
	AvatarURL      *string       `json:"avatar_url"`
	PayoutAccount  PayoutAccount `json:"payout_account"`
	Verified       bool          `json:"verified"`
	Location       *Location     `json:"location"`
	FollowersCount int           `json:"followers_count"`
	FollowingCount int           `json:"following_count"`
	PostsCount     int           `json:"posts_count"`
	// Rating is the designer's average and count of reviews, on their profile.
	Rating *RatingSummary `json:"rating,omitempty"`
}

type UserSummary struct {
	Username      string  `json:"username"`
	DisplayName   string  `json:"display_name"`
	AvatarURL     *string `json:"avatar_url"`
	Verified      bool    `json:"verified"`
	IsDesigner    bool    `json:"is_designer"`
	Meta          *string `json:"meta"`
	ViewerFollows bool    `json:"viewer_follows"`
}

type ProfileAccount struct {
	// ID is the account id a signed-in reader opens a chat with; omitted for a reader who is not signed in.
	ID             string    `json:"id,omitempty"`
	Username       string    `json:"username"`
	DisplayName    string    `json:"display_name"`
	AvatarURL      *string   `json:"avatar_url"`
	Bio            string    `json:"bio"`
	Location       *Location `json:"location"`
	FollowersCount int       `json:"followers_count"`
	FollowingCount int       `json:"following_count"`
	PostsCount     int       `json:"posts_count"`
	PressVerified  bool      `json:"press_verified,omitempty"`
	BuyerVerified  bool      `json:"buyer_verified,omitempty"`
}

// PublicProfile is the designer or user form of GET /profiles/{username}.
type PublicProfile struct {
	Kind          string           `json:"kind"`
	Designer      *DesignerProfile `json:"designer,omitempty"`
	Account       *ProfileAccount  `json:"account,omitempty"`
	ViewerFollows *bool            `json:"viewer_follows,omitempty"`
	ViewerIsSelf  bool             `json:"viewer_is_self"`
}

// Page is cursor pagination (api.md §4).
type Page[T any] struct {
	Items      []T     `json:"items"`
	NextCursor *string `json:"next_cursor"`
}

// ── Orders ──────────────────────────────────────────────────────────────

type Delivery struct {
	RecipientName string  `json:"recipient_name"`
	Phone         string  `json:"phone"`
	Line1         string  `json:"line1"`
	Line2         *string `json:"line2,omitempty"`
	City          string  `json:"city"`
	State         string  `json:"state"`
	PostalCode    string  `json:"postal_code,omitempty"`
	Country       string  `json:"country"`
}

type SnapshotValue struct {
	Name    string  `json:"name"`
	ValueCM float64 `json:"value_cm"`
	// Source is the vault row the value came from: "pipeline" (read from photos) or "manual_correction" (typed). Orders placed before it was
	// recorded have none.
	Source string `json:"source,omitempty"`
	// MeasuredAt is when this value was typed or read; orders placed before it was recorded have none.
	MeasuredAt time.Time `json:"measured_at,omitzero"`
	// ToFloor marks a length typed as "to the floor, barefoot", not a finished one.
	ToFloor bool `json:"to_floor,omitempty"`
	// LessCertain marks a photo reading the tailor may want to confirm with the customer. Orders placed before it was recorded have none.
	LessCertain bool `json:"less_certain,omitempty"`
	// Method is the estimator behind a photo reading: the order records it for the whole copy. Never served per value.
	Method string `json:"-"`
}

// OrderMeasurement is the value an order takes for one measure, and the newer photo reading its buyer can pick instead of an older typed one.
type OrderMeasurement struct {
	SnapshotValue
	Photo *SnapshotValue `json:"photo,omitempty"`
}

// OrderMeasurements is what an order placed now would take from its buyer's vault, and the measures of their list with no value to send.
type OrderMeasurements struct {
	Measurements []OrderMeasurement `json:"measurements"`
	Missing      []string           `json:"missing"`
}

// SnapshotValues is an order's measurement copy; an erased copy has no method or date.
type SnapshotValues struct {
	Method       string          `json:"method,omitempty"`
	MeasuredAt   time.Time       `json:"measured_at,omitzero"`
	Measurements []SnapshotValue `json:"measurements"`
	// Missing names the measures of the buyer's list the order was placed without; absent on earlier orders.
	Missing []string `json:"missing,omitempty"`
	// ConfirmBeforeCut is set when the order is shown, never stored: it was placed on readings known to be too far out, before they were marked,
	// and isn't shipped yet.
	ConfirmBeforeCut bool `json:"confirm_before_cut,omitempty"`
}

type Snapshot struct {
	ID        string         `json:"id"`
	RequestID string         `json:"request_id"`
	Values    SnapshotValues `json:"values"`
	CreatedAt time.Time      `json:"created_at"`
}

type OrderEvent struct {
	ID        string    `json:"id"`
	RequestID string    `json:"request_id"`
	Kind      string    `json:"kind"`
	Actor     string    `json:"actor"`
	CreatedAt time.Time `json:"created_at"`
}

type Payment struct {
	ID               string `json:"id"`
	RequestID        string `json:"request_id"`
	Provider         string `json:"provider"`
	State            string `json:"state"`
	Currency         string `json:"currency"`
	AmountCents      int64  `json:"amount_cents"`
	PlatformFeeCents int64  `json:"platform_fee_cents"`
	// ShippingCents is the part of AmountCents that paid shipping; the designer's fee and payout never touch it.
	ShippingCents int64 `json:"shipping_cents"`
	// InsuranceCents is the part of ShippingCents that insured the parcel (R58).
	InsuranceCents int64 `json:"insurance_cents"`
	// RefundedCents is what has gone back to the shopper from a dispute settled in part.
	RefundedCents int64 `json:"refunded_cents"`
	// Chargeback is a card dispute with the provider: open (frozen), won or lost; empty when none.
	Chargeback string `json:"chargeback,omitempty"`
}

type Party struct {
	ID        string  `json:"id"`
	Username  string  `json:"username"`
	AvatarURL *string `json:"avatar_url"`
}

type OrderPost struct {
	ID       string `json:"id"`
	Caption  string `json:"caption"`
	ThumbURL string `json:"thumb_url"`
}

type Dispute struct {
	Reason string  `json:"reason"`
	Detail *string `json:"detail"`
}

// PausedDesigner is a designer whose posts take no new requests until staff clear the pause.
type PausedDesigner struct {
	Username    string    `json:"username"`
	DisplayName string    `json:"display_name"`
	PausedAt    time.Time `json:"paused_at"`
	Strikes     int       `json:"strikes"`
}

type Order struct {
	ID            string       `json:"id"`
	OrderNumber   string       `json:"order_number"`
	Post          OrderPost    `json:"post"`
	Customer      Party        `json:"customer"`
	Designer      Party        `json:"designer"`
	Status        string       `json:"status"`
	Notes         string       `json:"notes"`
	Fabric        string       `json:"fabric"`
	Colour        string       `json:"colour"`
	BudgetCents   *int64       `json:"budget_cents"`
	QuoteCents    *int64       `json:"quote_cents"`
	Currency      string       `json:"currency"`
	DueAt         *time.Time   `json:"due_at"`
	TargetDate    *string      `json:"target_date"`
	Tracking      *string      `json:"tracking"`
	DeclineReason *string      `json:"decline_reason"`
	Dispute       *Dispute     `json:"dispute"`
	Delivery      Delivery     `json:"delivery"`
	Snapshot      Snapshot     `json:"snapshot"`
	Events        []OrderEvent `json:"events"`
	Payment       *Payment     `json:"payment"`
	// Shipping is set once a shipping quote was asked for (R48); the carrier is off when absent.
	Shipping *Shipment `json:"shipping,omitempty"`
	// RefundCents is the part of the payment a dispute settlement gave back to the shopper.
	RefundCents int64 `json:"refund_cents"`
	// Reviewed is true once the shopper has reviewed the order; Review is the review itself, on the one-order read.
	Reviewed bool    `json:"reviewed"`
	Review   *Review `json:"review,omitempty"`
	// AutoReleaseAt is when a shipped order confirms itself and the payment is released.
	AutoReleaseAt *time.Time `json:"auto_release_at"`
	// RefundOpen is true once a paid or in-progress order is 14 days past its due_at: the shopper may
	// ask for a refund with one tap (a dispute of reason overdue).
	RefundOpen bool `json:"refund_open"`
	// FeeRefunded is on a quoted order paid now: a full refund would cover Paystack's processing fee too, which a person gives back
	// by hand (the terms of before Config.RefundTermsFrom), so the checkout doesn't say the fee is kept.
	FeeRefunded bool      `json:"fee_refunded,omitempty"`
	CreatedAt   time.Time `json:"created_at"`
	// Set by POST /requests/{id}/pay while the charge is pending.
	Checkout *Checkout `json:"checkout,omitempty"`
}

// Checkout is what a client needs to open a provider's checkout for an order;
// URL is the provider's hosted page when it has one. The charge settles from
// the provider's webhook or a verified return (§6.3), never by the client's
// word.
type Checkout struct {
	Provider    string `json:"provider"`
	Reference   string `json:"reference"`
	AmountCents int64  `json:"amount_cents"`
	Currency    string `json:"currency"`
	// ShippingCents is the part of AmountCents that pays shipping.
	ShippingCents int64 `json:"shipping_cents"`
	// InsuranceCents is the part of ShippingCents that insures the parcel at its declared value (R58).
	InsuranceCents int64  `json:"insurance_cents"`
	Email          string `json:"email"`
	PublicKey      string `json:"public_key"`
	URL            string `json:"url,omitempty"`
}

type ThreadMessage struct {
	ID        string  `json:"id"`
	RequestID string  `json:"request_id"`
	AuthorID  string  `json:"author_id"`
	Body      string  `json:"body"`
	ImageURL  *string `json:"image_url"`
	// Attachments are the message's photos in order (at most ten), each with a signed URL; ImageURL is the first.
	Attachments []MessageAttachment `json:"attachments"`
	ReplyToID   *string             `json:"reply_to_id"`
	// ReplyTo is the quoted message of the same thread.
	ReplyTo *ReplyQuote `json:"reply_to,omitempty"`
	// Staff marks a message support wrote into a disputed order's thread; its author_id is "support".
	Staff     bool      `json:"staff,omitempty"`
	CreatedAt time.Time `json:"created_at"`
}

// ── Notifications, earnings, moderation ─────────────────────────────────

type Actor struct {
	Username string `json:"username"`
	// DisplayName is the name a reader sees for the sender; empty when the account has none but its handle.
	DisplayName string  `json:"display_name,omitempty"`
	AvatarURL   *string `json:"avatar_url"`
	// AccountID is the account that acted, stored beside the row and never sent.
	AccountID string `json:"-"`
}

// autoHandle matches the placeholder handle a workspace member gets (member_ and six hex digits).
var autoHandle = regexp.MustCompile(`^member_[0-9a-f]{6}$`)

// realName is a display name worth showing: set, not the handle itself and not a generated placeholder.
func (a *Actor) realName(name string) bool {
	name = strings.TrimSpace(name)
	return name != "" && name != a.Username && !autoHandle.MatchString(name)
}

// ShowName sets the sender's display name from the account's and the designer profile's
// (the first that is a real name) and writes it into text where the handle stood, so a row
// never reads as a raw handle such as member_dcd33b.
func (a *Actor) ShowName(text *string, names ...string) {
	for _, n := range names {
		if a.realName(n) {
			a.DisplayName = strings.TrimSpace(n)
			*text = strings.Replace(*text, a.Username, a.DisplayName, 1)
			return
		}
	}
}

type Notification struct {
	ID         string `json:"id"`
	AccountID  string `json:"account_id"`
	Kind       string `json:"kind"`
	PayloadRef string `json:"payload_ref"`
	Text       string `json:"text"`
	// Params is what a client lays the row out from without reading the sentence: an event reminder's event and day.
	Params    map[string]string `json:"params"`
	Actor     *Actor            `json:"actor"`
	ThumbURL  *string           `json:"thumb_url"`
	ThumbKey  *string           `json:"-"`
	ReadAt    *time.Time        `json:"read_at"`
	CreatedAt time.Time         `json:"created_at"`
}

type EarningsEntry struct {
	ID          string  `json:"id"`
	Kind        string  `json:"kind"`
	AmountCents int64   `json:"amount_cents"`
	Currency    string  `json:"currency"`
	OrderNumber string  `json:"order_number"`
	ProviderRef *string `json:"provider_ref"`
	// State is "pending" on a payout whose transfer the provider has not finished: it is not in the balance yet.
	// Empty (omitted) on every other entry.
	State string `json:"state,omitempty"`
	// ReleaseAt is when a held payment on a shipped order releases itself if the shopper does nothing.
	ReleaseAt *time.Time `json:"release_at"`
	CreatedAt time.Time  `json:"created_at"`
}

// Earnings is what a designer can take out and what is on its way: balance is
// released and paid out, pending is held until the shopper receives the order
// (or a payout held for an OTP and not sent), and frozen is held on an order under dispute until staff decide.
type Earnings struct {
	BalanceCents int64           `json:"balance_cents"`
	PendingCents int64           `json:"pending_cents"`
	FrozenCents  int64           `json:"frozen_cents"`
	Currency     string          `json:"currency"`
	Transactions []EarningsEntry `json:"transactions"`
}

type ReportPreview struct {
	Text           string  `json:"text"`
	ThumbURL       *string `json:"thumb_url"`
	ThumbKey       *string `json:"-"`
	AuthorUsername *string `json:"author_username"`
}

type Ref struct {
	ID       string `json:"id"`
	Username string `json:"username"`
}

type Report struct {
	ID string `json:"id"`
	// Reporter is null for a system report (a fan-out flag, an unsure ad text
	// check, a live frame).
	Reporter       *Ref          `json:"reporter"`
	SubjectKind    string        `json:"subject_kind"`
	SubjectID      string        `json:"subject_id"`
	SubjectPreview ReportPreview `json:"subject_preview"`
	Reason         string        `json:"reason"`
	Detail         *string       `json:"detail"`
	Status         string        `json:"status"`
	Action         *string       `json:"action"`
	ActionDays     *int          `json:"action_days,omitempty"`
	ActionedBy     *Ref          `json:"actioned_by"`
	ActionedAt     *time.Time    `json:"actioned_at"`
	CreatedAt      time.Time     `json:"created_at"`
	// Source is user or system; DueAt is the D86 review target.
	Source string     `json:"source"`
	DueAt  *time.Time `json:"due_at"`
	// The queue adds the distinct reporters on the subject, the subject as staff
	// see it and when the evidence hold ends.
	ReportCount       *int          `json:"report_count,omitempty"`
	Preview           *QueuePreview `json:"preview,omitempty"`
	EvidenceHoldUntil *time.Time    `json:"evidence_hold_until,omitempty"`
}

type InstanceRequest struct {
	ID     string `json:"id"`
	Status string `json:"status"`
	Notes  string `json:"notes"`
	// InstanceURL is the provisioned instance's address, set when staff make the
	// request active; StaffNote is what staff told the requester about the status.
	InstanceURL string    `json:"instance_url"`
	StaffNote   string    `json:"staff_note"`
	CreatedAt   time.Time `json:"created_at"`
	UpdatedAt   time.Time `json:"updated_at"`
}

// StaffInstanceRequest is a request in the staff queue, with who asked.
type StaffInstanceRequest struct {
	InstanceRequest
	Requester InstanceRequester `json:"requester"`
}

// InstanceRequester names the account behind a request, for staff only.
type InstanceRequester struct {
	AccountID   string `json:"account_id"`
	Username    string `json:"username"`
	DisplayName string `json:"display_name"`
	Email       string `json:"email"`
}

// Shipment is an order's cross-border shipping view (R48): the quote the
// shopper chose, the customs declaration, the label and the tracking timeline.
type Shipment struct {
	ShipFrom      shipping.Address `json:"ship_from"`
	ShipTo        shipping.Address `json:"ship_to"`
	Parcel        shipping.Parcel  `json:"parcel"`
	Customs       []shipping.Item  `json:"customs"`
	International bool             `json:"international"`
	Currency      string           `json:"currency"`
	Rates         []shipping.Rate  `json:"rates"`
	Selected      *shipping.Rate   `json:"selected"`
	// DutiesPayer is none, buyer_at_delivery or included; DutiesNote is the sentence the shopper reads before paying.
	DutiesPayer    string  `json:"duties_payer"`
	DutiesNote     string  `json:"duties_note"`
	Carrier        *string `json:"carrier"`
	TrackingNumber *string `json:"tracking_number"`
	LabelURL       *string `json:"label_url,omitempty"`
	// InvoiceURL is the commercial invoice and LabelFormat the label's file type; the designer's view only.
	InvoiceURL  *string `json:"invoice_url,omitempty"`
	LabelFormat *string `json:"label_format,omitempty"`
	// TrackingURL is the carrier's public tracking page, for both parties.
	TrackingURL  *string `json:"tracking_url,omitempty"`
	ContentsType string  `json:"contents_type"`
	Incoterm     string  `json:"incoterm"`
	// Adapter is the adapter that issued the shipment; it never leaves the server.
	Adapter *string          `json:"-"`
	Status  string           `json:"status"`
	Events  []shipping.Event `json:"events"`
}

// ── Reviews (R48) ───────────────────────────────────────────────────────

// RatingSummary is a designer's, or a look's, rating from the reviews that show.
type RatingSummary struct {
	Average float64 `json:"average"`
	Count   int     `json:"count"`
	// Stars counts the reviews with 1 to 5 stars, in that order.
	Stars [5]int `json:"stars"`
}

type ReviewAuthor struct {
	Username  string  `json:"username"`
	AvatarURL *string `json:"avatar_url"`
}

type ReviewPhoto struct {
	ID     string `json:"id"`
	URL    string `json:"url"`
	Width  int    `json:"width"`
	Height int    `json:"height"`
}

type ReviewReply struct {
	Body      string    `json:"body"`
	CreatedAt time.Time `json:"created_at"`
}

// Review is a verified shopper's rating of one delivered order.
type Review struct {
	ID        string        `json:"id"`
	OrderID   *string       `json:"order_id"`
	Rating    int           `json:"rating"`
	Body      string        `json:"body"`
	Photos    []ReviewPhoto `json:"photos"`
	Reviewer  ReviewAuthor  `json:"reviewer"`
	Reply     *ReviewReply  `json:"reply"`
	PostID    *string       `json:"post_id"`
	CreatedAt time.Time     `json:"created_at"`
	// Mine is the viewer's own review; CanReply is the designer's one reply still to write.
	Mine     bool `json:"mine"`
	CanReply bool `json:"can_reply"`
	// ReviewerAccountID is the shopper's account, kept to tell the viewer which review is theirs.
	ReviewerAccountID string `json:"-"`
	DesignerAccountID string `json:"-"`
}

type ReviewPage struct {
	Summary    RatingSummary `json:"summary"`
	Items      []Review      `json:"items"`
	NextCursor *string       `json:"next_cursor"`
}

// StaffDispute is an order under dispute as support reads it: who disputed,
// why, and the held payment the settlement moves.
type StaffDispute struct {
	OrderID      string    `json:"order_id"`
	OrderNumber  string    `json:"order_number"`
	Customer     string    `json:"customer"`
	Designer     string    `json:"designer"`
	DisputedBy   string    `json:"disputed_by"`
	Reason       string    `json:"reason"`
	Detail       *string   `json:"detail"`
	Currency     string    `json:"currency"`
	AmountCents  int64     `json:"amount_cents"`
	FeeCents     int64     `json:"fee_cents"`
	PaymentState string    `json:"payment_state"`
	Chargeback   string    `json:"chargeback,omitempty"`
	OpenedAt     time.Time `json:"opened_at"`
	PostCaption  string    `json:"post_caption"`
	// OrderStatus tells a dispute support can settle (disputed) from a card dispute alone.
	OrderStatus  string  `json:"order_status"`
	PostThumbURL *string `json:"post_thumb_url"`
	PostThumbKey *string `json:"-"`
}
