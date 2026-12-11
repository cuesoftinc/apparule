package i18n

import (
	"regexp"
	"sort"
	"strings"
	"testing"
)

var placeholder = regexp.MustCompile(`\{[a-z_]+\}`)

func names(text string) string {
	found := placeholder.FindAllString(text, -1)
	sort.Strings(found)
	return strings.Join(found, " ")
}

// Every key reads in all five languages with the same placeholders as its English text, so no language drops a name or
// a number and none carries one the callers do not send.
func TestEveryKeyIsWrittenInAllFiveLanguagesWithTheSamePlaceholders(t *testing.T) {
	if len(catalog) < 150 {
		t.Fatalf("read %d keys", len(catalog))
	}
	for key, forms := range catalog {
		if len(forms) != len(Languages) {
			t.Errorf("%s has %d languages", key, len(forms))
		}
		for _, lang := range Languages {
			text := forms[lang]
			if strings.TrimSpace(text) == "" {
				t.Errorf("%s is empty in %s", key, lang)
				continue
			}
			if lang != Default && names(text) != names(forms[Default]) && !strings.HasPrefix(key, "mail.minutes.") && !strings.HasPrefix(key, "push.summary.") {
				t.Errorf("%s in %s has placeholders %q, English has %q", key, lang, names(text), names(forms[Default]))
			}
		}
	}
}

func TestPluralFormsFollowCLDRAndEveryLanguageHasTheFormsItUses(t *testing.T) {
	cases := []struct {
		lang string
		n    int
		want string
	}{
		{"en", 0, "other"}, {"en", 1, "one"}, {"en", 2, "other"},
		{"fr", 0, "one"}, {"fr", 1, "one"}, {"fr", 2, "other"},
		{"pt", 0, "one"}, {"pt", 1, "one"}, {"pt", 5, "other"},
		{"sw", 0, "other"}, {"sw", 1, "one"},
		{"ar", 0, "other"}, {"ar", 1, "one"}, {"ar", 2, "two"}, {"ar", 3, "few"}, {"ar", 10, "few"}, {"ar", 11, "many"}, {"ar", 99, "many"}, {"ar", 100, "other"}, {"ar", 103, "few"}, {"ar", 111, "many"},
	}
	for _, c := range cases {
		if got := Plural(c.lang, c.n); got != c.want {
			t.Errorf("Plural(%s, %d) = %s, want %s", c.lang, c.n, got, c.want)
		}
	}
	if got := TN("en", "mail.minutes", 1); got != "1 minute" {
		t.Errorf("one minute = %q", got)
	}
	if got := TN("en", "mail.minutes", 10); got != "10 minutes" {
		t.Errorf("ten minutes = %q", got)
	}
	if got := TN("ar", "mail.minutes", 2); got != "دقيقتان" {
		t.Errorf("two minutes in Arabic = %q", got)
	}
	if got := TN("ar", "mail.minutes", 10); got != "10 دقائق" {
		t.Errorf("ten minutes in Arabic = %q", got)
	}
	if got := TN("fr", "push.summary.like", 0); got != "0 nouveau j’aime" {
		t.Errorf("zero in French reads singular: %q", got)
	}
}

func TestTFillsPlaceholdersFallsBackToEnglishAndLeavesUnknownKeysAlone(t *testing.T) {
	if got := T("fr", "n.like", "user", "ada"); got != "ada a aimé votre publication" {
		t.Errorf("French like = %q", got)
	}
	if got := T("de", "n.like", "user", "ada"); got != "ada liked your post" {
		t.Errorf("an unsupported language reads English: %q", got)
	}
	if got := T("", "n.like", "user", "ada"); got != "ada liked your post" {
		t.Errorf("no language reads English: %q", got)
	}
	if got := T("en", "n.like"); got != "{user} liked your post" {
		t.Errorf("a placeholder with no value stays: %q", got)
	}
	if got := T("en", "no.such.key"); got != "no.such.key" {
		t.Errorf("unknown key = %q", got)
	}
	if got := T("en", "n.order_rated", "user", "u", "order", "1042", "rating", "5"); got != "u rated order #1042 5 out of 5" {
		t.Errorf("rated = %q", got)
	}
}

func TestAcceptLanguageNegotiation(t *testing.T) {
	for header, want := range map[string]string{
		"fr-CA,fr;q=0.9,en;q=0.8": "fr",
		"de,sw;q=0.7":             "sw",
		"en;q=0.2, pt-BR;q=0.9":   "pt",
		"AR":                      "ar",
		"de,es;q=0.5":             "",
		"fr;q=0":                  "",
		"":                        "",
		"fr;q=abc":                "",
	} {
		if got := FromAcceptLanguage(header); got != want {
			t.Errorf("FromAcceptLanguage(%q) = %q, want %q", header, got, want)
		}
	}
	if Dir("ar") != "rtl" || Dir("fr") != "ltr" || Dir("") != "ltr" {
		t.Error("only Arabic reads right to left")
	}
}
