package service

import (
	"strings"
	"testing"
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
