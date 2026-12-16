package service_test

import (
	"context"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// enableAdultDesigner gives the account a designer profile the way an adult gets one: it
// answers 18 and over, enables the profile, then goes back to the band it had. Designers are
// 18 and over, so a fixture designer that must be a minor, or unbanded, is one who lowered it.
// testPayoutCountry is the country a new test designer lives in. A test with only Stripe configured
// (stripeOrders) moves it to the United States, whose designers are charged and paid in dollars.
var testPayoutCountry = "NG"

// testPayoutCurrency is the currency a designer in testPayoutCountry is paid in.
func testPayoutCurrency() string { return payoutCountryCurrency[testPayoutCountry] }

var payoutCountryCurrency = map[string]string{"NG": "NGN", "US": "USD"}

func enableAdultDesigner(s *service.Services, ctx context.Context, p *service.Principal, name, bio string) (*model.DesignerProfile, error) {
	var band *string
	var checked *time.Time
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		if err := tx.QueryRow(ctx, `SELECT age_band, age_checked_at FROM account WHERE id = $1`, p.AccountID).Scan(&band, &checked); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, `UPDATE account SET age_band = '18_plus' WHERE id = $1`, p.AccountID)
		return err
	}); err != nil {
		return nil, err
	}
	out, err := s.EnableDesigner(ctx, p, name, bio)
	// A designer is paid out in a currency read from the profile's country, so a test designer is in
	// Nigeria (Paystack, naira) unless the test runs with Stripe alone (see testPayoutCountry).
	if lerr := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET profile_location = coalesce(profile_location, jsonb_build_object('city', 'X', 'state', '', 'country', $2::text)) WHERE id = $1`, p.AccountID, testPayoutCountry)
		return err
	}); lerr != nil {
		return nil, lerr
	}
	if rerr := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET age_band = $2, age_checked_at = $3 WHERE id = $1`, p.AccountID, band, checked)
		return err
	}); rerr != nil {
		return nil, rerr
	}
	return out, err
}

// livesIn moves a test designer to a country, and so to the currency and provider its payouts use.
func livesIn(t *testing.T, e *env, p *service.Principal, country string) {
	t.Helper()
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET profile_location = jsonb_build_object('city', 'X', 'state', '', 'country', $2::text) WHERE id = $1`, p.AccountID, country)
		return err
	})
}
