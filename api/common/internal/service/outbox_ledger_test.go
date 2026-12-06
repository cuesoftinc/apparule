package service_test

import (
	"context"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"sort"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/cuesoftinc/apparule/api/common/internal/outbox"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/migrations"
)

// The ledger lists the oldest unconfirmed rows first, so a look that is cut off at its limit keeps the rows that
// have waited longest. The rows are published in reverse id order so that a missing ORDER BY shows.
func TestUnsettledRowsAreListedOldestFirstAndTheLimitKeepsTheOldest(t *testing.T) {
	e := setup(t)
	e.enqueue(t, "a", "b", "c")
	var ids []int64
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		rows, err := repository.LeaseOutbox(ctx, tx, 10, time.Minute, "o")
		for _, r := range rows {
			ids = append(ids, r.ID)
		}
		return err
	})
	if len(ids) != 3 {
		t.Fatalf("leased %v", ids)
	}
	for i := len(ids) - 1; i >= 0; i-- { // newest id first: the heap then holds the rows in reverse
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			if err := repository.MarkPublished(ctx, tx, []int64{ids[i]}, "o", true); err != nil {
				return err
			}
			_, err := tx.Exec(ctx, `UPDATE outbox SET published_at = now() - make_interval(hours => $2) WHERE id = $1`, ids[i], 3-i)
			return err
		})
	}

	rows, err := outbox.Ledger{DB: e.db}.Unsettled(context.Background(), 0)
	if err != nil {
		t.Fatal(err)
	}
	var got []int64
	for i, r := range rows {
		got = append(got, r.ID)
		if i > 0 && r.Age > rows[i-1].Age {
			t.Fatalf("row %d is older than the one before it: %+v", r.ID, rows)
		}
	}
	if !slices.Equal(got, ids) {
		t.Fatalf("listed %v; want oldest first %v", got, ids)
	}

	var limited []repository.Unsettled
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		var err error
		limited, err = repository.UnsettledRows(ctx, tx, 0, 2)
		return err
	})
	if len(limited) != 2 || limited[0].ID != ids[0] || limited[1].ID != ids[1] {
		t.Fatalf("limit 2 listed %+v; want the two oldest, %v", limited, ids[:2])
	}
}

// One look at the unconfirmed rows is cut off at 1000, and what it keeps is the rows that have waited longest.
func TestTheLedgerListsAtMostAThousandOfTheOldestUnconfirmedRows(t *testing.T) {
	e := setup(t)
	const rows = 1005
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO outbox (event, message_key, payload, published_at)
			SELECT 'test.event', 'k' || g, '{}', now() - make_interval(secs => $1 - g) FROM generate_series(1, $1::int) g`, rows)
		return err
	})
	var all []int64
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		listed, err := repository.UnsettledRows(ctx, tx, 0, rows+1)
		for _, r := range listed {
			all = append(all, r.ID)
		}
		return err
	})
	if len(all) != rows {
		t.Fatalf("%d rows published; the unbounded look listed %d", rows, len(all))
	}
	got, err := outbox.Ledger{DB: e.db}.Unsettled(context.Background(), 0)
	if err != nil {
		t.Fatal(err)
	}
	ids := make([]int64, len(got))
	for i, r := range got {
		ids[i] = r.ID
	}
	if len(ids) != 1000 || !slices.Equal(ids, all[:1000]) {
		t.Fatalf("the ledger listed %d rows (first %v); want the 1000 oldest of the %d", len(ids), ids[:min(3, len(ids))], rows)
	}
}

// Rows published before 0011 were confirmed by the old wake: the migration marks them settled, and leaves
// unpublished ones alone, so the first recheck after the upgrade does not settle the whole history again.
func TestMigration0011SettlesTheRowsPublishedBeforeIt(t *testing.T) {
	if testing.Short() {
		t.Skip("integration test")
	}
	ctx := context.Background()
	setup(t) // starts the shared Postgres
	dbName := fmt.Sprintf("apparule_migrate_%d", time.Now().UnixNano())
	if err := superExec(ctx, `CREATE DATABASE `+dbName+` OWNER apparule_app`); err != nil {
		t.Fatal(err)
	}
	pool, err := pgxpool.New(ctx, appURL(dbName))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(pool.Close)

	files, err := filepath.Glob("../../migrations/*.sql")
	if err != nil || len(files) == 0 {
		t.Fatalf("migration files: %v, %v", files, err)
	}
	sort.Strings(files)
	if _, err := pool.Exec(ctx, `CREATE TABLE schema_migration (version text PRIMARY KEY, applied_at timestamptz NOT NULL DEFAULT now())`); err != nil {
		t.Fatal(err)
	}
	before := 0
	for _, f := range files {
		name := filepath.Base(f)
		if name >= "0011_" {
			break
		}
		sql, err := os.ReadFile(f)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := pool.Exec(ctx, string(sql)); err != nil {
			t.Fatalf("%s: %v", name, err)
		}
		if _, err := pool.Exec(ctx, `INSERT INTO schema_migration (version) VALUES ($1)`, name); err != nil {
			t.Fatal(err)
		}
		before++
	}
	if before < 10 {
		t.Fatalf("applied %d migrations before 0011; want at least 10", before)
	}

	super, err := pgx.Connect(ctx, superURL[:strings.LastIndex(superURL, "/")+1]+dbName+"?sslmode=disable")
	if err != nil {
		t.Fatal(err)
	}
	defer super.Close(ctx)
	for _, stmt := range []string{
		`INSERT INTO outbox (event, message_key, payload, published_at) VALUES ('test.event', 'old', '{}', now() - interval '3 days')`,
		`INSERT INTO outbox (event, message_key, payload, published_at) VALUES ('test.event', 'recent', '{}', now() - interval '1 minute')`,
		`INSERT INTO outbox (event, message_key, payload) VALUES ('test.event', 'queued', '{}')`,
	} {
		if _, err := super.Exec(ctx, stmt); err != nil {
			t.Fatal(err)
		}
	}

	if err := migrations.Apply(ctx, pool); err != nil {
		t.Fatal(err)
	}

	rows, err := super.Query(ctx, `SELECT message_key, published_at IS NULL, settled_at IS NULL, settled_at IS NOT DISTINCT FROM published_at FROM outbox ORDER BY id`)
	if err != nil {
		t.Fatal(err)
	}
	defer rows.Close()
	var got []string
	for rows.Next() {
		var key string
		var unpublished, unsettled, same bool
		if err := rows.Scan(&key, &unpublished, &unsettled, &same); err != nil {
			t.Fatal(err)
		}
		got = append(got, fmt.Sprintf("%s unpublished=%v unsettled=%v settled_at=published_at:%v", key, unpublished, unsettled, same))
	}
	want := []string{
		"old unpublished=false unsettled=false settled_at=published_at:true",
		"recent unpublished=false unsettled=false settled_at=published_at:true",
		"queued unpublished=true unsettled=true settled_at=published_at:true",
	}
	if !slices.Equal(got, want) {
		t.Fatalf("after 0011:\n%s\nwant:\n%s", strings.Join(got, "\n"), strings.Join(want, "\n"))
	}
	var index int
	if err := super.QueryRow(ctx, `SELECT count(*) FROM pg_indexes WHERE tablename = 'outbox' AND indexname = 'outbox_unsettled'`).Scan(&index); err != nil || index != 1 {
		t.Fatalf("outbox_unsettled indexes = %d, %v; want 1", index, err)
	}
}

// An ALTER that cannot get its lock fails the revision's start within 10 s, and the running revision keeps serving.
func TestMigrationsThatAlterTheOutboxWaitAtMostTenSecondsForTheLock(t *testing.T) {
	for _, name := range []string{"0005_outbox_lease.sql", "0011_outbox_settled.sql"} {
		src, err := os.ReadFile(filepath.Join("../../migrations", name))
		if err != nil {
			t.Fatal(err)
		}
		sql := string(src)
		lock := strings.Index(sql, "SET LOCAL lock_timeout = '10s';")
		alter := strings.Index(sql, "ALTER TABLE outbox")
		if lock < 0 || alter < 0 || lock > alter {
			t.Fatalf("%s: lock_timeout at %d, ALTER TABLE at %d; want the 10 s lock_timeout before the ALTER", name, lock, alter)
		}
	}
}
