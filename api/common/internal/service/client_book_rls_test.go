package service_test

import (
	"context"
	"testing"

	"github.com/jackc/pgx/v5"
)

// The client book's rows follow their workspace in the database itself: a
// designer's session sees none of another designer's customers, sessions or
// measurements, and cannot write into that workspace, whatever the query asks.
func TestClientRowsFollowTheWorkspaceInTheDatabase(t *testing.T) {
	e := srSetup(t)
	ada, bob := e.cbDesigner(t, "ada"), e.cbDesigner(t, "bob")
	id := e.newClient(t, ada, "Zainab Bello")
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/sessions", map[string]any{"method": "manual",
		"measurements": []any{map[string]any{"name": "waist", "value_cm": 70}, map[string]any{"name": "bust", "value_cm": 88}}}); r.Status != 201 {
		t.Fatalf("typed by hand: %d %s", r.Status, r.Raw)
	}
	workspace := e.text(t, `SELECT workspace_id::text FROM customer WHERE id = $1`, id)

	count := func(who, sql string, args ...any) (n int64) {
		t.Helper()
		err := e.db.AsAccount(context.Background(), who, func(tx pgx.Tx) error {
			return tx.QueryRow(context.Background(), sql, args...).Scan(&n)
		})
		if err != nil {
			t.Fatal(err)
		}
		return n
	}
	reads := []struct{ name, sql string }{
		{"customers", `SELECT count(*) FROM customer WHERE workspace_id = $1`},
		{"sessions", `SELECT count(*) FROM measurement_session WHERE workspace_id = $1 AND customer_id IS NOT NULL`},
		{"measurements", `SELECT count(*) FROM measurement WHERE workspace_id = $1`},
	}
	for _, r := range reads {
		if got := count(ada.AccountID, r.sql, workspace); got == 0 {
			t.Errorf("ada reads none of her own %s", r.name)
		}
		if got := count(bob.AccountID, r.sql, workspace); got != 0 {
			t.Errorf("bob reads %d of ada's %s through the database", got, r.name)
		}
	}

	err := e.db.AsAccount(context.Background(), bob.AccountID, func(tx pgx.Tx) error {
		_, err := tx.Exec(context.Background(), `INSERT INTO customer (workspace_id, kind, display_name) VALUES ($1, 'client', 'Planted')`, workspace)
		return err
	})
	if err == nil {
		t.Error("bob wrote a customer into ada's workspace")
	}
	for _, sql := range []string{
		`UPDATE customer SET display_name = 'Taken' WHERE id = $1`,
		`DELETE FROM customer WHERE id = $1`,
	} {
		var affected int64
		err := e.db.AsAccount(context.Background(), bob.AccountID, func(tx pgx.Tx) error {
			tag, err := tx.Exec(context.Background(), sql, id)
			affected = tag.RowsAffected()
			return err
		})
		if err != nil || affected != 0 {
			t.Errorf("%s as bob: %d rows, err %v", sql, affected, err)
		}
	}
	if got := e.text(t, `SELECT display_name FROM customer WHERE id = $1`, id); got != "Zainab Bello" {
		t.Errorf("ada's client became %q", got)
	}
}
