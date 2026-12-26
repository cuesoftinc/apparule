package repository

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"
)

// TryOnWatch is a shopper's fit of one post still being made (migration 0145).
type TryOnWatch struct {
	AccountID    string
	PostID       string
	MeasuresHash string
}

// WatchTryOn watches the caller's fit of a post, named by its measures hash, or marks an open watch as asked for just
// now. A fit the shopper already has (the same hash, notified or received) is not watched again; a different fit of
// the post (new measurements or a new look) starts a new watch.
func WatchTryOn(ctx context.Context, tx pgx.Tx, accountID, postID, hash string) error {
	_, err := tx.Exec(ctx, `INSERT INTO try_on_watch (account_id, post_id, measures_hash) VALUES ($1, $2, $3)
		ON CONFLICT (account_id, post_id) DO UPDATE SET
			polled_at = now(),
			measures_hash = EXCLUDED.measures_hash,
			created_at = CASE WHEN try_on_watch.measures_hash = EXCLUDED.measures_hash THEN try_on_watch.created_at ELSE now() END,
			notified_at = CASE WHEN try_on_watch.measures_hash = EXCLUDED.measures_hash THEN try_on_watch.notified_at ELSE NULL END`,
		accountID, postID, hash)
	return err
}

// DoneTryOnWatch marks an open watch as done (the shopper has the fit) and reports whether it was open: of two that
// both see the fit ready, only the one that marked it tells the shopper.
func DoneTryOnWatch(ctx context.Context, tx pgx.Tx, accountID, postID string) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE try_on_watch SET notified_at = now()
		WHERE account_id = $1 AND post_id = $2 AND notified_at IS NULL`, accountID, postID)
	if err != nil {
		return false, err
	}
	return tag.RowsAffected() > 0, nil
}

// EndTryOnWatch removes a watch whose fit can no longer be made.
func EndTryOnWatch(ctx context.Context, tx pgx.Tx, accountID, postID string) error {
	_, err := tx.Exec(ctx, `DELETE FROM try_on_watch WHERE account_id = $1 AND post_id = $2`, accountID, postID)
	return err
}

// ClaimTryOnWatches drops the watches, done or not, started before expired, and claims at most limit open ones not
// asked for since quiet, oldest ask first: a claim marks them asked for now, and a watch another pass holds is
// skipped, so two passes never ask for the same fit (run with row-level security lifted: the sweep reads every
// account's).
func ClaimTryOnWatches(ctx context.Context, tx pgx.Tx, expired, quiet time.Time, limit int) (dropped int64, due []TryOnWatch, err error) {
	tag, err := tx.Exec(ctx, `DELETE FROM try_on_watch WHERE created_at < $1`, expired)
	if err != nil {
		return 0, nil, err
	}
	rows, err := tx.Query(ctx, `UPDATE try_on_watch SET polled_at = now()
		WHERE (account_id, post_id) IN (
			SELECT account_id, post_id FROM try_on_watch
			WHERE notified_at IS NULL AND polled_at < $1
			ORDER BY polled_at LIMIT $2
			FOR UPDATE SKIP LOCKED)
		RETURNING account_id::text, post_id::text, measures_hash`, quiet, limit)
	if err != nil {
		return 0, nil, err
	}
	due, err = pgx.CollectRows(rows, func(r pgx.CollectableRow) (TryOnWatch, error) {
		var w TryOnWatch
		return w, r.Scan(&w.AccountID, &w.PostID, &w.MeasuresHash)
	})
	return tag.RowsAffected(), due, err
}
