package service_test

import (
	"context"
	"testing"

	"github.com/jackc/pgx/v5"
)

// Designers are 18 and over: the role and every payout path refuse a 13 to 17
// account (or one with no band) with 403 forbidden, details.reason age_band, as Live and Ads do.
func TestDesignerRoleAndPayoutsAreEighteenAndOver(t *testing.T) {
	e := socialSetup(t)
	teen := e.shopper(t, "teen")
	unanswered := e.shopper(t, "unanswered")
	e.band(t, teen, "13_17")
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET parent_consent_state = 'approved' WHERE id = $1`, teen.AccountID)
		return err
	})
	refused := func(what string, r reply) {
		t.Helper()
		if r.Status != 403 || r.detail(t, "reason") != "age_band" {
			t.Fatalf("%s: %d %s", what, r.Status, r.Body)
		}
	}
	body := map[string]any{"display_name": "Teen Designs"}
	refused("upgrade, 13 to 17", e.call(t, teen, "POST", "/designer-profile", body))
	refused("upgrade, no band", e.call(t, unanswered, "POST", "/designer-profile", body))
	if r := e.call(t, teen, "GET", "/me", nil); r.Status != 200 || r.json(t)["designer"].(map[string]any)["enabled"] != false {
		t.Fatalf("no profile was made: %d %s", r.Status, r.Body)
	}

	// A designer profile that predates the rule (or whose owner lowered the band) cannot touch payouts.
	old := e.designer(t, "old", false)
	refused("bank account", e.call(t, old, "POST", "/designer/payout-account", map[string]any{"bank_code": "058", "account_number": "0123456789"}))
	refused("connect onboarding", e.call(t, old, "POST", "/designer/payout-account/connect", map[string]any{}))
	refused("connect dashboard", e.call(t, old, "POST", "/designer/payout-account/connect/dashboard", nil))

	adult := e.shopper(t, "adult")
	e.band(t, adult, "18_plus")
	if r := e.call(t, adult, "POST", "/designer-profile", body); r.Status != 200 && r.Status != 201 {
		t.Fatalf("an adult upgrades: %d %s", r.Status, r.Body)
	}
}
