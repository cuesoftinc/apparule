package service_test

import (
	"context"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/cuesoftinc/apparule/api/common/internal/testpg"
	"github.com/cuesoftinc/apparule/api/common/migrations"
)

// A migration that moves data into a table under forced row level security
// applies as the app role on a database that already holds such data: 0108
// copies each account's model training switch into consent_record, which
// production refused (v1.2.0) until the runner turned the bypass on.
func TestMigrationsMoveDataPastRowLevelSecurity(t *testing.T) {
	setup(t) // starts the shared server
	ctx := context.Background()
	dbName := testpg.Name(testpg.Mig)
	testpg.Create(t, superURL, dbName, ``)
	conn, err := pgx.Connect(ctx, appURL(dbName))
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close(ctx)

	files, err := filepath.Glob("../../migrations/*.sql")
	if err != nil || len(files) == 0 {
		t.Fatalf("migrations: %v (%d files)", err, len(files))
	}
	sort.Strings(files)
	if _, err := conn.Exec(ctx, `CREATE TABLE IF NOT EXISTS schema_migration (
		version text PRIMARY KEY, applied_at timestamptz NOT NULL DEFAULT now())`); err != nil {
		t.Fatal(err)
	}
	for _, f := range files {
		name := filepath.Base(f)
		if name >= "0108" {
			break
		}
		sql, err := os.ReadFile(f)
		if err != nil {
			t.Fatal(err)
		}
		stmts := []string{string(sql)}
		if strings.HasPrefix(string(sql), "-- migrate: no-transaction") {
			stmts = strings.SplitAfter(string(sql), ";\n")
		}
		for _, stmt := range stmts {
			if strings.TrimSpace(stmt) == "" {
				continue
			}
			if _, err := conn.Exec(ctx, stmt); err != nil {
				t.Fatalf("%s: %v", name, err)
			}
		}
		if _, err := conn.Exec(ctx, `INSERT INTO schema_migration (version) VALUES ($1)`, name); err != nil {
			t.Fatal(err)
		}
	}

	var id string
	if err := conn.QueryRow(ctx, `SELECT set_config('app.bypass_rls', 'on', false)`).Scan(new(string)); err != nil {
		t.Fatal(err)
	}
	if err := conn.QueryRow(ctx, `INSERT INTO account (email, username, privacy_prefs)
		VALUES ('trainer@example.com', 'trainer', '{"model_training": true}') RETURNING id`).Scan(&id); err != nil {
		t.Fatal(err)
	}

	pool, err := pgxpool.New(ctx, appURL(dbName))
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	if err := migrations.Apply(ctx, pool); err != nil {
		t.Fatalf("apply from 0108: %v", err)
	}

	var grants int
	if err := conn.QueryRow(ctx, `SELECT count(*) FROM consent_record WHERE account_id = $1 AND document = 'model_training' AND granted`, id).Scan(&grants); err != nil {
		t.Fatal(err)
	}
	if grants != 1 {
		t.Fatalf("model training grants for the account = %d, want 1", grants)
	}
}
