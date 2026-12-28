package repository

import (
	"bytes"
	"context"
	"log/slog"
	"net"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgproto3"
)

// silentPostgres signs a client in and then never answers a statement.
func silentPostgres(t *testing.T) string {
	t.Helper()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = ln.Close() })
	go func() {
		for {
			c, err := ln.Accept()
			if err != nil {
				return
			}
			go func() {
				defer func() { _ = c.Close() }()
				b := pgproto3.NewBackend(c, c)
				if _, err := b.ReceiveStartupMessage(); err != nil {
					return
				}
				b.Send(&pgproto3.AuthenticationOk{})
				b.Send(&pgproto3.ReadyForQuery{TxStatus: 'I'})
				_ = b.Flush()
				for {
					if _, err := b.Receive(); err != nil {
						return
					}
				}
			}()
		}
	}()
	return "postgres://u@" + ln.Addr().String() + "/d?sslmode=disable&pool_max_conns=1"
}

func TestAVisitorsDatabaseCallGivesUpAndAJobsDoesNot(t *testing.T) {
	cfg, err := PoolConfig(silentPostgres(t))
	if err != nil {
		t.Fatal(err)
	}
	if cfg.ConnConfig.ConnectTimeout != connectTimeout {
		t.Fatalf("connect timeout %s", cfg.ConnConfig.ConnectTimeout)
	}
	limiter, ok := cfg.ConnConfig.Tracer.(*callLimiter)
	if !ok || limiter.limit != callLimit || limiter.acquire != acquireLimit || callLimit+acquireLimit > 10*time.Second {
		t.Fatalf("tracer %T", cfg.ConnConfig.Tracer)
	}
	limiter.limit, limiter.acquire = 200*time.Millisecond, 200*time.Millisecond
	db, err := openConfig(context.Background(), cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)

	visitor := WithCallLimit(context.Background())
	calls := map[string]func(context.Context) error{
		"transaction": func(ctx context.Context) error { return db.AsSystem(ctx, func(pgx.Tx) error { return nil }) },
		"batch": func(ctx context.Context) error {
			return db.AsSystemPipelined(ctx, func(b *pgx.Batch) { b.Queue("SELECT 1") }, func(pgx.BatchResults) error { return nil })
		},
	}
	for name, call := range calls {
		began := time.Now()
		if err := call(visitor); err == nil || time.Since(began) > 2*time.Second {
			t.Fatalf("%s: %v after %s, want an error at the limit", name, err, time.Since(began))
		}
		job, cancel := context.WithTimeout(context.Background(), time.Second)
		began = time.Now()
		if err := call(job); err == nil || time.Since(began) < 900*time.Millisecond {
			t.Fatalf("%s of a job: %v after %s, want its own deadline", name, err, time.Since(began))
		}
		cancel()
	}

	// The one connection is held: the wait for it ends too.
	held, err := db.Pool.Acquire(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	began := time.Now()
	if _, err := db.Pool.Acquire(visitor); err == nil || time.Since(began) > 2*time.Second {
		t.Fatalf("waiting for a connection: %v after %s", err, time.Since(began))
	}
	held.Release()
}

func TestPoolConfigKeepsTheURLsConnectTimeout(t *testing.T) {
	cfg, err := PoolConfig("postgres://u@127.0.0.1:1/d?connect_timeout=9")
	if err != nil || cfg.ConnConfig.ConnectTimeout != 9*time.Second {
		t.Fatalf("%v %v", cfg.ConnConfig.ConnectTimeout, err)
	}
}

func TestADatabaseThatCannotBeReachedIsNamedOnceAndARefusalIsNot(t *testing.T) {
	var logs bytes.Buffer
	old := slog.Default()
	slog.SetDefault(slog.New(slog.NewJSONHandler(&logs, nil)))
	t.Cleanup(func() { slog.SetDefault(old) })
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	addr := ln.Addr().String()
	_ = ln.Close()
	db, err := Open(context.Background(), "postgres://u@"+addr+"/d?sslmode=disable")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	for range 3 {
		if err := db.Pool.Ping(WithCallLimit(context.Background())); err == nil {
			t.Fatal("a closed port answered")
		}
	}
	if out := logs.String(); strings.Count(out, `"event":"database_unavailable"`) != 1 || !strings.Contains(out, `"reason":"refused"`) || strings.Contains(out, addr) {
		t.Fatalf("log lines:\n%s", out)
	}
	if r := noAnswerReason(&pgconn.PgError{Code: "23505"}); r != "" {
		t.Fatalf("a unique violation reads %q", r)
	}
	if r := noAnswerReason(&pgconn.PgError{Code: "57P03"}); r != "not_ready" {
		t.Fatalf("starting up reads %q", r)
	}
}
