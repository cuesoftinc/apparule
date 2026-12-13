package sms

import "testing"

func TestNormalizePhone(t *testing.T) {
	for in, want := range map[string]string{
		"+234 801 234 5678": "+2348012345678",
		"+1 (415) 555-0100": "+14155550100",
		" +447700900123 ":   "+447700900123",
	} {
		if got, ok := NormalizePhone(in); !ok || got != want {
			t.Errorf("%q = %q %v, want %q", in, got, ok, want)
		}
	}
	for _, in := range []string{"", "08012345678", "+0123456789", "+12", "+1234567890123456", "+23480abc12345"} {
		if got, ok := NormalizePhone(in); ok {
			t.Errorf("%q should be refused, got %q", in, got)
		}
	}
}
