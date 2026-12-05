package auth

import (
	"strings"
	"testing"
)

func TestEmailCodeShapeAndHash(t *testing.T) {
	seen := map[string]bool{}
	for range 200 {
		c, err := NewEmailCode()
		if err != nil || !IsCodeShape(c) {
			t.Fatalf("code %q err %v", c, err)
		}
		seen[c] = true
	}
	if len(seen) < 150 {
		t.Fatalf("only %d distinct codes in 200 draws", len(seen))
	}
	h := HashEmailCode("secret", "A@Example.com ", "123456")
	if h == "123456" || len(h) != 64 {
		t.Fatalf("hash = %q", h)
	}
	if !EmailCodeMatches("secret", "a@example.com", "123456", h) {
		t.Fatal("hash must ignore address case and spacing")
	}
	for name, ok := range map[string]bool{
		"wrong code":   EmailCodeMatches("secret", "a@example.com", "123457", h),
		"wrong secret": EmailCodeMatches("other", "a@example.com", "123456", h),
		"other email":  EmailCodeMatches("secret", "b@example.com", "123456", h),
	} {
		if ok {
			t.Errorf("%s matched", name)
		}
	}
}

func TestValidEmailAndCodeShape(t *testing.T) {
	for _, e := range []string{"a@example.com", "first.last+tag@sub.example.co"} {
		if !ValidEmail(e) {
			t.Errorf("%q rejected", e)
		}
	}
	for _, e := range []string{"", "a", "a@", "@example.com", "a@example", "Ada <a@example.com>", "a b@example.com", "a@example.com\r\nBcc: x@y.z"} {
		if ValidEmail(e) {
			t.Errorf("%q accepted", e)
		}
	}
	for c, want := range map[string]bool{"123456": true, "12345": false, "1234567": false, "12345a": false, "١٢٣٤٥٦": false, " 12345": false} {
		if IsCodeShape(c) != want {
			t.Errorf("IsCodeShape(%q) != %v", c, want)
		}
	}
}

func TestEmailBindingShapeAndHash(t *testing.T) {
	good := strings.Repeat("a", 43)
	for b, want := range map[string]bool{
		good: true, strings.Repeat("A-_9", 10) + "abc": true,
		"": false, good[:42]: false, good + "a": false, good[:42] + "=": false, good[:42] + " ": false, good[:42] + "é": false,
	} {
		if ValidEmailBinding(b) != want {
			t.Errorf("ValidEmailBinding(%q) != %v", b, want)
		}
	}
	h := HashEmailBinding("secret", "A@Example.com ", good)
	if len(h) != 64 || h != HashEmailBinding("secret", "a@example.com", good) {
		t.Fatalf("hash = %q; it must ignore address case and spacing", h)
	}
	for name, other := range map[string]string{
		"other binding": HashEmailBinding("secret", "a@example.com", strings.Repeat("b", 43)),
		"other secret":  HashEmailBinding("other", "a@example.com", good),
		"other email":   HashEmailBinding("secret", "b@example.com", good),
		"a code hash":   HashEmailCode("secret", "a@example.com", good),
	} {
		if other == h {
			t.Errorf("%s hashed the same", name)
		}
	}
}
