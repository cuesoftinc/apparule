package service

import (
	"context"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// adVatNigeriaBps is the VAT on ad sales to advertisers in Nigeria: 7.5%
// (C67). Advertisers elsewhere are zero-rated exports.
const adVatNigeriaBps = 750

const (
	adVatReasonNigeria = "VAT at 7.5% for advertisers in Nigeria"
	adVatReasonExport  = "Zero-rated export of services: advertiser outside Nigeria"
)

// adVatRule is the rate and the reason printed on the receipt for an
// advertiser in [country] (an ISO code or "Nigeria"). An advertiser with no
// country on the profile is treated as in Nigeria, where the platform is
// liable.
func adVatRule(country string) (bps int, reason string) {
	c := strings.ToUpper(strings.TrimSpace(country))
	if c == "" || c == "NG" || c == "NGA" || c == "NIGERIA" {
		return adVatNigeriaBps, adVatReasonNigeria
	}
	return 0, adVatReasonExport
}

// advertiserVat is the VAT rule for the account's profile country.
func advertiserVat(f *repository.AdvertiserFacts) (int, string) { return adVatRule(f.Country) }

// AdPreferences is GET /ads/preferences: what the viewer lets ads use.
func (s *Services) AdPreferences(ctx context.Context, p *Principal) (model.AdPreference, error) {
	if err := active(p); err != nil {
		return model.AdPreference{}, err
	}
	var out model.AdPreference
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		out, err = repository.AdPreferenceOf(ctx, tx, p.AccountID)
		return err
	})
	return out, err
}

// SetAdPreferences is PUT /ads/preferences: either control may be sent alone.
func (s *Services) SetAdPreferences(ctx context.Context, p *Principal, follows, location *bool) (model.AdPreference, error) {
	if err := active(p); err != nil {
		return model.AdPreference{}, err
	}
	if follows == nil && location == nil {
		return model.AdPreference{}, invalid("use_follows or use_location is required")
	}
	var out model.AdPreference
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		if out, err = repository.AdPreferenceOf(ctx, tx, p.AccountID); err != nil {
			return err
		}
		if follows != nil {
			out.UseFollows = *follows
		}
		if location != nil {
			out.UseLocation = *location
		}
		return repository.PutAdPreference(ctx, tx, p.AccountID, out)
	})
	return out, err
}
