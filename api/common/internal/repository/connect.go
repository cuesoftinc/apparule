package repository

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"math/rand/v2"
	"net"
	"strings"
	"time"

	"github.com/jackc/pgx/v5/pgconn"
)

// ConnectPolicy is how long a service waits for its database at start. Cloud Run kills a revision whose startup
// probe has not passed in about 60 to 90 s, so a shared database that is full or slow to answer is waited for inside
// that window and the process exits only after it.
type ConnectPolicy struct {
	Window  time.Duration // the whole wait
	Attempt time.Duration // one try, a dial that hangs included
	Base    time.Duration // the first pause; it doubles up to Max, with jitter
	Max     time.Duration
}

// StartupConnect is the policy of every service's first connect.
var StartupConnect = ConnectPolicy{Window: 75 * time.Second, Attempt: 10 * time.Second, Base: time.Second, Max: 10 * time.Second}

// Retryable reports whether a failed connect is worth another try: no connection slot (53300), the server not yet
// accepting (57P03), a connection error class (08), a refused or timed out dial, or an attempt that ran out of time.
// A bad password, a missing database or a bad URL fail at once.
func Retryable(err error) bool {
	var pg *pgconn.PgError
	if errors.As(err, &pg) {
		return pg.Code == "53300" || pg.Code == "57P03" || strings.HasPrefix(pg.Code, "08")
	}
	var netErr net.Error
	return errors.As(err, &netErr) || errors.Is(err, context.DeadlineExceeded) || pgconn.SafeToRetry(err)
}

// pause is the wait before try n (1 for the first retry): Base doubled each time up to Max, then spread by up to a
// half either way so instances started together do not retry together.
func (p ConnectPolicy) pause(n int, jitter float64) time.Duration {
	d := p.Base
	for i := 1; i < n && d < p.Max; i++ {
		d *= 2
	}
	d = min(d, p.Max)
	return time.Duration(float64(d) * (0.5 + jitter))
}

// WaitReachable pings the database until it answers, retrying what Retryable allows inside the policy's window.
func (db *DB) WaitReachable(ctx context.Context, p ConnectPolicy) error {
	return p.run(ctx, db.Ping, func(ctx context.Context, d time.Duration) error {
		select {
		case <-time.After(d):
			return nil
		case <-ctx.Done():
			return ctx.Err()
		}
	}, rand.Float64, time.Now)
}

func (p ConnectPolicy) run(ctx context.Context, try func(context.Context) error, wait func(context.Context, time.Duration) error, jitter func() float64, now func() time.Time) error {
	start := now()
	for n := 1; ; n++ {
		tryCtx, cancel := context.WithTimeout(ctx, p.Attempt)
		err := try(tryCtx)
		cancel()
		if err == nil {
			return nil
		}
		if ctx.Err() != nil || !Retryable(err) {
			return err
		}
		d := p.pause(n, jitter())
		if now().Sub(start)+d > p.Window {
			return fmt.Errorf("the database did not answer in %s (%d attempts): %w", p.Window, n, err)
		}
		slog.Warn("database not reachable, retrying", "event", "db.connect_retry", "attempt", n, "retry_in", d.String(), "error", err)
		if err := wait(ctx, d); err != nil {
			return err
		}
	}
}
