package repository

import (
	"context"
	"errors"
	"net"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgconn"
)

func TestConnectRetriesWhatMightPassAndStopsOnWhatWillNot(t *testing.T) {
	p := ConnectPolicy{Window: 30 * time.Second, Attempt: time.Second, Base: time.Second, Max: 4 * time.Second}
	var waits []time.Duration
	clock := time.Unix(0, 0)
	wait := func(_ context.Context, d time.Duration) error {
		waits = append(waits, d)
		clock = clock.Add(d)
		return nil
	}
	steady := func() float64 { return 0.5 }
	now := func() time.Time { return clock }

	// No connection slot, then a dial timeout, then it answers: three tries, pauses doubling to the cap.
	errs := []error{&pgconn.PgError{Code: "53300"}, &net.OpError{Op: "dial", Err: context.DeadlineExceeded}, nil}
	tries := 0
	if err := p.run(context.Background(), func(context.Context) error { tries++; return errs[tries-1] }, wait, steady, now); err != nil || tries != 3 {
		t.Fatalf("tries = %d, err = %v; want 3 tries and no error", tries, err)
	}
	if len(waits) != 2 || waits[0] != time.Second || waits[1] != 2*time.Second {
		t.Fatalf("pauses = %v; want 1s then 2s", waits)
	}
	if got := p.pause(9, 1); got > 6*time.Second {
		t.Fatalf("pause = %s; want at most 1.5 times the %s cap", got, p.Max)
	}

	// A wrong password is not retried; a database that never answers gives up inside the window.
	tries, waits, clock = 0, nil, time.Unix(0, 0)
	if err := p.run(context.Background(), func(context.Context) error { tries++; return &pgconn.PgError{Code: "28P01"} }, wait, steady, now); tries != 1 || err == nil {
		t.Fatalf("a bad password was tried %d times", tries)
	}
	tries, waits, clock = 0, nil, time.Unix(0, 0)
	err := p.run(context.Background(), func(context.Context) error { tries++; return &pgconn.PgError{Code: "53300"} }, wait, steady, now)
	var pg *pgconn.PgError
	if !errors.As(err, &pg) || tries < 3 || tries > 30 {
		t.Fatalf("a full database: %d tries, err = %v", tries, err)
	}
}
