package service

import (
	"strings"
	"testing"
	"unicode"

	"golang.org/x/text/unicode/norm"
)

// Every address a reader would tap is replaced, whatever script or invisible
// character dresses it, and ordinary text is left alone.
func TestStripLinksFoldsWhatReadersTakeForAnAddress(t *testing.T) {
	hidden := map[string]string{
		"an IPv4 address":      "pay at 192.168.0.1:8080/login now",
		"an IPv6 address":      "go to [2001:db8::1]:8080/pay today",
		"an IDN host":          "visit 例え.com/pay today",
		"a Cyrillic lookalike": "log in at аррӏе.com/login please",
		"a full-width host":    "see ｅｘａｍｐｌｅ.com now",
		"a zero-width space":   "see example​.com/x now",
		"a zero-width joiner":  "see exam‍ple.com now",
		"an ideographic dot":   "see example。com/x now",
		"a full-width dot":     "see example．com/x now",
		"a half-width dot":     "see example｡com/x now",
		"an underscore label":  "see evil_example.com now",
		"a soft hyphen":        "see exam­ple.com now",
		"an email address":     "write to a@b.co now",
		"a scheme":             "open ftp://files.example.org/x now",
	}
	for name, in := range hidden {
		out := stripLinks(in)
		if !strings.Contains(out, linkRemoved) {
			t.Errorf("%s: %q was left as %q", name, in, out)
		}
		for _, leaked := range []string{"example", "192.168", "例え", "аррӏе", "evil_", "a@b", "files."} {
			if strings.Contains(out, leaked) {
				t.Errorf("%s: %q still shows %q in %q", name, in, leaked, out)
			}
		}
	}
	for _, plain := range []string{"Fitting at 10:30 tomorrow", "Version 1.2 is ready", "I paid ₦25,000.50 today", "e.g. the blue one", "see you at 5.30", "Hello, Ada.\nThanks"} {
		if out := stripLinks(plain); out != plain {
			t.Errorf("%q changed to %q", plain, out)
		}
	}
	if got := stripLinks("a evil.example.com/x b"); got != "a [link removed] b" {
		t.Errorf("surrounding text lost: %q", got)
	}
}

// Any character whose compatibility form is one dot a reader takes for a full
// stop dots a host as that dot does: found by composing every code point.
func TestStripLinksHidesEveryCharacterThatComposesToADot(t *testing.T) {
	dots := map[rune]bool{'.': true, 0x3002: true, 0xFF0E: true, 0xFF61: true, 0x2024: true, 0xFE52: true, 0x0701: true, 0x0702: true}
	found := 0
	for r := rune(0); r <= unicode.MaxRune; r++ {
		if r >= 0xD800 && r <= 0xDFFF {
			continue
		}
		if folded := []rune(norm.NFKC.String(string(r))); len(folded) != 1 || !dots[folded[0]] {
			continue
		}
		found++
		in := "pay at shop" + string(r) + "com/login now"
		if out := stripLinks(in); !strings.Contains(out, linkRemoved) || strings.Contains(out, "com") || strings.Contains(out, "login") {
			t.Errorf("U+%04X: %q was left as %q", r, in, out)
		}
	}
	if found < 8 {
		t.Fatalf("only %d code points compose to a dot", found)
	}
}

// A browser's address bar ignores every default-ignorable code point, so a host
// dressed with one of them, in any place, is still a host.
func TestStripLinksHidesEveryDefaultIgnorableCodePoint(t *testing.T) {
	found := 0
	for r := rune(0); r <= unicode.MaxRune; r++ {
		if r >= 0xD800 && r <= 0xDFFF {
			continue
		}
		if !unicode.Is(unicode.Variation_Selector, r) && !unicode.Is(unicode.Other_Default_Ignorable_Code_Point, r) && !unicode.Is(unicode.Cf, r) {
			continue
		}
		found++
		for _, in := range []string{
			"see evil." + string(r) + "com/login now",
			"see evil" + string(r) + ".com/login now",
			"see evil.c" + string(r) + "om/login now",
			"see evil.com" + string(r) + "/login now",
		} {
			if out := stripLinks(in); !strings.Contains(out, linkRemoved) || strings.Contains(out, "evil") || strings.Contains(out, "login") {
				t.Errorf("U+%04X: %q was left as %q", r, in, out)
			}
		}
	}
	if found < 400 {
		t.Fatalf("only %d default-ignorable code points were read", found)
	}
}
