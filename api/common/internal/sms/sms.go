// Package sms is the seam to the text-message provider that delivers phone
// sign-in codes. No provider is wired yet: the service runs with a nil Sender
// and phone sign-in answers phone_unavailable until the owner picks one.
package sms

import (
	"context"
	"strings"
)

// Sender delivers one text message to an E.164 number.
type Sender interface {
	Send(ctx context.Context, to, text string) error
}

// NormalizePhone turns what a person typed into E.164 ("+2348012345678"):
// digits after a leading plus, 8 to 15 of them, the first not zero. Anything
// else is not a number this service signs in.
func NormalizePhone(raw string) (string, bool) {
	s := strings.TrimSpace(raw)
	if !strings.HasPrefix(s, "+") {
		return "", false
	}
	var b strings.Builder
	b.WriteByte('+')
	for _, r := range s[1:] {
		switch {
		case r >= '0' && r <= '9':
			b.WriteRune(r)
		case r == ' ' || r == '-' || r == '(' || r == ')' || r == '.':
		default:
			return "", false
		}
	}
	out := b.String()
	if len(out) < 9 || len(out) > 16 || out[1] == '0' {
		return "", false
	}
	return out, true
}
