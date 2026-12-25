package shipping

import (
	"strings"
	"testing"
)

func TestLiveSettingsResolveTheURLAsOpenDoes(t *testing.T) {
	for _, tc := range []struct {
		name string
		cfg  Config
		want string
	}{
		{"single carrier, no URL", Config{Carrier: "terminal"}, "SHIPPING_BASE_URL"},
		{"single carrier, live host", Config{Carrier: "terminal", BaseURL: "https://api.terminal.africa/v1/"}, "SHIPPING_BASE_URL"},
		{"two carriers ignore the shared URL", Config{Carrier: "terminal,fake", BaseURL: "https://sandbox.terminal.africa/v1"}, "SHIPPING_TERMINAL_BASE_URL"},
		{"dhl default", Config{Carrier: "dhl"}, "SHIPPING_BASE_URL"},
		{"dhl own live URL", Config{Carrier: "dhl,fake", With: map[string]Credentials{"dhl": {BaseURL: "https://express.api.dhl.com/mydhlapi"}}}, "SHIPPING_DHL_BASE_URL"},
	} {
		got := strings.Join(tc.cfg.LiveSettings(), "; ")
		if !strings.Contains(got, tc.want+" (") {
			t.Errorf("%s: %q, want %s", tc.name, got, tc.want)
		}
	}
	for _, ok := range []Config{
		{Carrier: "fake"},
		{Carrier: "terminal", BaseURL: "https://sandbox.terminal.africa/v1"},
		{Carrier: "terminal,dhl", With: map[string]Credentials{"terminal": {BaseURL: "https://sandbox.terminal.africa/v1"}, "dhl": {BaseURL: "https://express.api.sandbox.dhl.com/mydhlapi/test"}}},
	} {
		if got := ok.LiveSettings(); len(got) != 0 {
			t.Errorf("%+v: %v", ok, got)
		}
	}
}
