package email

import (
	"embed"
	"encoding/json"
)

//go:embed header.png fonts/*.ttf
var assets embed.FS

// Palette is one theme's colours from brand.json, as "#RRGGBB".
type Palette struct {
	Ground   string `json:"ground"`
	Surface  string `json:"surface"`
	Hairline string `json:"hairline"`
	Text     string `json:"text"`
	Muted    string `json:"muted"`
	Accent   string `json:"accent"`
	OnAccent string `json:"onAccent"`
	Link     string `json:"link"`
	Tint     string `json:"tint"`
}

// Brand is the identity every Apparule document shares: brand.json as typed fields.
type Brand struct {
	Line      string   `json:"line"`
	Addresses []string `json:"addresses"`
	Privacy   string   `json:"privacy"`
	Terms     string   `json:"terms"`
	Mailbox   string   `json:"mailbox"`
	Light     Palette  `json:"light"`
	Dark      Palette  `json:"dark"`
}

// BrandTokens reads brand.json, the one copy the emails and the PDFs draw from.
func BrandTokens() Brand {
	raw, err := files.ReadFile("brand.json")
	if err != nil {
		panic(err)
	}
	var b Brand
	if err := json.Unmarshal(raw, &b); err != nil {
		panic(err)
	}
	return b
}

// HeaderPNG is the light header band of every email (600 x 99 CSS px at 2x): the Apparule wordmark on the accent tint.
func HeaderPNG() []byte { return asset("header.png") }

// Font is a brand font file by name: PlusJakartaSans-Regular, PlusJakartaSans-SemiBold, PlusJakartaSans-Bold or SpaceGrotesk-Bold.
func Font(name string) []byte { return asset("fonts/" + name + ".ttf") }

func asset(path string) []byte {
	b, err := assets.ReadFile(path)
	if err != nil {
		panic(err)
	}
	return b
}
