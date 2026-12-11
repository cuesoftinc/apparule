package shipping

import (
	"regexp"
	"strings"
	"unicode/utf8"
)

// FieldError names the address field that failed and why.
type FieldError struct {
	Field   string `json:"field"`
	Message string `json:"message"`
}

// countries is ISO 3166-1 alpha-2.
var countries = func() map[string]bool {
	m := map[string]bool{}
	for _, c := range strings.Fields(`AD AE AF AG AI AL AM AO AQ AR AS AT AU AW AX AZ BA BB BD BE BF BG BH BI BJ BL BM BN BO BQ BR BS BT BV BW BY BZ
CA CC CD CF CG CH CI CK CL CM CN CO CR CU CV CW CX CY CZ DE DJ DK DM DO DZ EC EE EG EH ER ES ET FI FJ FK FM FO FR GA GB GD GE GF GG GH GI GL GM GN GP GQ GR GS GT GU GW GY
HK HM HN HR HT HU ID IE IL IM IN IO IQ IR IS IT JE JM JO JP KE KG KH KI KM KN KP KR KW KY KZ LA LB LC LI LK LR LS LT LU LV LY MA MC MD ME MF MG MH MK ML MM MN MO MP MQ MR MS MT MU MV MW MX MY MZ
NA NC NE NF NG NI NL NO NP NR NU NZ OM PA PE PF PG PH PK PL PM PN PR PS PT PW PY QA RE RO RS RU RW SA SB SC SD SE SG SH SI SJ SK SL SM SN SO SR SS ST SV SX SY SZ TC TD TF TG TH TJ TK TL TM TN TO TR TT TV TW TZ
UA UG UM US UY UZ VA VC VE VG VI VN VU WF WS YE YT ZA ZM ZW`) {
		m[c] = true
	}
	return m
}()

// KnownCountry reports whether code is an ISO 3166-1 alpha-2 code.
func KnownCountry(code string) bool { return countries[code] }

type postal struct {
	re      *regexp.Regexp
	example string
}

func pc(pattern, example string) postal {
	return postal{regexp.MustCompile(`^(?:` + pattern + `)$`), example}
}

// postcodes are the countries whose postcode is required and its shape.
var postcodes = map[string]postal{
	"US": pc(`\d{5}(?:-\d{4})?`, "94107"),
	"CA": pc(`[A-Za-z]\d[A-Za-z][ -]?\d[A-Za-z]\d`, "M5V 2T6"),
	"GB": pc(`(?i)[A-Z]{1,2}\d[A-Z\d]? ?\d[A-Z]{2}`, "SW1A 1AA"),
	"IE": pc(`(?i)[A-Z]\d{2}[ ]?[A-Z\d]{4}`, "D02 X285"),
	"NG": pc(`\d{6}`, "100001"),
	"GH": pc(`(?i)[A-Z]{2}-?\d{3,4}-?\d{4}`, "GA-123-4567"),
	"KE": pc(`\d{5}`, "00100"),
	"TZ": pc(`\d{5}`, "11101"),
	"ZA": pc(`\d{4}`, "2196"),
	"ZM": pc(`\d{5}`, "10101"),
	"ET": pc(`\d{4}`, "1000"),
	"EG": pc(`\d{5}`, "11511"),
	"MA": pc(`\d{5}`, "20000"),
	"SN": pc(`\d{5}`, "10200"),
	"DE": pc(`\d{5}`, "10115"),
	"FR": pc(`\d{5}`, "75001"),
	"ES": pc(`\d{5}`, "28013"),
	"IT": pc(`\d{5}`, "00184"),
	"FI": pc(`\d{5}`, "00100"),
	"NL": pc(`\d{4} ?[A-Za-z]{2}`, "1012 AB"),
	"BE": pc(`\d{4}`, "1000"),
	"CH": pc(`\d{4}`, "8001"),
	"AT": pc(`\d{4}`, "1010"),
	"DK": pc(`\d{4}`, "1050"),
	"NO": pc(`\d{4}`, "0150"),
	"SE": pc(`\d{3} ?\d{2}`, "111 22"),
	"PT": pc(`\d{4}-\d{3}`, "1000-001"),
	"PL": pc(`\d{2}-\d{3}`, "00-001"),
	"AU": pc(`\d{4}`, "2000"),
	"NZ": pc(`\d{4}`, "1010"),
	"IN": pc(`\d{6}`, "400001"),
	"CN": pc(`\d{6}`, "100000"),
	"SG": pc(`\d{6}`, "018956"),
	"JP": pc(`\d{3}-?\d{4}`, "100-0001"),
	"KR": pc(`\d{5}`, "04524"),
	"BR": pc(`\d{5}-?\d{3}`, "01310-100"),
	"MX": pc(`\d{5}`, "06600"),
	"SA": pc(`\d{5}(?:-\d{4})?`, "11564"),
	"TR": pc(`\d{5}`, "34000"),
	"IL": pc(`\d{5}(?:\d{2})?`, "6100000"),
}

// generic is the shape of a postcode in a country with no rule of its own;
// the field may stay empty there.
var generic = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9 -]{1,11}$`)

var email = regexp.MustCompile(`^[^@\s]+@[^@\s]+\.[^@\s]+$`)

// taxID is a tax number, VAT number or EORI as the carrier's customs forms take it.
var taxID = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9 ./-]{2,39}$`)

// ValidEmail says an address is well formed enough to hand to a carrier.
func ValidEmail(v string) bool {
	v = strings.TrimSpace(v)
	return v != "" && utf8.RuneCountInString(v) <= 120 && email.MatchString(v)
}

var phone = regexp.MustCompile(`^\+?[0-9][0-9 ()-]{5,18}[0-9]$`)

// Validate checks an address for a carrier: required fields, a real country,
// a postcode in that country's shape and a dialable phone number.
func Validate(a Address) []FieldError {
	var out []FieldError
	need := func(field, v string, max int) {
		v = strings.TrimSpace(v)
		switch {
		case v == "":
			out = append(out, FieldError{field, "Required"})
		case utf8.RuneCountInString(v) > max:
			out = append(out, FieldError{field, "Too long"})
		}
	}
	need("name", a.Name, 80)
	need("line1", a.Line1, 100)
	need("city", a.City, 60)
	need("state", a.State, 60)
	if a.Line2 != nil && utf8.RuneCountInString(*a.Line2) > 100 {
		out = append(out, FieldError{"line2", "Too long"})
	}
	if v := strings.TrimSpace(a.Email); v != "" && (utf8.RuneCountInString(v) > 120 || !email.MatchString(v)) {
		out = append(out, FieldError{"email", "Enter a valid email address"})
	}
	if utf8.RuneCountInString(strings.TrimSpace(a.Company)) > 80 {
		out = append(out, FieldError{"company", "Too long"})
	}
	if v := strings.TrimSpace(a.TaxID); v != "" && !taxID.MatchString(v) {
		out = append(out, FieldError{"tax_id", "Use 3 to 40 letters, digits, spaces, dots, slashes or hyphens"})
	}
	if !phone.MatchString(strings.TrimSpace(a.Phone)) {
		out = append(out, FieldError{"phone", "Enter a phone number with the country code"})
	}
	if !KnownCountry(a.Country) {
		return append(out, FieldError{"country", "Use a two letter country code"})
	}
	code := strings.TrimSpace(a.PostalCode)
	if p, ok := postcodes[a.Country]; ok {
		if code == "" {
			out = append(out, FieldError{"postal_code", "Required, for example " + p.example})
		} else if !p.re.MatchString(code) {
			out = append(out, FieldError{"postal_code", "Not a " + a.Country + " postcode, for example " + p.example})
		}
	} else if code != "" && !generic.MatchString(code) {
		out = append(out, FieldError{"postal_code", "Letters, digits, spaces and hyphens only"})
	}
	return out
}
