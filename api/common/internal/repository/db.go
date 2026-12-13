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
	pool, err := pgxpool.New(ctx, url)
	if err != nil {
		return nil, err
	}
	return &DB{Pool: pool}, nil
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
		return pgx.BeginFunc(ctx, db.Pool, func(tx pgx.Tx) error {
			if _, err := tx.Exec(ctx, `SELECT set_config('app.account_id', $1, true)`, accountID); err != nil {
				return err
			}
			return fn(tx)
		})
	}
	opts := pgx.TxOptions{BeginQuery: `BEGIN; SELECT set_config('app.account_id', '` + accountID + `', true)`}
	return pgx.BeginTxFunc(ctx, db.Pool, opts, fn)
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
	return pgx.BeginTxFunc(ctx, db.Pool, opts, fn)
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
