package config

import (
	"strings"
	"testing"
)

// liveEnv is a loadable kafka config with no provider keys, outside production unless env says otherwise.
func liveEnv(t *testing.T, env string) {
	t.Helper()
	busEnv(t)
	t.Setenv("KAFKA_BROKERS", "a:9092")
	t.Setenv("DD_ENV", env)
	t.Setenv("APP_ENV", "")
	for _, k := range []string{"PAYSTACK_SECRET_KEY", "PAYSTACK_PUBLIC_KEY", "STRIPE_SECRET_KEY", "SHIPPING_CARRIER",
		"SHIPPING_API_KEY", "SHIPPING_BASE_URL", "SHIPPING_TERMINAL_API_KEY", "SHIPPING_TERMINAL_BASE_URL", "SHIPPING_DHL_BASE_URL", "SHIPPING_API_SECRET", "SHIPPING_ACCOUNT_NUMBER"} {
		t.Setenv(k, "")
	}
}

func TestStagingRefusesLiveKeysAndTheLiveTerminalURL(t *testing.T) {
	for name, set := range map[string]map[string]string{
		"PAYSTACK_SECRET_KEY":       {"PAYSTACK_SECRET_KEY": "sk_live_x"},                                                                                                                // pragma: allowlist secret
		"PAYSTACK_PUBLIC_KEY":       {"PAYSTACK_PUBLIC_KEY": "pk_live_x"},                                                                                                                // pragma: allowlist secret
		"STRIPE_SECRET_KEY":         {"STRIPE_SECRET_KEY": "rk_live_x"},                                                                                                                  // pragma: allowlist secret
		"SHIPPING_API_KEY":          {"SHIPPING_CARRIER": "fake", "SHIPPING_API_KEY": "sk_live_x"},                                                                                       // pragma: allowlist secret
		"SHIPPING_TERMINAL_API_KEY": {"SHIPPING_CARRIER": "terminal,fake", "SHIPPING_TERMINAL_API_KEY": "sk_live_x", "SHIPPING_TERMINAL_BASE_URL": "https://sandbox.terminal.africa/v1"}, // pragma: allowlist secret
		"SHIPPING_BASE_URL":         {"SHIPPING_CARRIER": "terminal", "SHIPPING_API_KEY": "sk_test_x"},                                                                                   // pragma: allowlist secret
		// With two carriers the shared SHIPPING_BASE_URL is not terminal's, so terminal would still call its live default.
		"SHIPPING_TERMINAL_BASE_URL": {"SHIPPING_CARRIER": "terminal,fake", "SHIPPING_BASE_URL": "https://sandbox.terminal.africa/v1", "SHIPPING_TERMINAL_API_KEY": "t_x"}, // pragma: allowlist secret
		"SHIPPING_DHL_BASE_URL":      {"SHIPPING_CARRIER": "DHL ,fake", "SHIPPING_DHL_API_KEY": "k"},                                                                       // pragma: allowlist secret
	} {
		t.Run(name, func(t *testing.T) {
			liveEnv(t, "staging")
			for k, v := range set {
				t.Setenv(k, v)
			}
			_, err := Load()
			if err == nil || !strings.Contains(err.Error(), name+" (") {
				t.Fatalf("staging with %v started: %v", set, err)
			}
			if strings.Contains(err.Error(), "_live_x") {
				t.Fatalf("the error printed a value: %v", err)
			}
		})
	}
}

func TestStagingStartsWithTestKeysTheFakeCarrierOrTheTerminalSandbox(t *testing.T) {
	for _, set := range []map[string]string{
		{"PAYSTACK_SECRET_KEY": "sk_test_x", "STRIPE_SECRET_KEY": "sk_test_x", "SHIPPING_CARRIER": "fake"},                           // pragma: allowlist secret
		{"SHIPPING_CARRIER": "terminal", "SHIPPING_API_KEY": "sk_test_x", "SHIPPING_BASE_URL": "https://sandbox.terminal.africa/v1"}, // pragma: allowlist secret
	} {
		liveEnv(t, "staging")
		for k, v := range set {
			t.Setenv(k, v)
		}
		if _, err := Load(); err != nil {
			t.Fatalf("staging with %v refused: %v", set, err)
		}
	}
}

func TestProductionKeepsItsLiveKeysAndTheLiveTerminalURL(t *testing.T) {
	liveEnv(t, "production")
	t.Setenv("PAYSTACK_SECRET_KEY", "sk_live_x") // pragma: allowlist secret
	t.Setenv("STRIPE_SECRET_KEY", "sk_live_x")   // pragma: allowlist secret
	t.Setenv("SHIPPING_CARRIER", "terminal")
	t.Setenv("SHIPPING_API_KEY", "sk_live_x") // pragma: allowlist secret
	if _, err := Load(); err != nil {
		t.Fatalf("production refused its live keys: %v", err)
	}
}
