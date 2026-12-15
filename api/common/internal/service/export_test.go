package service

import (
	"context"

	"github.com/jackc/pgx/v5"
)

// AsForTest runs fn through `as`, the path every service call takes, and lets it note strangers.
func (s *Services) AsForTest(ctx context.Context, p *Principal, fn func(tx pgx.Tx, note func(ids ...string)) error) error {
	return s.as(ctx, p, func(tx pgx.Tx) error { return fn(tx, func(ids ...string) { s.noteStrangers(tx, ids...) }) })
}
