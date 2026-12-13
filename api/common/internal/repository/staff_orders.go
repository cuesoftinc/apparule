package repository

import (
	"context"
	"errors"
	"time"

	"github.com/jackc/pgx/v5"
)

// Staff reads of a disputed order (flows/trust-safety.md): which orders staff may open, the audit trail of what they read, and what they write.

// StaffCanRead reports whether the order has a dispute, now or before: those are the only orders staff open.
func StaffCanRead(ctx context.Context, tx pgx.Tx, id string) error {
	var ok bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM request r LEFT JOIN payment p ON p.request_id = r.id
		WHERE r.id = $1 AND (r.status = 'disputed' OR r.dispute_reason IS NOT NULL OR p.chargeback IS NOT NULL))`, id).Scan(&ok)
	if err != nil {
		return err
	}
	if !ok {
		return ErrNotFound
	}
	return nil
}

// StaffCanWrite reports whether the order's dispute is open: support writes into the thread only then.
func StaffCanWrite(ctx context.Context, tx pgx.Tx, id string) (bool, error) {
	var ok bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM request r LEFT JOIN payment p ON p.request_id = r.id
		WHERE r.id = $1 AND (r.status = 'disputed' OR p.chargeback = 'open'))`, id).Scan(&ok)
	return ok, err
}

// RecordStaffRead keeps that a staff member read or wrote an order, in the transaction that did it.
func RecordStaffRead(ctx context.Context, tx pgx.Tx, staffID, requestID, action string) error {
	_, err := tx.Exec(ctx, `INSERT INTO staff_read_audit (staff_id, request_id, action) VALUES ($1, $2, $3)`, staffID, requestID, action)
	return err
}

// RecordStaffListed keeps each order a staff member saw in the disputes list.
func RecordStaffListed(ctx context.Context, tx pgx.Tx, staffID string, requestIDs []string) error {
	if len(requestIDs) == 0 {
		return nil
	}
	_, err := tx.Exec(ctx, `INSERT INTO staff_read_audit (staff_id, request_id, action)
		SELECT $1, id, 'list_disputes' FROM unnest($2::uuid[]) AS id`, staffID, requestIDs)
	return err
}

// StaffRead is one row of the audit trail.
type StaffRead struct {
	StaffID   *string
	RequestID string
	Action    string
	At        time.Time
}

// StaffReads lists what staff read of one order, oldest first.
func StaffReads(ctx context.Context, tx pgx.Tx, requestID string) ([]StaffRead, error) {
	rows, err := tx.Query(ctx, `SELECT staff_id::text, request_id::text, action, created_at FROM staff_read_audit
		WHERE request_id = $1 ORDER BY id`, requestID)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*StaffRead, error) {
		var a StaffRead
		return &a, r.Scan(&a.StaffID, &a.RequestID, &a.Action, &a.At)
	})
}

// InsertStaffMessage adds support's message to an order's thread.
func InsertStaffMessage(ctx context.Context, tx pgx.Tx, requestID, staffID, body string) (string, time.Time, error) {
	var id string
	var at time.Time
	err := tx.QueryRow(ctx, `INSERT INTO thread_message (request_id, author_account_id, author_is_designer, author_is_staff, body)
		VALUES ($1, $2, false, true, $3) RETURNING id, created_at`, requestID, staffID, body).Scan(&id, &at)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", time.Time{}, ErrNotFound
	}
	return id, at, err
}
