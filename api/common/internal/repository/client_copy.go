package repository

import (
	"context"
	"errors"
	"time"

	"github.com/jackc/pgx/v5"
)

// ClientCopyRow is one sent copy with what its link's page shows: the client's
// entry and the designer who sent it.
type ClientCopyRow struct {
	ID            string
	CustomerID    string
	RecipientHash string
	CreatedAt     time.Time
	ExpiresAt     time.Time
	SentAt        *time.Time
	OpenedAt      *time.Time
	RevokedAt     *time.Time
	ClientName    string
	DesignerUser  string
	DesignerName  string
	// Measurements is the JSON the copy was sent with, [{name, value_cm}].
	Measurements []byte
	MeasuredAt   *time.Time
}

// InsertClientCopy records a copy before it is sent; it counts toward the
// limits at once and is removed if the message cannot be sent.
func InsertClientCopy(ctx context.Context, tx pgx.Tx, customerID, designerAccountID, channel, recipientHash string, measurements []byte, measuredAt *time.Time, now, expires time.Time) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `INSERT INTO client_copy (customer_id, designer_account_id, channel, recipient_hash, measurements, measured_at, consent_confirmed_at, created_at, expires_at)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $7, $8) RETURNING id`, customerID, designerAccountID, channel, recipientHash, measurements, measuredAt, now, expires).Scan(&id)
	return id, translate(err)
}

// LockClientCopyActors serialises the limit checks and the insert of copies to one recipient and for one client entry
// until the transaction ends: two sends that pass the checks together would both count the same quota.
func LockClientCopyActors(ctx context.Context, tx pgx.Tx, customerID, recipientHash string) error {
	// Always the client first, then the recipient, so two sends never wait on each other in a circle.
	_, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtext('client-copy-customer:' || $1)), pg_advisory_xact_lock(hashtext('client-copy-recipient:' || $2))`, customerID, recipientHash)
	return err
}

// RevokeClientCopies closes every link of a client entry, whoever in the workspace sent it, and drops the values
// they were sent with: the entry's contact changed, its measurements were deleted or edited, or the designer withdrew
// the copies. It reads every member's rows, so it runs under Bypass or AsSystem after the caller's access is checked.
func RevokeClientCopies(ctx context.Context, tx pgx.Tx, customerID string, at time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE client_copy SET revoked_at = coalesce(revoked_at, $2), measurements = '[]'::jsonb, measured_at = NULL
		WHERE customer_id = $1`, customerID, at)
	return err
}

// ClientCopyClosed reports whether a copy was revoked or its recipient opted out, and locks its row until the
// transaction ends, so a revoke or opt-out waits for a delivery that has passed this check. A copy that is gone reads closed.
func ClientCopyClosed(ctx context.Context, tx pgx.Tx, id string) (bool, error) {
	var closed *bool
	err := tx.QueryRow(ctx, `SELECT k.revoked_at IS NOT NULL OR EXISTS (SELECT 1 FROM client_copy_optout o WHERE o.recipient_hash = k.recipient_hash)
		FROM client_copy k WHERE k.id = $1 FOR UPDATE OF k`, id).Scan(&closed)
	if err != nil {
		return true, ignoreNoRows(err)
	}
	return *closed, nil
}

// MarkClientCopySent records that the provider accepted the message.
func MarkClientCopySent(ctx context.Context, tx pgx.Tx, id string, at time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE client_copy SET sent_at = $2 WHERE id = $1`, id, at)
	return err
}

func DeleteClientCopy(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `DELETE FROM client_copy WHERE id = $1`, id)
	return err
}

// LastClientCopyAt is when the newest copy for a client entry was made, nil when none was.
func LastClientCopyAt(ctx context.Context, tx pgx.Tx, customerID string) (*time.Time, error) {
	var at *time.Time
	err := tx.QueryRow(ctx, `SELECT max(created_at) FROM client_copy WHERE customer_id = $1`, customerID).Scan(&at)
	return at, err
}

// ClientCopiesBy counts the copies a designer made since a time.
func ClientCopiesBy(ctx context.Context, tx pgx.Tx, designerAccountID string, since time.Time) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM client_copy WHERE designer_account_id = $1 AND created_at > $2`, designerAccountID, since).Scan(&n)
	return n, err
}

// ClientCopiesTo counts the copies any designer made to one recipient since a
// time. It reads every designer's rows, so it runs under Bypass.
func ClientCopiesTo(ctx context.Context, tx pgx.Tx, recipientHash string, since time.Time) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM client_copy WHERE recipient_hash = $1 AND created_at > $2`, recipientHash, since).Scan(&n)
	return n, err
}

// ClientCopyOptedOut reports whether a recipient asked for no more copies; under Bypass.
func ClientCopyOptedOut(ctx context.Context, tx pgx.Tx, recipientHash string) (bool, error) {
	var out bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM client_copy_optout WHERE recipient_hash = $1)`, recipientHash).Scan(&out)
	return out, err
}

// OptOutOfClientCopies stops every designer's copies to a recipient and
// closes the links already sent to it.
func OptOutOfClientCopies(ctx context.Context, tx pgx.Tx, recipientHash string, at time.Time) error {
	if _, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtext('client-copy-recipient:' || $1))`, recipientHash); err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, `INSERT INTO client_copy_optout (recipient_hash, created_at) VALUES ($1, $2) ON CONFLICT DO NOTHING`, recipientHash, at); err != nil {
		return err
	}
	_, err := tx.Exec(ctx, `UPDATE client_copy SET revoked_at = coalesce(revoked_at, $2), measurements = '[]'::jsonb, measured_at = NULL
		WHERE recipient_hash = $1`, recipientHash, at)
	return err
}

// LockClientCopy reads a copy with the names its page shows.
func LockClientCopy(ctx context.Context, tx pgx.Tx, id string) (*ClientCopyRow, error) {
	var c ClientCopyRow
	err := tx.QueryRow(ctx, `SELECT k.id, k.customer_id, k.recipient_hash, k.created_at, k.expires_at, k.sent_at, k.opened_at, k.revoked_at,
			c.display_name, d.username, coalesce(nullif(p.display_name, ''), nullif(d.display_name, ''), d.username), k.measurements, k.measured_at
		FROM client_copy k JOIN customer c ON c.id = k.customer_id JOIN account d ON d.id = k.designer_account_id
		LEFT JOIN designer_profile p ON p.account_id = d.id
		WHERE k.id = $1 FOR UPDATE OF k`, id).Scan(&c.ID, &c.CustomerID, &c.RecipientHash, &c.CreatedAt, &c.ExpiresAt, &c.SentAt, &c.OpenedAt, &c.RevokedAt,
		&c.ClientName, &c.DesignerUser, &c.DesignerName, &c.Measurements, &c.MeasuredAt)
	if err != nil {
		return nil, translate(err)
	}
	return &c, nil
}

func MarkClientCopyOpened(ctx context.Context, tx pgx.Tx, id string, at time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE client_copy SET opened_at = $2 WHERE id = $1 AND opened_at IS NULL`, id, at)
	return err
}

func ignoreNoRows(err error) error {
	if errors.Is(err, pgx.ErrNoRows) {
		return nil
	}
	return err
}
