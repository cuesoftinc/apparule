// Package repository is the only code that talks to Postgres (S-3: api/common
// is its sole client). Every statement runs inside a transaction that is
// either scoped to one account, so row-level security keeps the vault,
// orders and notifications to their owners (S-11), or explicitly marked as a
// system operation (sign-in, consumers, sweeps, moderation).
package repository

import (
	"context"
	"errors"
	"regexp"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
)

// ErrNotFound is returned for missing rows, including rows that belong to
// someone else (cross-account access is not_found, never forbidden:
// engineering.md §2).
var ErrNotFound = errors.New("not found")

// ErrConflict is returned for unique-constraint violations.
var ErrConflict = errors.New("conflict")

// ErrPriceWithoutCurrency is returned for a price whose currency is not named;
// none is assumed (C37).
var ErrPriceWithoutCurrency = errors.New("a price needs its currency")

type DB struct {
	Pool *pgxpool.Pool
}

func Open(ctx context.Context, url string) (*DB, error) {
	cfg, err := PoolConfig(url)
	if err != nil {
		return nil, err
	}
	return openConfig(ctx, cfg)
}

func openConfig(ctx context.Context, cfg *pgxpool.Config) (*DB, error) {
	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		return nil, err
	}
	return &DB{Pool: pool}, nil
}

const (
	// pingAfterIdle: a pooled connection idle this long is pinged before it is handed out. pgx pings after a
	// second, which on a quiet service is one more round trip (about 39 ms to the production database) on
	// nearly every request.
	pingAfterIdle = 30 * time.Second
	// pingTimeout bounds that ping, so a connection the network dropped is replaced instead of waited on.
	pingTimeout = 3 * time.Second
	// idleClose closes a connection idle this long, inside Cloud NAT's 20-minute idle timeout (pgx's default is 30).
	idleClose = 15 * time.Minute
)

// PoolConfig is the pool every service and test opens: the URL's settings, plus what a database a round trip of
// about 39 ms away needs. A setting the URL names itself is kept.
func PoolConfig(url string) (*pgxpool.Config, error) {
	cfg, err := pgxpool.ParseConfig(url)
	if err != nil {
		return nil, err
	}
	// The statements stay prepared per connection (pgx's default): the exec mode that skips the prepare sends a []byte
	// argument as bytea, which a json column refuses. A batch prepares all its new statements in one extra trip.
	if !strings.Contains(url, "pool_max_conn_idle_time") {
		cfg.MaxConnIdleTime = idleClose
	}
	cfg.ShouldPing = func(_ context.Context, p pgxpool.ShouldPingParams) bool { return p.IdleDuration > pingAfterIdle }
	cfg.PingTimeout = pingTimeout
	if !strings.Contains(url, "connect_timeout") {
		cfg.ConnConfig.ConnectTimeout = connectTimeout
	}
	cfg.ConnConfig.Tracer = &callLimiter{limit: callLimit, acquire: acquireLimit}
	return cfg, nil
}

func (db *DB) Close() { db.Pool.Close() }

func (db *DB) Ping(ctx context.Context) error { return db.Pool.Ping(ctx) }

// Warm opens up to n pooled connections, so the first requests find them open instead of dialling together.
func (db *DB) Warm(ctx context.Context, n int) error {
	n = min(n, int(db.Pool.Config().MaxConns))
	held := make([]*pgxpool.Conn, 0, n)
	defer func() {
		for _, c := range held {
			c.Release()
		}
	}()
	for range n {
		c, err := db.Pool.Acquire(ctx)
		if err != nil {
			return err
		}
		held = append(held, c)
	}
	return nil
}

// accountIDPattern is the shape of an account id that may be written into a begin statement.
var accountIDPattern = regexp.MustCompile(`^[0-9a-fA-F-]{1,64}$`)

// AsAccount runs fn in a transaction where row-level security sees only
// accountID's private rows (its vault, its orders, its notifications).
// Public social tables (posts, follows, comments) have no policies.
// The transaction opens and sets the account in one round trip.
func (db *DB) AsAccount(ctx context.Context, accountID string, fn func(pgx.Tx) error) error {
	if !accountIDPattern.MatchString(accountID) {
		return withTouch(ctx, func(run func(pgx.Tx) error) error {
			return pgx.BeginFunc(ctx, db.Pool, func(tx pgx.Tx) error {
				if _, err := tx.Exec(ctx, `SELECT set_config('app.account_id', $1, true)`, accountID); err != nil {
					return err
				}
				return run(tx)
			})
		}, fn)
	}
	opts := pgx.TxOptions{BeginQuery: `BEGIN; SELECT set_config('app.account_id', '` + accountID + `', true)`}
	return withTouch(ctx, func(run func(pgx.Tx) error) error { return pgx.BeginTxFunc(ctx, db.Pool, opts, run) }, fn)
}

// Pipelined runs the statements queue adds as one round trip and one transaction, after setting the row-level-security
// context with setup (a statement and its argument, as AsAccount and AsSystem set it); read takes each answer in the order queued.
// A request that needs several reads pays one trip to the database instead of one for each statement and three for the transaction.
func (db *DB) pipelined(ctx context.Context, setup string, arg any, queue func(*pgx.Batch), read func(pgx.BatchResults) error) error {
	b := &pgx.Batch{}
	if arg == nil {
		b.Queue(setup)
	} else {
		b.Queue(setup, arg)
	}
	queue(b)
	br := db.Pool.SendBatch(ctx, b)
	if _, err := br.Exec(); err != nil {
		_ = br.Close()
		return err
	}
	err := read(br)
	if cerr := br.Close(); err == nil {
		err = cerr
	}
	return err
}

// AsAccountPipelined is AsAccount for a read that is queued whole and answered in one round trip.
func (db *DB) AsAccountPipelined(ctx context.Context, accountID string, queue func(*pgx.Batch), read func(pgx.BatchResults) error) error {
	return db.pipelined(ctx, `SELECT set_config('app.account_id', $1, true)`, accountID, queue, read)
}

// AsSystemPipelined is AsSystem for a read that is queued whole and answered in one round trip.
func (db *DB) AsSystemPipelined(ctx context.Context, queue func(*pgx.Batch), read func(pgx.BatchResults) error) error {
	return db.pipelined(ctx, `SELECT set_config('app.bypass_rls', 'on', true)`, nil, queue, read)
}

// Pipeline is one pooled connection a request sends its statements on. Each Send is one round trip and one
// transaction, opened with the row-level-security setup of AsAccount or AsSystem; a read that needs an earlier
// answer goes in a later Send on the same connection, so the request queues for the pool once.
type Pipeline struct {
	conn  *pgxpool.Conn
	setup string
	arg   any
}

func (db *DB) pipeline(ctx context.Context, setup string, arg any, fn func(*Pipeline) error) error {
	conn, err := db.Pool.Acquire(ctx)
	if err != nil {
		return err
	}
	defer conn.Release()
	return fn(&Pipeline{conn: conn, setup: setup, arg: arg})
}

// AccountPipeline runs fn on one connection whose every Send sees only accountID's private rows.
func (db *DB) AccountPipeline(ctx context.Context, accountID string, fn func(*Pipeline) error) error {
	return db.pipeline(ctx, `SELECT set_config('app.account_id', $1, true)`, accountID, fn)
}

// SystemPipeline runs fn on one connection whose every Send bypasses row-level security, as AsSystem.
func (db *DB) SystemPipeline(ctx context.Context, fn func(*Pipeline) error) error {
	return db.pipeline(ctx, `SELECT set_config('app.bypass_rls', 'on', true)`, nil, fn)
}

// Send runs the statements queue adds, in order, as one transaction in one round trip; each statement's callback
// (QueuedQuery.Query, QueryRow or Exec) reads its answer, and the first error is returned.
func (p *Pipeline) Send(ctx context.Context, queue func(*pgx.Batch)) error {
	b := &pgx.Batch{}
	if p.arg == nil {
		b.Queue(p.setup)
	} else {
		b.Queue(p.setup, p.arg)
	}
	queue(b)
	return p.conn.SendBatch(ctx, b).Close()
}

// AsAnonymous runs fn for a reader who is not signed in: no account and no
// bypass, so row-level security hides every private row, and the transaction
// is read-only. Only the public social tables are readable through it.
func (db *DB) AsAnonymous(ctx context.Context, fn func(pgx.Tx) error) error {
	return pgx.BeginTxFunc(ctx, db.Pool, pgx.TxOptions{AccessMode: pgx.ReadOnly}, fn)
}

// AsSystem runs fn with row-level security bypassed: sign-in, consumers,
// sweeps, webhooks and staff moderation. The transaction opens and sets the bypass in one round trip.
func (db *DB) AsSystem(ctx context.Context, fn func(pgx.Tx) error) error {
	opts := pgx.TxOptions{BeginQuery: `BEGIN; SELECT set_config('app.bypass_rls', 'on', true)`}
	return withTouch(ctx, func(run func(pgx.Tx) error) error { return pgx.BeginTxFunc(ctx, db.Pool, opts, run) }, fn)
}

// translate maps driver errors onto the package's sentinel errors.
func translate(err error) error {
	if errors.Is(err, pgx.ErrNoRows) {
		return ErrNotFound
	}
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == "23505" {
		return ErrConflict
	}
	return err
}
