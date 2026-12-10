package repository

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"
)

// OutboxOldestUnpublished is the age of the oldest outbox row not yet sent to
// Kafka, and 0 when none waits (system-design.md §9.3).
func OutboxOldestUnpublished(ctx context.Context, tx pgx.Tx) (time.Duration, error) {
	var secs float64
	err := tx.QueryRow(ctx, `SELECT coalesce(extract(epoch FROM now() - min(created_at)), 0)::float8
		FROM outbox WHERE published_at IS NULL`).Scan(&secs)
	return time.Duration(secs * float64(time.Second)), err
}

// UnresolvedMoney is one kind of payment outcome that needs a human and is
// not resolved: how many, and the age of the oldest.
type UnresolvedMoney struct {
	Attention string
	Count     int64
	Oldest    time.Duration
}

// UnresolvedMoneyOutcomes groups the unresolved payment outcomes by what they
// need (refund_needed, not_applied).
func UnresolvedMoneyOutcomes(ctx context.Context, tx pgx.Tx) ([]UnresolvedMoney, error) {
	rows, err := tx.Query(ctx, `SELECT attention, count(*), extract(epoch FROM now() - min(created_at))::float8
		FROM payment_outcome WHERE attention IS NOT NULL AND resolved_at IS NULL
		GROUP BY attention ORDER BY attention`)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*UnresolvedMoney, error) {
		var u UnresolvedMoney
		var secs float64
		if err := r.Scan(&u.Attention, &u.Count, &secs); err != nil {
			return nil, err
		}
		u.Oldest = time.Duration(secs * float64(time.Second))
		return &u, nil
	})
}
