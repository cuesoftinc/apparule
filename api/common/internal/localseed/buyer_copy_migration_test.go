package localseed

import (
	"context"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/migrations"
)

// Rows a seed wrote before #641 carry the designer's payout line on a customer's delivered note, and only a rerun
// of the seed respelled them, so staging kept them (14 Dec 2026). The migration puts every one back to buyer copy
// and drops the old row where a rerun already wrote the buyer's line beside it.
func TestMigrationPutsLegacyDeliveredNotesBackToBuyerCopy(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	const migration = "0133_customer_delivered_note_buyer_copy.sql"
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		var id string
		if err := tx.QueryRow(ctx, `INSERT INTO account (username, email) VALUES ('buyer', 'buyer@example.test') RETURNING id::text`).Scan(&id); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, `INSERT INTO notification (account_id, kind, payload_ref, text) VALUES
			($1, 'status_change', 'order-1', 'Order #APR-1084 was delivered — payout released to yabathreadclub'),
			($1, 'status_change', 'order-2', 'Order #APR-1085 was delivered — payout released to wanjiru.tailoring'),
			($1, 'status_change', 'order-2', 'Order #APR-1085 was delivered')`, id)
		if err != nil {
			return err
		}
		_, err = tx.Exec(ctx, `DELETE FROM schema_migration WHERE version = $1`, migration)
		return err
	}); err != nil {
		t.Fatal(err)
	}
	if err := migrations.Apply(ctx, db.Pool); err != nil {
		t.Fatal(err)
	}
	if n := count(t, db, `SELECT count(*) FROM notification WHERE text LIKE '%payout released%'`); n != 0 {
		t.Fatalf("%d customer notes still carry the designer's payout line", n)
	}
	if n := count(t, db, `SELECT count(*) FROM notification WHERE text IN ('Order #APR-1084 was delivered', 'Order #APR-1085 was delivered')`); n != 2 {
		t.Fatalf("%d buyer notes, want one per order", n)
	}
}
