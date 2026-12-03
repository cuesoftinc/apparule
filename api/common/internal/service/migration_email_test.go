package service_test

import (
	"context"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
)

// The unique-email migration runs over data made before it: duplicates keep
// their address on the oldest account and park it for review on the rest, and
// a relay address an Apple account kept is dropped.
func TestEmailUniqueMigrationResolvesExistingDuplicates(t *testing.T) {
	setup(t) // starts the shared server
	ctx := context.Background()
	dbName := fmt.Sprintf("apparule_mig_%d", time.Now().UnixNano())
	if err := superExec(ctx, `CREATE DATABASE `+dbName+` OWNER apparule_app`); err != nil {
		t.Fatal(err)
	}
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
	run := func(f string) {
		sql, err := os.ReadFile(f)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := conn.Exec(ctx, string(sql)); err != nil {
			t.Fatalf("%s: %v", filepath.Base(f), err)
		}
	}
	var rest []string
	for _, f := range files {
		if filepath.Base(f) < "0009" {
			run(f)
		} else {
			rest = append(rest, f)
		}
	}
	if len(rest) == 0 {
		t.Fatal("no migration from 0009 on")
	}

	var oldest, newer, relay string
	for _, row := range []struct {
		dst                         *string
		google, apple, email, uname string
		age                         string
	}{
		{&oldest, "g-1", "", "Ada@Example.com", "ada_one", "2 hours"},
		{&newer, "g-2", "", "ada@example.com", "ada_two", "1 hour"},
		{&relay, "", "a-1", "x1@privaterelay.appleid.com", "relay_one", "1 hour"},
	} {
		if err := conn.QueryRow(ctx, `INSERT INTO account (google_sub, apple_sub, email, username, created_at)
			VALUES (nullif($1, ''), nullif($2, ''), $3, $4, now() - $5::interval) RETURNING id`,
			row.google, row.apple, row.email, row.uname, row.age).Scan(row.dst); err != nil {
			t.Fatal(err)
		}
	}
	for _, f := range rest {
		run(f)
	}

	email := func(id string) *string {
		var e *string
		if err := conn.QueryRow(ctx, `SELECT email FROM account WHERE id = $1`, id).Scan(&e); err != nil {
			t.Fatal(err)
		}
		return e
	}
	if e := email(oldest); e == nil || *e != "Ada@Example.com" {
		t.Fatalf("oldest kept %v", e)
	}
	if e := email(newer); e != nil {
		t.Fatalf("newer duplicate kept %q", *e)
	}
	if e := email(relay); e != nil {
		t.Fatalf("relay address kept %q", *e)
	}
	var parked, keptBy string
	if _, err := conn.Exec(ctx, `SELECT set_config('app.bypass_rls', 'on', false)`); err != nil {
		t.Fatal(err)
	}
	if err := conn.QueryRow(ctx, `SELECT email, kept_by FROM account_email_conflict WHERE account_id = $1`, newer).Scan(&parked, &keptBy); err != nil {
		t.Fatalf("the newer duplicate's address was not parked: %v", err)
	}
	if parked != "ada@example.com" || keptBy != oldest {
		t.Fatalf("parked %q kept by %q", parked, keptBy)
	}
}
