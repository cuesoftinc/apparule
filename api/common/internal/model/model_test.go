package model

import "testing"

func TestSignInMethodFor(t *testing.T) {
	cases := []struct {
		name      string
		googleSub string
		apple     bool
		want      string
	}{
		{"google subject", "g-123", false, SignInGoogle},
		{"apple subject", "", true, SignInApple},
		{"email code only", "", false, SignInEmail},
		{"google wins when both are linked", "g-123", true, SignInGoogle},
	}
	for _, c := range cases {
		if got := SignInMethodFor(c.googleSub, c.apple); got != c.want {
			t.Errorf("%s: got %q, want %q", c.name, got, c.want)
		}
	}
}
