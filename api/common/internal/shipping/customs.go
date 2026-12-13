package shipping

import (
	"fmt"
	"math"
	"regexp"
	"strings"
)

// Garment is a kind of garment a designer makes, with its HS code by fibre
// and the parcel a finished piece packs into.
type Garment struct {
	Type      string `json:"type"`
	Label     string `json:"label"`
	Cotton    string `json:"hs_cotton"` // HS 6-digit
	Synthetic string `json:"hs_synthetic"`
	Other     string `json:"hs_other"`
	WeightG   int    `json:"weight_g"`
	L         int    `json:"length_cm"`
	W         int    `json:"width_cm"`
	H         int    `json:"height_cm"`
}

// Garments is the table the parcel and the customs lines default from.
var Garments = []Garment{
	{"dress", "Dress", "620442", "620443", "620449", 600, 40, 30, 8},
	{"gown", "Gown", "620442", "620443", "620449", 1500, 50, 40, 12},
	{"skirt", "Skirt", "620452", "620453", "620459", 450, 35, 28, 7},
	{"trousers", "Trousers", "620462", "620463", "620469", 550, 38, 30, 8},
	{"shirt", "Shirt", "620520", "620530", "620590", 350, 35, 28, 6},
	{"blouse", "Blouse", "620630", "620640", "620690", 300, 35, 28, 5},
	{"jacket", "Jacket", "620432", "620433", "620439", 900, 45, 35, 10},
	{"suit", "Suit", "620412", "620413", "620419", 1800, 55, 40, 12},
	{"agbada", "Agbada or boubou", "621132", "621133", "621139", 1700, 50, 40, 12},
	{"kaftan", "Kaftan", "621142", "621143", "621149", 700, 40, 32, 8},
	{"headwear", "Headwear", "650500", "650500", "650500", 250, 35, 30, 15},
	{"accessory", "Scarf or accessory", "621490", "621430", "621490", 200, 30, 20, 5},
}

// GarmentByType finds a garment; unknown types are not guessed.
func GarmentByType(t string) (Garment, bool) {
	for _, g := range Garments {
		if g.Type == t {
			return g, true
		}
	}
	return Garment{}, false
}

var captionWords = []struct{ word, garment string }{
	{"agbada", "agbada"}, {"boubou", "agbada"}, {"kaftan", "kaftan"}, {"gown", "gown"}, {"dress", "dress"},
	{"skirt", "skirt"}, {"trouser", "trousers"}, {"pant", "trousers"}, {"blouse", "blouse"}, {"shirt", "shirt"},
	{"jacket", "jacket"}, {"blazer", "jacket"}, {"suit", "suit"}, {"gele", "headwear"}, {"cap", "headwear"}, {"scarf", "accessory"},
}

// GuessGarment reads the garment from a post caption; "dress" is the
// fallback so a parcel always has a size, and the designer corrects it.
func GuessGarment(caption string) string {
	c := strings.ToLower(caption)
	for _, w := range captionWords {
		if strings.Contains(c, w.word) {
			return w.garment
		}
	}
	return "dress"
}

var (
	cottonRe    = regexp.MustCompile(`cotton|ankara|denim|poplin|kente|adire`)
	syntheticRe = regexp.MustCompile(`polyester|nylon|satin|viscose|rayon|spandex|acrylic|chiffon|crepe`)
)

// HSCode picks the HS code for a garment in the fabric the order names. The
// code is a starting point the designer confirms; the fibre decides the line.
func HSCode(garment, fabric string) string {
	g, ok := GarmentByType(garment)
	if !ok {
		g, _ = GarmentByType("dress")
	}
	f := strings.ToLower(fabric)
	switch {
	case cottonRe.MatchString(f):
		return g.Cotton
	case syntheticRe.MatchString(f):
		return g.Synthetic
	}
	return g.Other
}

// DefaultParcel is the estimate used until the designer weighs the real piece.
func DefaultParcel(garment string) Parcel {
	g, ok := GarmentByType(garment)
	if !ok {
		g, _ = GarmentByType("dress")
	}
	return Parcel{GarmentType: g.Type, WeightG: g.WeightG, LengthCM: g.L, WidthCM: g.W, HeightCM: g.H}
}

// ValidateParcel bounds a parcel to what an express carrier takes.
func ValidateParcel(p Parcel) []FieldError {
	var out []FieldError
	if _, ok := GarmentByType(p.GarmentType); !ok {
		out = append(out, FieldError{"garment_type", "Pick a garment type"})
	}
	if p.WeightG < 50 || p.WeightG > 30000 {
		out = append(out, FieldError{"weight_g", "Between 50 g and 30 kg"})
	}
	for field, v := range map[string]int{"length_cm": p.LengthCM, "width_cm": p.WidthCM, "height_cm": p.HeightCM} {
		if v < 1 || v > 120 {
			out = append(out, FieldError{field, "Between 1 and 120 cm"})
		}
	}
	return out
}

var hsRe = regexp.MustCompile(`^\d{6}(\d{2}|\d{4})?$`)

// NormalizeHS strips dots and spaces from an HS code and checks its length.
func NormalizeHS(code string) (string, bool) {
	c := strings.NewReplacer(".", "", " ", "", "-", "").Replace(code)
	return c, hsRe.MatchString(c)
}

// Limits on a customs declaration: what a designer can write is what the shopper
// is asked to insure, so it is bounded.
const (
	MaxCustomsLines   = 20
	MaxDeclaredCents  = 100_000_000_000 // per piece, in minor units
	maxCustomsPerLine = 99
)

// CustomsTotal is the declared value of every line, quantity included, summed
// with overflow-checked arithmetic; ok is false when it does not fit.
func CustomsTotal(items []Item) (total int64, ok bool) {
	for _, it := range items {
		if it.Quantity < 0 || it.DeclaredCents < 0 {
			return 0, false
		}
		if it.Quantity != 0 && it.DeclaredCents > math.MaxInt64/int64(it.Quantity) {
			return 0, false
		}
		line := it.DeclaredCents * int64(it.Quantity)
		if total > math.MaxInt64-line {
			return 0, false
		}
		total += line
	}
	return total, true
}

// ValidateCustoms checks the declaration lines for an international parcel. The
// declared total may not exceed maxTotalCents, the price of the order: a parcel
// is never insured, or declared, for more than it was bought for.
func ValidateCustoms(items []Item, maxTotalCents int64) ([]Item, []FieldError) {
	var errs []FieldError
	if len(items) == 0 {
		return nil, []FieldError{{"customs", "At least one item"}}
	}
	if len(items) > MaxCustomsLines {
		return nil, []FieldError{{"customs", fmt.Sprintf("At most %d lines", MaxCustomsLines)}}
	}
	out := make([]Item, len(items))
	for i, it := range items {
		field := func(f string) string { return fmt.Sprintf("customs[%d].%s", i, f) }
		hs, ok := NormalizeHS(it.HSCode)
		if !ok {
			errs = append(errs, FieldError{field("hs_code"), "An HS code has 6, 8 or 10 digits"})
		}
		if d := strings.TrimSpace(it.Description); len(d) < 3 || len(d) > 200 {
			errs = append(errs, FieldError{field("description"), "Describe the contents in 3 to 200 characters"})
		}
		if it.Quantity < 1 || it.Quantity > maxCustomsPerLine {
			errs = append(errs, FieldError{field("quantity"), "Between 1 and 99"})
		}
		if it.DeclaredCents <= 0 || it.DeclaredCents > MaxDeclaredCents {
			errs = append(errs, FieldError{field("declared_cents"), "Declared value must be above zero and a realistic price"})
		}
		if !KnownCountry(it.OriginCountry) {
			errs = append(errs, FieldError{field("origin_country"), "Use a two letter country code"})
		}
		it.HSCode, it.Description = hs, strings.TrimSpace(it.Description)
		out[i] = it
	}
	if len(errs) > 0 {
		return out, errs
	}
	total, ok := CustomsTotal(out)
	if !ok || total > maxTotalCents {
		errs = append(errs, FieldError{"customs", "The declared total can't be more than the price of the order"})
	}
	return out, errs
}

// Duties says who pays import duties and taxes, and what the buyer is told.
// Without a carrier's duty calculator the amount is unknown, so the note says
// so rather than quoting a figure.
func Duties(international bool, destination string, included bool) (payer, note string) {
	switch {
	case !international:
		return DutiesNone, ""
	case included:
		return DutiesIncluded, "Import duties and taxes for " + destination + " are included in this price."
	}
	return DutiesBuyerPay, "Import duties and taxes are set by " + destination + " customs and are not in this price. The carrier collects them from you when the parcel is delivered."
}
