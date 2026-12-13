package model

import "time"

// ── Try On (docs/api.md §2.12) ───────────────────────────────────────────

// TryOnFabric is one fabric a garment is made in.
type TryOnFabric struct {
	ID   string `json:"id"`
	Name string `json:"name"`
}

// TryOnColour is one colour a garment is made in; Tone names the garment
// colour variable the app draws it with (indigo, rose, sage or ivory).
type TryOnColour struct {
	ID   string `json:"id"`
	Name string `json:"name"`
	Tone string `json:"tone"`
}

// TryOnFitPoint is how far the garment goes round one body region (bust,
// chest, waist or hips): a body at or under GarmentMaxCM fits.
type TryOnFitPoint struct {
	Region       string  `json:"region"`
	GarmentMaxCM float64 `json:"garment_max_cm"`
}

// TryOnGarment is what the post's designer says about the garment.
type TryOnGarment struct {
	Title     string          `json:"title"`
	Fabrics   []TryOnFabric   `json:"fabrics"`
	Colours   []TryOnColour   `json:"colours"`
	FitPoints []TryOnFitPoint `json:"fit_points"`
	SizeLabel string          `json:"size_label"`
	SizeNote  string          `json:"size_note"`
}

// TryOnChoice is the fabric and colour the caller saved for a look.
type TryOnChoice struct {
	FabricID *string   `json:"fabric_id"`
	ColourID *string   `json:"colour_id"`
	SavedAt  time.Time `json:"saved_at"`
}

// TryOnPrice is the look's base price in minor units.
type TryOnPrice struct {
	AmountMinor int64  `json:"amount_minor"`
	Currency    string `json:"currency"`
}

// TryOnLook is GET /posts/{id}/try-on: the post's garment with its
// made-to-measure terms. Title falls back to the caption's first line,
// Price is null when the post has no base price, and RenderURL is null until
// a draped render of the garment is stored.
type TryOnLook struct {
	PostID    string          `json:"post_id"`
	Title     string          `json:"title"`
	Designer  PostDesigner    `json:"designer"`
	City      string          `json:"city"`
	Fabrics   []TryOnFabric   `json:"fabrics"`
	Colours   []TryOnColour   `json:"colours"`
	FitPoints []TryOnFitPoint `json:"fit_points"`
	SizeLabel string          `json:"size_label"`
	SizeNote  string          `json:"size_note"`
	LeadDays  int             `json:"lead_days"`
	Price     *TryOnPrice     `json:"price"`
	RenderURL *string         `json:"render_url"`
	Choice    *TryOnChoice    `json:"choice"`
	// Garment3D is the 3D garment made from the post (or a sketch): null
	// until the post has a row, then its status; the URLs read only when ready.
	Garment3D *Garment3D `json:"garment_3d"`
	// Render is the caller's own latest picture of themselves in the look:
	// null before they asked for one, never anyone else's.
	Render *TryOnRender `json:"render"`
	// TakesRequests is false when the caller cannot request the look: their own, or a designer who is not verified or is paused.
	TakesRequests bool `json:"takes_requests"`
}

// TryOnRender is a picture of the caller wearing a look (R59). Status is
// rendering, ready or failed; ImageURL is signed for an hour, set only when
// ready and only ever in the owner's own responses; PersonKind is photo (the
// caller's own photo) or body (a render of their 3D body); Reason names why a
// render failed.
type TryOnRender struct {
	Status     string  `json:"status"`
	ImageURL   *string `json:"image_url"`
	PersonKind string  `json:"person_kind"`
	Reason     *string `json:"reason,omitempty"`
}

// TryOnConsent is GET and PUT /me/try-on-consent: whether the caller allows
// their own photo to be sent to a try-on provider, and when that last changed.
type TryOnConsent struct {
	TryOnPhotoConsent bool       `json:"try_on_photo_consent"`
	UpdatedAt         *time.Time `json:"updated_at"`
}

// Garment3D is a post's 3D garment. Kind is post (made from the post's
// pictures) or sketch (attached from a designer's sketch); GLBURL and
// PreviewURL are signed for an hour and null until Status is ready.
type Garment3D struct {
	Status     string  `json:"status"`
	Kind       string  `json:"kind"`
	GLBURL     *string `json:"glb_url"`
	PreviewURL *string `json:"preview_url"`
	Wearer     *string `json:"wearer"`
	BaseColour *string `json:"base_colour"`
}

// TryOnFit is POST /posts/{id}/try-on/fit: the shopper's own 3D body
// wearing the garment (200 ready) or a fit still being made (202 processing).
type TryOnFit struct {
	Status       string  `json:"status"`
	GLBURL       *string `json:"glb_url,omitempty"`
	BodyIncluded bool    `json:"body_included,omitempty"`
}

// GarmentSketch is a designer's sketch and the 3D garment made from it.
type GarmentSketch struct {
	ID         string    `json:"id"`
	Title      string    `json:"title"`
	WearerHint *string   `json:"wearer_hint"`
	Status     string    `json:"status"`
	Reason     *string   `json:"reason"`
	BaseColour *string   `json:"base_colour"`
	PreviewURL *string   `json:"preview_url"`
	GLBURL     *string   `json:"glb_url"`
	CreatedAt  time.Time `json:"created_at"`

	// Object keys, signed once the transaction has closed.
	PreviewKey *string `json:"-"`
	GLBKey     *string `json:"-"`
}

// CuepriseStore is a designer's connected Cueprise store.
type CuepriseStore struct {
	Name          string `json:"name"`
	LogoURL       string `json:"logo_url"`
	StorefrontURL string `json:"storefront_url"`
	APIURL        string `json:"api_url,omitempty"`
}

// ShopItem is one ready-made item of a connected store; URL opens it on the
// store's own storefront.
type ShopItem struct {
	ID       string    `json:"id"`
	Name     string    `json:"name"`
	ImageURL string    `json:"image_url"`
	Price    *MoneyAny `json:"price,omitempty"`
	URL      string    `json:"url"`
}

// Shop is a profile's Shop tab: the connected store and its items.
type Shop struct {
	Connected bool           `json:"connected"`
	Store     *CuepriseStore `json:"store,omitempty"`
	Items     []ShopItem     `json:"items"`
}
