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
