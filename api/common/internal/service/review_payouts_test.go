package service

import (
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
)

// The review account holds payout details only on staging with a Paystack test key; every other pairing stays closed.
func TestReviewMoneyTestAllowedOnlyOnStagingWithATestKey(t *testing.T) {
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
		if got := reviewMoneyTestAllowed(c.env, c.key); got != c.want {
			t.Errorf("%s: reviewMoneyTestAllowed(%q, key) = %v, want %v", c.name, c.env, got, c.want)
		}
	}
}

// The review sign-up account may pay only where the one gate is open; selling stays refused everywhere.
func TestReviewSignUpPaysOnlyThroughTheGate(t *testing.T) {
	const email = "review-signup@example.com"
	cases := []struct {
		name, env, key string
		wantPayRefused bool
	}{
		{"staging with a test key", "staging", "sk_test_abc", false},
		{"staging with a live key", "staging", "sk_live_abc", true},
		{"production with a test key", "production", "sk_test_abc", true},
		{"production with a live key", "production", "sk_live_abc", true},
		{"development with a test key", "development", "sk_test_abc", true},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			t.Setenv("DD_ENV", c.env)
			cfg := &config.Config{}
			cfg.Auth.ReviewSignUpEmail = email
			cfg.Auth.ReviewSignUpCode = "135790"
			cfg.Paystack.SecretKey, cfg.Paystack.APIKey = c.key, c.key
			s := &Services{Config: cfg}
			p := &Principal{Email: email}
			if err := s.refuseReviewSignUp(p, reviewSignUpBuy); (err != nil) != c.wantPayRefused {
				t.Errorf("pay: refused = %v, want %v (%v)", err != nil, c.wantPayRefused, err)
			}
			for _, msg := range []string{reviewSignUpSell, reviewSignUpPayout, reviewSignUpDesigner} {
				if err := s.refuseReviewSignUp(p, msg); err == nil {
					t.Errorf("%q must stay refused", msg)
				}
			}
			if err := s.refuseReviewSignUp(&Principal{Email: "other@example.com"}, reviewSignUpBuy); err != nil {
				t.Errorf("another account is never refused here: %v", err)
			}
		})
	}
}
