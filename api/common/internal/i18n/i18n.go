// Package i18n writes the server's own text in the recipient's language: notification texts, push titles and emails.
// The catalog is contract/i18n/messages.json, which api/commerce reads too, so both services say the same thing.
package i18n

import (
	"context"
	"encoding/json"
	"strconv"
	"strings"

	"github.com/cuesoftinc/apparule/api/common/contract"
)

// Default is the language of an account that has not picked one and sent none.
const Default = "en"

// Languages are the interface languages, in the order the pickers list them.
var Languages = []string{"en", "fr", "pt", "sw", "ar"}

var catalog map[string]map[string]string

func init() {
	raw, err := contract.Messages.ReadFile("i18n/messages.json")
	if err != nil {
		panic(err)
	}
	if err := json.Unmarshal(raw, &catalog); err != nil {
		panic("i18n: messages.json: " + err.Error())
	}
}

// Valid reports whether code is one of the five interface languages.
func Valid(code string) bool {
	for _, l := range Languages {
		if l == code {
			return true
		}
	}
	return false
}

// Dir is "rtl" for the languages written right to left and "ltr" for the rest.
func Dir(lang string) string {
	if lang == "ar" {
		return "rtl"
	}
	return "ltr"
}

// Of is the language to write in: lang when it is one of the five, else English.
func Of(lang string) string {
	if Valid(lang) {
		return lang
	}
	return Default
}

// FromAcceptLanguage is the best supported language of an Accept-Language header ("fr-CA,fr;q=0.9,en;q=0.8"), or "" when
// it names none of the five.
func FromAcceptLanguage(header string) string {
	best, bestQ := "", -1.0
	for _, part := range strings.Split(header, ",") {
		tag, q, _ := strings.Cut(strings.TrimSpace(part), ";")
		weight := 1.0
		if q = strings.TrimSpace(q); q != "" {
			v, err := strconv.ParseFloat(strings.TrimPrefix(q, "q="), 64)
			if err != nil {
				continue
			}
			weight = v
		}
		base, _, _ := strings.Cut(strings.ToLower(strings.TrimSpace(tag)), "-")
		if weight > bestQ && weight > 0 && Valid(base) {
			best, bestQ = base, weight
		}
	}
	return best
}

// Has reports whether the catalog holds key.
func Has(key string) bool { _, ok := catalog[key]; return ok }

// T is the text of key in lang with each {name} replaced by its value; args are name and value pairs. A language
// the catalog lacks for the key reads English, and an unknown key reads as itself.
func T(lang, key string, args ...string) string {
	forms, ok := catalog[key]
	if !ok {
		return key
	}
	text, ok := forms[Of(lang)]
	if !ok || text == "" {
		text = forms[Default]
	}
	return fill(text, args)
}

func fill(text string, args []string) string {
	if len(args) < 2 || !strings.Contains(text, "{") {
		return text
	}
	var b strings.Builder
	for i := 0; i < len(text); {
		if text[i] == '{' {
			if end := strings.IndexByte(text[i:], '}'); end > 0 {
				name := text[i+1 : i+end]
				if v, ok := lookup(args, name); ok {
					b.WriteString(v)
					i += end + 1
					continue
				}
			}
		}
		b.WriteByte(text[i])
		i++
	}
	return b.String()
}

func lookup(args []string, name string) (string, bool) {
	for i := 0; i+1 < len(args); i += 2 {
		if args[i] == name {
			return args[i+1], true
		}
	}
	return "", false
}

// Plural is the CLDR plural category of the whole number n in lang: one, two, few, many or other.
func Plural(lang string, n int) string {
	switch lang {
	case "fr", "pt":
		if n == 0 || n == 1 {
			return "one"
		}
	case "ar":
		switch m := n % 100; {
		case n == 1:
			return "one"
		case n == 2:
			return "two"
		case m >= 3 && m <= 10:
			return "few"
		case m >= 11:
			return "many"
		}
	default:
		if n == 1 {
			return "one"
		}
	}
	return "other"
}

// TN is T for a counted text: key.<category> picks the form for n and {n} is n.
func TN(lang, key string, n int, args ...string) string {
	lang = Of(lang)
	form := key + "." + Plural(lang, n)
	if !Has(form) {
		form = key + ".other"
	}
	return T(lang, form, append([]string{"n", strconv.Itoa(n)}, args...)...)
}

type ctxKey struct{}

// WithLanguage carries the language a request asks for (its body or its Accept-Language header) through the services.
func WithLanguage(ctx context.Context, lang string) context.Context {
	if !Valid(lang) {
		return ctx
	}
	return context.WithValue(ctx, ctxKey{}, lang)
}

// FromContext is the language the request asked for, "" when it asked for none.
func FromContext(ctx context.Context) string {
	lang, _ := ctx.Value(ctxKey{}).(string)
	return lang
}
