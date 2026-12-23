package config

import (
	"sort"
	"strings"
)

// liveKeyPrefixes start the live keys of Paystack (sk_live_, pk_live_), Stripe (sk_live_, rk_live_, pk_live_) and
// Terminal Africa (sk_live_). Test keys use _test_ in the same place.
var liveKeyPrefixes = []string{"sk_live_", "rk_live_", "pk_live_"}

// liveKeysOutsideProduction names the settings that would move real money or book real shipments from a deployment
// that is not production: a live payment or shipping key, or a carrier adapter (Terminal, DHL) on its live API, resolved as shipping.Open resolves it. Staging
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
	if c.Paystack.APIKey != c.Paystack.SecretKey {
		live("PAYSTACK_API_KEY", c.Paystack.APIKey)
	}
	live("PAYSTACK_PUBLIC_KEY", c.Paystack.PublicKey)
	live("STRIPE_SECRET_KEY", c.Ads.Stripe.SecretKey)
	// Every shipping key is checked, used or not: a live key has no place in a deployment that is not production.
	live("SHIPPING_API_KEY", c.Shipping.APIKey)
	names := make([]string, 0, len(c.Shipping.With))
	for name := range c.Shipping.With {
		names = append(names, name)
	}
	sort.Strings(names)
	for _, name := range names {
		live("SHIPPING_"+strings.ToUpper(name)+"_API_KEY", c.Shipping.With[name].APIKey)
	}
	for _, setting := range c.Shipping.Adapters().LiveSettings() {
		out = append(out, setting+" outside production; use the carrier's sandbox URL and test key, or SHIPPING_CARRIER=fake")
	}
	return out
}
