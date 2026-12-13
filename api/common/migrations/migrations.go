// Package migrations embeds the forward-only SQL migrations, applied in file
// name order under an advisory lock so concurrent instances don't race.
package migrations

import (
	"context"
	"embed"
	"fmt"
	"io/fs"
	"log/slog"
	"sort"
	"strings"

	"github.com/jackc/pgx/v5/pgxpool"
)

//go:embed *.sql
var files embed.FS

// lockID is an arbitrary constant shared by every instance of this service.
const lockID = 7_242_031_001

func Apply(ctx context.Context, pool *pgxpool.Pool) error {
	conn, err := pool.Acquire(ctx)
	if err != nil {
		return err
	}
	defer conn.Release()

	if _, err := conn.Exec(ctx, `SELECT pg_advisory_lock($1)`, lockID); err != nil {
		return err
	}
	defer conn.Exec(context.Background(), `SELECT pg_advisory_unlock($1)`, lockID) //nolint:errcheck // released with the session anyway

	if _, err := conn.Exec(ctx, `CREATE TABLE IF NOT EXISTS schema_migration (
		version text PRIMARY KEY, applied_at timestamptz NOT NULL DEFAULT now())`); err != nil {
		return err
	}

	names, err := fs.Glob(files, "*.sql")
	if err != nil {
		return err
	}
	sort.Strings(names)
	for _, name := range names {
		var applied bool
		if err := conn.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM schema_migration WHERE version = $1)`, name).Scan(&applied); err != nil {
			return err
		}
		if applied {
			continue
		}
		sql, err := files.ReadFile(name)
		if err != nil {
			return err
		}
		if noTransaction(sql) {
			if err := applyOutsideTransaction(ctx, conn, name, sql); err != nil {
				return err
			}
			slog.Info("migration applied", "version", name)
			continue
		}
		tx, err := conn.Begin(ctx)
		if err != nil {
			return err
		}
		// A migration is the system's own write: row level security must not refuse its data moves.
		if _, err := tx.Exec(ctx, `SELECT set_config('app.bypass_rls', 'on', true)`); err != nil {
			tx.Rollback(ctx) //nolint:errcheck // the Exec error is the one to report
			return err
		}
		if _, err := tx.Exec(ctx, string(sql)); err != nil {
			tx.Rollback(ctx) //nolint:errcheck // the Exec error is the one to report
			return fmt.Errorf("migration %s: %w", name, err)
		}
		if _, err := tx.Exec(ctx, `INSERT INTO schema_migration (version) VALUES ($1)`, name); err != nil {
			tx.Rollback(ctx) //nolint:errcheck
			return err
		}
		if err := tx.Commit(ctx); err != nil {
			return err
		}
		slog.Info("migration applied", "version", name)
	}
	return nil
}

// Names lists the embedded migration files in the order they apply.
func Names() []string {
	names, _ := fs.Glob(files, "*.sql")
	sort.Strings(names)
	return names
}

// noTransactionMarker on a file's first line runs the file outside a
// transaction, one statement at a time: CREATE INDEX CONCURRENTLY cannot run
// inside one. A statement ends at a line ending in a semicolon, so such a file
// holds no semicolon inside a string or a function body. Every statement must
// be safe to run again, because a failure part way leaves the file unrecorded
// and the next start runs it from the top.
const noTransactionMarker = "-- migrate: no-transaction"

func noTransaction(sql []byte) bool {
	first, _, _ := strings.Cut(string(sql), "\n")
	return strings.TrimSpace(first) == noTransactionMarker
}

func applyOutsideTransaction(ctx context.Context, conn *pgxpool.Conn, name string, sql []byte) error {
	// A lock_timeout or statement_timeout the file sets must not outlive it on a pooled connection.
	defer func() {
		_, _ = conn.Exec(context.Background(), `RESET lock_timeout; RESET statement_timeout`)
	}()
	var stmt strings.Builder
	for _, line := range strings.Split(string(sql), "\n") {
		if t := strings.TrimSpace(line); t == "" || strings.HasPrefix(t, "--") {
			continue
		}
		stmt.WriteString(line)
		stmt.WriteString("\n")
		if !strings.HasSuffix(strings.TrimSpace(line), ";") {
			continue
		}
		if _, err := conn.Exec(ctx, stmt.String()); err != nil {
			return fmt.Errorf("migration %s: %w", name, err)
		}
		stmt.Reset()
	}
	if strings.TrimSpace(stmt.String()) != "" {
		return fmt.Errorf("migration %s: last statement has no closing semicolon", name)
	}
	_, err := conn.Exec(ctx, `INSERT INTO schema_migration (version) VALUES ($1)`, name)
	return err
}
