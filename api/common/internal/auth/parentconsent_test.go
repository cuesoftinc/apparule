package auth

import (
	"encoding/base64"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"
)

func TestConsentLinkRoundTripsAndIsStable(t *testing.T) {
	id := uuid.NewString()
	exp := time.Unix(1_900_000_000, 0).UTC()
	tok, err := SignConsentLink("secret", id, exp)
	if err != nil {
		t.Fatal(err)
	}
	again, _ := SignConsentLink("secret", id, exp)
	if again != tok {
		t.Fatal("a reminder must carry the same link")
	}
	gotID, gotExp, err := OpenConsentLink("secret", tok)
	if err != nil || gotID != id || !gotExp.Equal(exp) {
		t.Fatalf("round trip: %v %v %v", gotID, gotExp, err)
	}
}

// Nobody without the server secret can make or alter a link.
func TestConsentLinkRefusesEveryForgery(t *testing.T) {
	id := uuid.NewString()
	exp := time.Unix(1_900_000_000, 0).UTC()
	tok, _ := SignConsentLink("secret", id, exp)
	raw, _ := base64.RawURLEncoding.DecodeString(tok)

	other, _ := SignConsentLink("another-secret", id, exp)
	later, _ := SignConsentLink("another-secret", id, exp.Add(time.Hour))
	flipID := append([]byte(nil), raw...)
	flipID[0] ^= 1
	flipExp := append([]byte(nil), raw...)
	flipExp[20] ^= 1
	flipMAC := append([]byte(nil), raw...)
	flipMAC[len(flipMAC)-1] ^= 1
	forged := map[string]string{
		"signed with another secret":  other,
		"expiry pushed, other secret": later,
		"request id changed":          base64.RawURLEncoding.EncodeToString(flipID),
		"expiry changed":              base64.RawURLEncoding.EncodeToString(flipExp),
		"signature changed":           base64.RawURLEncoding.EncodeToString(flipMAC),
		"truncated":                   tok[:len(tok)-2],
		"empty":                       "",
		"not base64":                  "!!!!" + tok[4:],
		"too long":                    tok + tok + tok,
		"unsigned payload":            base64.RawURLEncoding.EncodeToString(raw[:24]),
	}
	for name, f := range forged {
		if _, _, err := OpenConsentLink("secret", f); !errors.Is(err, ErrConsentLinkInvalid) {
			t.Errorf("%s: opened (%v)", name, err)
		}
	}
}
