package service_test

import (
	"context"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// A parked row leaves the queue and the age gauge with its payload scrubbed, and the retention prune
// takes it only after 30 days; a kept consumer message holds identifiers only.
func TestAParkedOutboxRowLeavesTheQueueAndAKeptMessageIsStored(t *testing.T) {
	e := setup(t)
	e.enqueue(t, "stuck", "fine")
	var rows []repository.OutboxRow
	e.system(t, func(ctx context.Context, tx pgx.Tx) (err error) {
		rows, err = repository.LeaseOutbox(ctx, tx, 10, time.Minute, "o")
		return err
	})
	if len(rows) != 2 {
		t.Fatalf("leased %d rows", len(rows))
	}
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return repository.ParkOutboxRow(ctx, tx, rows[0].ID, "message too large", "o")
	})
	var again []repository.OutboxRow
	var pruned, keptRows, kept, envelopes int64
	var payload string
	e.system(t, func(ctx context.Context, tx pgx.Tx) (err error) {
		if _, err = tx.Exec(ctx, `UPDATE outbox SET lease_until = NULL, lease_owner = NULL`); err != nil {
			return err
		}
		if again, err = repository.LeaseOutbox(ctx, tx, 10, time.Minute, "p"); err != nil {
			return err
		}
		if pruned, err = repository.PruneOutbox(ctx, tx, time.Hour); err != nil {
			return err
		}
		if err = repository.SaveDeadMessage(ctx, tx, repository.DeadMessage{Topic: "t", Event: "e", Envelope: []byte(`{"type":"e"}`), Cause: "boom", Attempts: 3}); err != nil {
			return err
		}
		if err = repository.SaveDeadMessage(ctx, tx, repository.DeadMessage{Topic: "t", Envelope: []byte("not json"), Cause: "bad", Attempts: 1}); err != nil {
			return err
		}
		if _, err = tx.Exec(ctx, `UPDATE dead_message SET created_at = now() - interval '31 days' WHERE cause = 'bad'`); err != nil {
			return err
		}
		if err = tx.QueryRow(ctx, `SELECT payload::text FROM outbox WHERE id = $1`, rows[0].ID).Scan(&payload); err != nil {
			return err
		}
		if err = tx.QueryRow(ctx, `SELECT count(*), count(envelope) FROM dead_message`).Scan(&kept, &envelopes); err != nil {
			return err
		}
		keptRows, err = repository.PruneDeadMessages(ctx, tx, 30*24*time.Hour)
		return err
	})
	if len(again) != 1 || again[0].ID != rows[1].ID {
		t.Fatalf("a parked row must not be leased again: %+v", again)
	}
	if payload != `{}` {
		t.Fatalf("a parked row keeps no payload, got %s", payload)
	}
	if kept != 2 || envelopes != 1 {
		t.Fatalf("kept %d messages, %d with an envelope; want 2 and 1 (an envelope that is not JSON is left out)", kept, envelopes)
	}
	if pruned != 0 || keptRows != 1 {
		t.Fatalf("pruned outbox %d (a fresh parked row stays), dead messages %d (only the old one goes)", pruned, keptRows)
	}
}
