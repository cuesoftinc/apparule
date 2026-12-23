package repository

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"
)

// TryOnWatch is a shopper's fit of one post still being made (migration 0145).
type TryOnWatch struct {
	AccountID string
	PostID    string
}

// WatchTryOn starts the caller's watch of a post's fit, or marks an open one as asked for just now.
func WatchTryOn(ctx context.Context, tx pgx.Tx, accountID, postID string) error {
	_, err := tx.Exec(ctx, `INSERT INTO try_on_watch (account_id, post_id) VALUES ($1, $2)
		ON CONFLICT (account_id, post_id) DO UPDATE SET polled_at = now()`, accountID, postID)
	return err
}

// TouchTryOnWatch marks an open watch as asked for just now; a watch that has ended stays ended.
func TouchTryOnWatch(ctx context.Context, tx pgx.Tx, accountID, postID string) error {
	_, err := tx.Exec(ctx, `UPDATE try_on_watch SET polled_at = now() WHERE account_id = $1 AND post_id = $2`, accountID, postID)
	return err
}

// EndTryOnWatch removes the watch and reports whether there was one: of two passes that both see the fit ready,
// only the one that removed it notifies.
func EndTryOnWatch(ctx context.Context, tx pgx.Tx, accountID, postID string) (bool, error) {
	tag, err := tx.Exec(ctx, `DELETE FROM try_on_watch WHERE account_id = $1 AND post_id = $2`, accountID, postID)
	if err != nil {
		return false, err
	}
	return tag.RowsAffected() > 0, nil
}

// DueTryOnWatches drops the watches started before expired and lists, oldest ask first, at most limit not asked for
// since quiet (run with row-level security lifted: the sweep reads every account's).
func DueTryOnWatches(ctx context.Context, tx pgx.Tx, expired, quiet time.Time, limit int) (dropped int64, due []TryOnWatch, err error) {
	tag, err := tx.Exec(ctx, `DELETE FROM try_on_watch WHERE created_at < $1`, expired)
	if err != nil {
		return 0, nil, err
	}
	rows, err := tx.Query(ctx, `SELECT account_id::text, post_id::text FROM try_on_watch
		WHERE polled_at < $1 ORDER BY polled_at LIMIT $2`, quiet, limit)
	if err != nil {
		return 0, nil, err
	}
	due, err = pgx.CollectRows(rows, func(r pgx.CollectableRow) (TryOnWatch, error) {
		var w TryOnWatch
		return w, r.Scan(&w.AccountID, &w.PostID)
	})
	return tag.RowsAffected(), due, err
}
