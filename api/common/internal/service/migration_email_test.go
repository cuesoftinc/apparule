package service_test

import (
	"context"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
)

// The unique-email migration runs over data made before it, losing no address:
// the account that proved the mailbox keeps it (a Google subject, then the
// oldest of the email-code accounts), an Apple-only account never keeps one it
// may not have proved, whatever codes are on record for it, and every address
// taken from an account is parked for review.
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
		// A no-transaction file runs a statement at a time, as migrations.Apply does.
		stmts := []string{string(sql)}
		if strings.HasPrefix(string(sql), "-- migrate: no-transaction") {
			stmts = strings.SplitAfter(string(sql), ";\n")
		}
		for _, stmt := range stmts {
			if strings.TrimSpace(stmt) == "" {
				continue
			}
			if _, err := conn.Exec(ctx, stmt); err != nil {
				t.Fatalf("%s: %v", filepath.Base(f), err)
			}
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

	if _, err := conn.Exec(ctx, `SELECT set_config('app.bypass_rls', 'on', false)`); err != nil {
		t.Fatal(err)
	}
	for _, c := range []struct{ email, consumed string }{
		{"proved@example.com", "now()"}, {"unused@example.com", "NULL"},
	} {
		if _, err := conn.Exec(ctx, `INSERT INTO email_login_code (email, code_hash, binding_hash, source_hash, expires_at, consumed_at)
			VALUES ($1, 'h', 'b', 's', now(), `+c.consumed+`)`, c.email); err != nil {
			t.Fatal(err)
		}
	}

	ids := map[string]string{}
	for _, row := range []struct {
		name, google, apple, email, age string
	}{
		// ada@example.com: an email-code account (oldest), an Apple-only
		// account, a Google account (newest) and a second Google account.
		{"ada_code", "", "", "ada@example.com", "5 hours"},
		{"ada_apple", "", "a-1", "ADA@example.com", "4 hours"},
		{"ada_google", "g-1", "", "Ada@Example.com", "2 hours"},
		{"ada_google_twin", "g-2", "", "ada@example.com", "1 hour"},
		// An Apple-only account with a relay address, and one with a real one
		// that nobody else holds: neither is known to be proved.
		{"relay", "", "a-2", "x1@privaterelay.appleid.com", "1 hour"},
		{"apple_lone", "", "a-3", "lone@example.com", "1 hour"},
		// Apple-only accounts with a code on record for their address: a used
		// code says the mailbox's owner signed in, not into which account (they
		// may have been signed into one an attacker made with their address), so
		// it proves nothing for the account, and an unused code proves less.
		{"apple_used_code", "", "a-5", "Proved@example.com", "1 hour"},
		{"apple_unused_code", "", "a-6", "unused@example.com", "1 hour"},
		// A Google account Apple later linked to keeps its address; so does a
		// plain email-code account.
		{"google_apple", "g-3", "a-4", "both@example.com", "1 hour"},
		{"code_only", "", "", "code@example.com", "1 hour"},
		// Two email-code accounts that raced for one address.
		{"race_old", "", "", "race@example.com", "3 hours"},
		{"race_new", "", "", "RACE@example.com", "2 hours"},
	} {
		var id string
		if err := conn.QueryRow(ctx, `INSERT INTO account (google_sub, apple_sub, email, username, created_at)
			VALUES (nullif($1, ''), nullif($2, ''), $3, $4, now() - $5::interval) RETURNING id`,
			row.google, row.apple, row.email, row.name, row.age).Scan(&id); err != nil {
			t.Fatal(err)
		}
		ids[row.name] = id
	}
	for _, f := range rest {
		run(f)
	}

	email := func(name string) string {
		var e *string
		if err := conn.QueryRow(ctx, `SELECT email FROM account WHERE id = $1`, ids[name]).Scan(&e); err != nil {
			t.Fatal(err)
		}
		if e == nil {
			return ""
		}
		return *e
	}
	for name, want := range map[string]string{
		"ada_google":        "Ada@Example.com", // the Google subject proved the mailbox
		"ada_google_twin":   "",                // a second Google account: the newer one loses it
		"ada_apple":         "",                // Apple-only: never kept
		"relay":             "",
		"apple_lone":        "",
		"apple_used_code":   "", // a used email code does not prove the account
		"apple_unused_code": "",
		"google_apple":      "both@example.com",
		"code_only":         "code@example.com",
		"race_old":          "race@example.com",
	} {
		if got := email(name); got != want {
			t.Errorf("%s keeps %q, want %q", name, got, want)
		}
	}
	// The email-code account that lost to the Google account has nothing else to
	// sign in with, so it takes the purged-account placeholder, as does the
	// loser of the race.
	for _, name := range []string{"ada_code", "race_new"} {
		if got, want := email(name), "deleted+"+ids[name]+"@invalid"; got != want {
			t.Errorf("%s = %q, want the placeholder %q", name, got, want)
		}
	}

	type parked struct{ email, reason, keptBy string }
	got := map[string]parked{}
	rows, err := conn.Query(ctx, `SELECT account_id, email, reason, coalesce(kept_by::text, '') FROM account_email_conflict`)
	if err != nil {
		t.Fatal(err)
	}
	byID := map[string]string{}
	for n, id := range ids {
		byID[id] = n
	}
	for rows.Next() {
		var id string
		var p parked
		if err := rows.Scan(&id, &p.email, &p.reason, &p.keptBy); err != nil {
			t.Fatal(err)
		}
		got[byID[id]] = p
	}
	rows.Close()
	want := map[string]parked{
		"ada_code":          {"ada@example.com", "duplicate", ids["ada_google"]},
		"ada_google_twin":   {"ada@example.com", "duplicate", ids["ada_google"]},
		"ada_apple":         {"ADA@example.com", "unproven_apple", ""},
		"relay":             {"x1@privaterelay.appleid.com", "unproven_apple", ""},
		"apple_lone":        {"lone@example.com", "unproven_apple", ""},
		"apple_used_code":   {"Proved@example.com", "unproven_apple", ""},
		"apple_unused_code": {"unused@example.com", "unproven_apple", ""},
		"race_new":          {"RACE@example.com", "duplicate", ids["race_old"]},
	}
	if len(got) != len(want) {
		t.Errorf("parked %d addresses %v, want %d", len(got), got, len(want))
	}
	for name, w := range want {
		if got[name] != w {
			t.Errorf("%s parked as %+v, want %+v", name, got[name], w)
		}
	}

	// The constraints the migration adds hold: one address names one account,
	// whatever its case, and an account needs some way in.
	if _, err := conn.Exec(ctx, `INSERT INTO account (email, username) VALUES ('CODE@example.com', 'dup_after')`); err == nil {
		t.Error("a second account took an address in another case")
	}
	if _, err := conn.Exec(ctx, `INSERT INTO account (username) VALUES ('nobody_home')`); err == nil {
		t.Error("an account with no subject and no email was accepted")
	}
	if _, err := conn.Exec(ctx, `INSERT INTO account (apple_sub, username) VALUES ('a-new', 'apple_no_email')`); err != nil {
		t.Errorf("an Apple account with no email was refused: %v", err)
	}
}
