package service

import "testing"

// The review account holds payout details only on staging with a Paystack test key; every other pairing stays closed.
func TestReviewPayoutsAllowedOnlyOnStagingWithATestKey(t *testing.T) {
	cases := []struct {
		name, env, key string
		want           bool
	}{
		{"staging with a test key", "staging", "sk_test_abc", true},
		{"staging with a test key and stray space", "staging", " sk_test_abc ", true},
		{"staging with a live key", "staging", "sk_live_abc", false},
		{"staging with no key", "staging", "", false},
		{"production with a test key", "production", "sk_test_abc", false},
		{"production with a live key", "production", "sk_live_abc", false},
		{"development with a test key", "development", "sk_test_abc", false},
		{"no environment with a test key", "", "sk_test_abc", false},
	}
	for _, c := range cases {
		if got := reviewPayoutsAllowed(c.env, c.key); got != c.want {
			t.Errorf("%s: reviewPayoutsAllowed(%q, key) = %v, want %v", c.name, c.env, got, c.want)
		}
	}
}
