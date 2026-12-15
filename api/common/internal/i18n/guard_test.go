package i18n

import (
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
)

func serviceSources(t *testing.T) map[string]string {
	t.Helper()
	files, err := filepath.Glob("../service/*.go")
	if err != nil {
		t.Fatal(err)
	}
	out := map[string]string{}
	for _, f := range files {
		if strings.HasSuffix(f, "_test.go") {
			continue
		}
		src, err := os.ReadFile(f)
		if err != nil {
			t.Fatal(err)
		}
		out[f] = string(src)
	}
	if len(out) < 20 {
		t.Fatalf("read %d service files", len(out))
	}
	return out
}

// Every catalog key a call site names exists: a typo would otherwise show the key itself to a person.
func TestEveryKeyAServiceNamesIsInTheCatalog(t *testing.T) {
	literal := regexp.MustCompile(`(?:say|i18n\.T|i18n\.TN)\((?:lang, )?"([A-Za-z0-9_.]+)"[,)]`)
	seen := 0
	for f, src := range serviceSources(t) {
		for _, m := range literal.FindAllStringSubmatch(src, -1) {
			seen++
			if !Has(m[1]) && !Has(m[1]+".other") {
				t.Errorf("%s names %q, which the catalog does not have", f, m[1])
			}
		}
	}
	if seen < 80 {
		t.Fatalf("saw %d keys", seen)
	}
	// The keys a call site builds from a value.
	for _, key := range []string{
		"n.event_invite_accepted", "n.event_invite_declined",
		"n.booking_accepted", "n.booking_declined", "n.booking_cancelled",
		"n.press_verification_approved", "n.press_verification_rejected", "n.buyer_verification_approved", "n.buyer_verification_rejected",
		"n.accreditation_approved", "n.accreditation_declined",
		"noun.post", "noun.comment", "noun.reel", "noun.story", "noun.profile", "noun.message", "noun.live", "noun.event", "noun.conversation", "noun.ad", "noun.review", "noun.content",
		"ad.reason.not_fashion", "ad.reason.unsafe", "ad.reason.misleading", "ad.reason.prohibited_product", "ad.reason.text_policy", "ad.reason.low_quality",
		"n.client_consent_granted", "n.client_consent_declined", "n.client_consent_withdrawn",
		"n.event_starts_15", "n.event_starts_today", "n.event_starts_tomorrow", "n.event_starts_24h",
	} {
		if !Has(key) {
			t.Errorf("the catalog lacks %q", key)
		}
	}
}
