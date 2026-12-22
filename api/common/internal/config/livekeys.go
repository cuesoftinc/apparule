package config

import (
	"sort"
	"strings"
)

// liveKeyPrefixes start the live keys of Paystack (sk_live_, pk_live_), Stripe (sk_live_, rk_live_, pk_live_) and
// Terminal Africa (sk_live_). Test keys use _test_ in the same place.
var liveKeyPrefixes = []string{"sk_live_", "rk_live_", "pk_live_"}

// terminalLiveHost is the host Terminal Africa's adapter calls when no base URL is set.
const terminalLiveHost = "api.terminal.africa"

// liveKeysOutsideProduction names the settings that would move real money or book real shipments from a deployment
// that is not production: a live payment or shipping key, or the Terminal adapter on its default (live) URL. Staging
// once ran production's live shipping pair and was stopped from booking a paid pickup only by an empty wallet
// (22 Dec 2026). Values are never named, only settings. A self-hosted production sets APP_ENV=production.
func (c *Config) liveKeysOutsideProduction() []string {
	if c.Auth.Production {
		return nil
	}
	var out []string
	live := func(name, v string) {
		for _, p := range liveKeyPrefixes {
			if strings.HasPrefix(strings.TrimSpace(v), p) {
				out = append(out, name+" (a live key outside production; use the provider's test key, or set APP_ENV=production)")
				return
			}
		}
	}
	live("PAYSTACK_SECRET_KEY", c.Paystack.SecretKey)
	live("PAYSTACK_PUBLIC_KEY", c.Paystack.PublicKey)
	live("STRIPE_SECRET_KEY", c.Ads.Stripe.SecretKey)
	live("SHIPPING_API_KEY", c.Shipping.APIKey)
	names := make([]string, 0, len(c.Shipping.With))
	for name := range c.Shipping.With {
		names = append(names, name)
	}
	sort.Strings(names)
	for _, name := range names {
		live("SHIPPING_"+strings.ToUpper(name)+"_API_KEY", c.Shipping.With[name].APIKey)
	}
	for _, name := range strings.Split(c.Shipping.Carrier, ",") {
		if strings.TrimSpace(strings.ToLower(name)) != "terminal" {
			continue
		}
		base := c.Shipping.BaseURL
		if w, ok := c.Shipping.With["terminal"]; ok && w.BaseURL != "" {
			base = w.BaseURL
		}
		if base == "" || strings.Contains(strings.ToLower(base), terminalLiveHost) {
			out = append(out, "SHIPPING_BASE_URL (the terminal carrier would call its live API outside production; set its sandbox URL, or SHIPPING_CARRIER=fake)")
		}
	}
	return out
}
