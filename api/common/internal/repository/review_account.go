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
	TouchAuth(tx, accountID)
	_, err := tx.Exec(ctx, `UPDATE account SET review_account = true WHERE id = $1`, accountID)
	return translate(err)
}

// Why the fixed review sign-up code may not open the account at the sign-up address.
const (
	ReviewSignUpRefusedStaff    = "staff"    // staff never sign in with a fixed code
	ReviewSignUpRefusedReview   = "review"   // the store review account has its own address and code
	ReviewSignUpRefusedLinked   = "linked"   // linked to Google or Apple: that sign-in is its own
	ReviewSignUpRefusedDesigner = "designer" // a designer, who may hold payout details and sell
	ReviewSignUpRefusedPayout   = "payout"   // payout details on file
)

// ReviewSignUpAccountAt reads the account at the normalized review sign-up
// address, if any, and says whether the fixed sign-up code may open it: only a
// plain shopper account (or none yet, which the sign-in then creates). reason
// is "" when it may; accountID is "" when nothing holds the address.
func ReviewSignUpAccountAt(ctx context.Context, tx pgx.Tx, email string) (accountID, reason string, err error) {
	var staff, review, linked, designer, payout bool
	err = tx.QueryRow(ctx, `SELECT a.id::text, a.is_staff, a.review_account, (a.google_sub IS NOT NULL OR a.apple_sub IS NOT NULL),
			EXISTS (SELECT 1 FROM designer_profile d WHERE d.account_id = a.id AND d.kind = 'designer'),
			EXISTS (SELECT 1 FROM designer_profile d WHERE d.account_id = a.id
				AND (d.payout_attempt_id IS NOT NULL OR d.recipient_code IS NOT NULL OR d.kyc_state <> 'none'))
		FROM account a WHERE lower(a.email) = lower($1)`, email).Scan(&accountID, &staff, &review, &linked, &designer, &payout)
	switch err = translate(err); {
	case errors.Is(err, ErrNotFound):
		return "", "", nil
	case err != nil:
		return "", "", err
	case staff:
		return accountID, ReviewSignUpRefusedStaff, nil
	case review:
		return accountID, ReviewSignUpRefusedReview, nil
	case linked:
		return accountID, ReviewSignUpRefusedLinked, nil
	case payout:
		return accountID, ReviewSignUpRefusedPayout, nil
	case designer:
		return accountID, ReviewSignUpRefusedDesigner, nil
	}
	return accountID, "", nil
}

// Why the fixed test designer code may not open the account at the test designer address.
const (
	TestDesignerRefusedStaff  = "staff"  // staff never sign in with a fixed code
	TestDesignerRefusedReview = "review" // the store review account has its own address and code
	TestDesignerRefusedLinked = "linked" // linked to Google or Apple: that sign-in is its own
)

// TestDesignerAccountAt reads the account at the normalized test designer address, if any, and says whether the
// fixed code may open it: any account but staff, the review account or a linked one (or none yet, which the
// sign-in then creates). Unlike the review sign-up account it may become a designer and hold payout details.
func TestDesignerAccountAt(ctx context.Context, tx pgx.Tx, email string) (accountID, reason string, err error) {
	var staff, review, linked bool
	err = tx.QueryRow(ctx, `SELECT id::text, is_staff, review_account, (google_sub IS NOT NULL OR apple_sub IS NOT NULL)
		FROM account WHERE lower(email) = lower($1)`, email).Scan(&accountID, &staff, &review, &linked)
	switch err = translate(err); {
	case errors.Is(err, ErrNotFound):
		return "", "", nil
	case err != nil:
		return "", "", err
	case staff:
		return accountID, TestDesignerRefusedStaff, nil
	case review:
		return accountID, TestDesignerRefusedReview, nil
	case linked:
		return accountID, TestDesignerRefusedLinked, nil
	}
	return accountID, "", nil
}
