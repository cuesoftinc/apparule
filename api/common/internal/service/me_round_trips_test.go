package service_test

import (
	"context"
	"sync/atomic"
	"testing"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// trips counts the round trips to the database: a statement run alone, a whole batch, or a statement prepared
// before it runs (none since repository.PoolConfig runs each statement in one trip).
type trips struct{ n atomic.Int64 }

func (t *trips) TracePrepareStart(ctx context.Context, _ *pgx.Conn, _ pgx.TracePrepareStartData) context.Context {
	t.n.Add(1)
	return ctx
}
func (t *trips) TracePrepareEnd(context.Context, *pgx.Conn, pgx.TracePrepareEndData) {}

func (t *trips) TraceQueryStart(ctx context.Context, _ *pgx.Conn, _ pgx.TraceQueryStartData) context.Context {
	t.n.Add(1)
	return ctx
}
func (t *trips) TraceQueryEnd(context.Context, *pgx.Conn, pgx.TraceQueryEndData) {}
func (t *trips) TraceBatchStart(ctx context.Context, _ *pgx.Conn, _ pgx.TraceBatchStartData) context.Context {
	t.n.Add(1)
	return ctx
}
func (t *trips) TraceBatchQuery(context.Context, *pgx.Conn, pgx.TraceBatchQueryData) {}
func (t *trips) TraceBatchEnd(context.Context, *pgx.Conn, pgx.TraceBatchEndData)     {}

// GET /me was 13 statements one after another (about 38 ms each on the staging database): the session check and the account are one trip each.
func TestMeReadsTheSessionAndTheAccountInTwoRoundTrips(t *testing.T) {
	e := srSetup(t)
	ada := e.user(t, "trips")
	cfg := e.s.DB.Pool.Config()
	count := &trips{}
	cfg.ConnConfig.Tracer = count
	pool, err := pgxpool.NewWithConfig(context.Background(), cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	e.s.DB = &repository.DB{Pool: pool}
	e.call(t, ada, "GET", "/api/v1/me", nil) // the first call prepares its statements
	count.n.Store(0)
	r := e.call(t, ada, "GET", "/api/v1/me", nil)
	if r.Status != 200 || r.json(t)["username"] == "" {
		t.Fatalf("me: %d %s", r.Status, r.Raw)
	}
	if n := count.n.Load(); n != 2 {
		t.Fatalf("GET /me made %d round trips, want 2", n)
	}
}
