package service_test

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// enableAdultDesigner gives the account a designer profile the way an adult gets one: it
// answers 18 and over, enables the profile, then goes back to the band it had. Designers are
// 18 and over, so a fixture designer that must be a minor, or unbanded, is one who lowered it.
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
	if rerr := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET age_band = $2, age_checked_at = $3 WHERE id = $1`, p.AccountID, band, checked)
		return err
	}); rerr != nil {
		return nil, rerr
	}
	return out, err
}
