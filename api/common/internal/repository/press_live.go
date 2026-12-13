package repository

import (
	"context"

	"github.com/jackc/pgx/v5"
)

// PressAdmitted is whether the account is verified press holding an approved pass for the event.
func PressAdmitted(ctx context.Context, tx pgx.Tx, accountID, eventID string) (bool, error) {
	var ok bool
	err := tx.QueryRow(ctx, `SELECT app_press_verified($1) AND EXISTS (
		SELECT 1 FROM press_accreditation WHERE event_id = $2 AND press_id = $1 AND state = 'approved')`, accountID, eventID).Scan(&ok)
	return ok, err
}
