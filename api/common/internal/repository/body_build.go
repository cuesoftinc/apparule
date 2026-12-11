package repository

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"
)

// BodyBuildRow is the 3D body build a customer last asked for.
type BodyBuildRow struct {
	Key         string
	Status      string
	Reason      string
	RequestedAt time.Time
	UpdatedAt   time.Time
}

// GetBodyBuild reads the customer's build; nil when none.
func GetBodyBuild(ctx context.Context, tx pgx.Tx, customerID string) (*BodyBuildRow, error) {
	var b BodyBuildRow
	err := tx.QueryRow(ctx, `SELECT key, status, coalesce(reason, ''), requested_at, updated_at FROM body_build WHERE customer_id = $1`, customerID).
		Scan(&b.Key, &b.Status, &b.Reason, &b.RequestedAt, &b.UpdatedAt)
	if err == pgx.ErrNoRows {
		return nil, nil
	}
	return &b, err
}

// QueueBodyBuild records a build of key as building and reports whether this call started it: a build of the same key that is
// building (for less than stale) or failed (for less than retry) is left as it is.
func QueueBodyBuild(ctx context.Context, tx pgx.Tx, accountID, customerID, key string, stale, retry time.Duration) (bool, error) {
	tag, err := tx.Exec(ctx, `INSERT INTO body_build (customer_id, account_id, key, status) VALUES ($1, $2, $3, 'building')
		ON CONFLICT (customer_id) DO UPDATE SET key = EXCLUDED.key, status = 'building', reason = NULL, requested_at = now(), updated_at = now()
		WHERE body_build.key <> EXCLUDED.key
			OR (body_build.status = 'failed' AND body_build.updated_at < now() - make_interval(secs => $5))
			OR (body_build.status = 'building' AND body_build.requested_at < now() - make_interval(secs => $4))`,
		customerID, accountID, key, stale.Seconds(), retry.Seconds())
	return tag.RowsAffected() == 1, err
}

// FinishBodyBuild settles the build of key: a finished one is deleted, a failed one keeps its reason. A result for a key the
// customer has since replaced changes nothing.
func FinishBodyBuild(ctx context.Context, tx pgx.Tx, customerID, key string, ready bool, reason string) error {
	if ready {
		_, err := tx.Exec(ctx, `DELETE FROM body_build WHERE customer_id = $1 AND key = $2 AND status = 'building'`, customerID, key)
		return err
	}
	_, err := tx.Exec(ctx, `UPDATE body_build SET status = 'failed', reason = $3, updated_at = now() WHERE customer_id = $1 AND key = $2 AND status = 'building'`,
		customerID, key, reason)
	return err
}
