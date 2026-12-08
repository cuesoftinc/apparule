package repository

import (
	"context"
	"errors"

	"github.com/jackc/pgx/v5"
)

// Why the fixed review code may not open the account at the review address.
// A marked account is never staff, seeded or linked to Google or Apple
// (account_review_is_plain), so those are not reasons.
const (
	ReviewRefusedNoAccount = "no_account" // nothing at the address: the review code never creates an account
	ReviewRefusedNotMarked = "not_marked" // an account the seed did not make for review
)

// ReviewAccountAt reads the account at a normalized address and says whether
// the fixed review code may sign it in: only the one account marked
// review_account. reason is "" when it may.
func ReviewAccountAt(ctx context.Context, tx pgx.Tx, email string) (accountID, reason string, err error) {
	var marked bool
	err = tx.QueryRow(ctx, `SELECT id::text, review_account FROM account WHERE lower(email) = lower($1)`, email).Scan(&accountID, &marked)
	switch err = translate(err); {
	case errors.Is(err, ErrNotFound):
		return "", ReviewRefusedNoAccount, nil
	case err != nil:
		return "", "", err
	case !marked:
		return accountID, ReviewRefusedNotMarked, nil
	}
	return accountID, "", nil
}

// ReviewAddressTaken reports whether an account that is not the review account
// holds the address: the review sign-in must not take it over.
func ReviewAddressTaken(ctx context.Context, tx pgx.Tx, email string) (bool, error) {
	var taken bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM account WHERE lower(email) = lower($1) AND NOT review_account)`, email).Scan(&taken)
	return taken, err
}

// ReviewAccount returns the id and address of the account marked
// review_account, or ErrNotFound.
func ReviewAccount(ctx context.Context, tx pgx.Tx) (id, email string, err error) {
	err = tx.QueryRow(ctx, `SELECT id::text, email FROM account WHERE review_account`).Scan(&id, &email)
	return id, email, translate(err)
}

// MarkReviewAccount marks an account as the review account; the database
// refuses a second one, a staff, seeded or linked account, and one whose
// designer profile holds payout details.
func MarkReviewAccount(ctx context.Context, tx pgx.Tx, accountID string) error {
	_, err := tx.Exec(ctx, `UPDATE account SET review_account = true WHERE id = $1`, accountID)
	return translate(err)
}
