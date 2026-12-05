package service

import (
	"context"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// AgeBandInput is PUT /me/age-band: the band from the Age and Parent Consent
// screen. The date of birth is never sent or stored (D72).
type AgeBandInput struct {
	Band          string `json:"band"`
	ParentConsent bool   `json:"parent_consent"`
}

// SetAgeBand records the account's band. 13_17 needs a parent's consent and can
// never be raised to 18_plus by the account itself; the other direction and a
// repeat are allowed, so a mistake is always safe to correct.
func (s *Services) SetAgeBand(ctx context.Context, p *Principal, in AgeBandInput) (*model.Account, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if in.Band != repository.AgeBand13to17 && in.Band != repository.AgeBand18Plus {
		return nil, invalid("band must be 13_17 or 18_plus")
	}
	if in.Band == repository.AgeBand13to17 && !in.ParentConsent {
		return nil, newErr(422, "parent_consent_required", "An account of 13 to 17 needs a parent's consent")
	}
	var out *model.Account
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		current, err := repository.AgeBandOf(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		if current == repository.AgeBand13to17 && in.Band == repository.AgeBand18Plus {
			return conflict("age_band_locked", "This band can't be raised from the account; contact support")
		}
		if err := repository.SetAgeBand(ctx, tx, p.AccountID, in.Band); err != nil {
			return err
		}
		out, err = repository.GetAccount(ctx, tx, p.AccountID)
		return err
	})
	return out, err
}
