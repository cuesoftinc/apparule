package service

import (
	"context"
	"fmt"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// SetStaff grants or revokes the staff flag of the account with this email
// (the jobs command's `staff grant|revoke`). It takes effect on the account's
// next request. An unknown email is repository.ErrNotFound; a review account
// cannot be staff (the table's CHECK refuses it). changed is false when the
// account already had the flag as asked.
func (s *Services) SetStaff(ctx context.Context, email string, staff bool) (accountID string, changed bool, err error) {
	email = strings.TrimSpace(email)
	if email == "" {
		return "", false, fmt.Errorf("an email is required")
	}
	err = s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		accountID, changed, err = repository.SetStaff(ctx, tx, email, staff)
		return err
	})
	return accountID, changed, err
}
