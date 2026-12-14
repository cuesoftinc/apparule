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
		FROM outbox WHERE published_at IS NULL AND dead_at IS NULL`).Scan(&secs)
	return time.Duration(secs * float64(time.Second)), err
}

// GarmentGauge is the garment 3D requests the tryon worker has not answered:
// post garments and designer sketches still queued or processing.
type GarmentGauge struct {
	Open   int64
	Oldest time.Duration // since the oldest one was last sent; 0 when none is open
}

// OpenGarment3D reads GarmentGauge. A request is sent again on a requeue,
// which moves updated_at, so the age is how long the current request has
// waited, not how old the post is.
func OpenGarment3D(ctx context.Context, tx pgx.Tx) (GarmentGauge, error) {
	var g GarmentGauge
	var secs float64
	err := tx.QueryRow(ctx, `SELECT count(*), coalesce(extract(epoch FROM now() - min(updated_at)), 0)::float8 FROM (
		SELECT updated_at FROM post_garment3d WHERE status IN ('queued', 'processing')
		UNION ALL
		SELECT updated_at FROM designer_garment_sketch WHERE status IN ('queued', 'processing')) open`).Scan(&g.Open, &secs)
	g.Oldest = time.Duration(secs * float64(time.Second))
	return g, err
}

// MoneyGauge is one kind of payment outcome that needs a human and is
// not resolved: how many, and the age of the oldest.
type MoneyGauge struct {
	Attention string
	Count     int64
	Oldest    time.Duration
}

// UnresolvedMoneyOutcomes groups the unresolved payment outcomes by what they
// need (refund_needed, not_applied).
func UnresolvedMoneyOutcomes(ctx context.Context, tx pgx.Tx) ([]MoneyGauge, error) {
	rows, err := tx.Query(ctx, `SELECT attention, count(*), extract(epoch FROM now() - min(created_at))::float8
		FROM payment_outcome WHERE attention IS NOT NULL AND resolved_at IS NULL
		GROUP BY attention ORDER BY attention`)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*MoneyGauge, error) {
		var u MoneyGauge
		var secs float64
		if err := r.Scan(&u.Attention, &u.Count, &secs); err != nil {
			return nil, err
		}
		u.Oldest = time.Duration(secs * float64(time.Second))
		return &u, nil
	})
}
