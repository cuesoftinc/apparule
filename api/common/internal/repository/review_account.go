package repository

import (
	"context"
	"errors"

	"github.com/jackc/pgx/v5"
)

// Why the fixed review code may not open the account at the review address.
const (
	ReviewRefusedNoAccount = "no_account" // nothing at the address: the review code never creates an account
	ReviewRefusedNotMarked = "not_marked" // an account the seed did not make for review
	ReviewRefusedStaff     = "staff"
	ReviewRefusedLinked    = "linked" // linked to Google or Apple
	ReviewRefusedSeeded    = "seeded" // an inert seed account
)

// ReviewAccountAt reads the account at a normalized address and says whether
// the fixed review code may sign it in: only the one account marked
// review_account, plain (not staff, not seeded, not linked to Google or Apple).
// reason is "" when it may.
func ReviewAccountAt(ctx context.Context, tx pgx.Tx, email string) (accountID, reason string, err error) {
	var marked, staff, linked, seeded bool
	err = tx.QueryRow(ctx, `SELECT id::text, review_account, is_staff, google_sub IS NOT NULL OR apple_sub IS NOT NULL, seed_set IS NOT NULL
		FROM account WHERE lower(email) = lower($1)`, email).Scan(&accountID, &marked, &staff, &linked, &seeded)
	switch err = translate(err); {
	case errors.Is(err, ErrNotFound):
		return "", ReviewRefusedNoAccount, nil
	case err != nil:
		return "", "", err
	case !marked:
		return accountID, ReviewRefusedNotMarked, nil
	case staff:
		return accountID, ReviewRefusedStaff, nil
	case linked:
		return accountID, ReviewRefusedLinked, nil
	case seeded:
		return accountID, ReviewRefusedSeeded, nil
	}
	return accountID, "", nil
}

// ReviewAccount returns the id and address of the account marked
// review_account, or ErrNotFound.
func ReviewAccount(ctx context.Context, tx pgx.Tx) (id, email string, err error) {
	err = tx.QueryRow(ctx, `SELECT id::text, email FROM account WHERE review_account`).Scan(&id, &email)
	return id, email, translate(err)
}

// MarkReviewAccount marks an account as the review account; the database
// refuses a second one, a staff, seeded or linked account.
func MarkReviewAccount(ctx context.Context, tx pgx.Tx, accountID string) error {
	_, err := tx.Exec(ctx, `UPDATE account SET review_account = true WHERE id = $1`, accountID)
	return translate(err)
}
