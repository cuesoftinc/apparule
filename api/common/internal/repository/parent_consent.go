package repository

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"
)

// Parent consent states on the account (ACCOUNT.parent_consent_state): set
// only for a 13 to 17 account.
const (
	ParentConsentPending  = "pending"
	ParentConsentApproved = "approved"
	ParentConsentDeclined = "declined"
)

// ConsentRequest is one emailed parent consent request.
type ConsentRequest struct {
	ID          string
	AccountID   string
	ParentEmail string
	CreatedAt   time.Time
	ExpiresAt   time.Time
	RemindedAt  *time.Time
	DecidedAt   *time.Time
	Decision    *string
	// The child's account, for the parent's page and the email.
	Username    string
	DisplayName string
	AccountMail string
	State       string
}

const consentRequestColumns = `r.id, r.account_id, r.parent_email, r.created_at, r.expires_at, r.reminded_at, r.decided_at, r.decision,
	a.username, a.display_name, coalesce(a.email, ''), coalesce(a.parent_consent_state, '')`

func scanConsentRequest(row pgx.Row) (*ConsentRequest, error) {
	var c ConsentRequest
	err := row.Scan(&c.ID, &c.AccountID, &c.ParentEmail, &c.CreatedAt, &c.ExpiresAt, &c.RemindedAt, &c.DecidedAt, &c.Decision,
		&c.Username, &c.DisplayName, &c.AccountMail, &c.State)
	if err != nil {
		return nil, translate(err)
	}
	return &c, nil
}

// SetParentConsentState records the account's state; "" clears it.
func SetParentConsentState(ctx context.Context, tx pgx.Tx, accountID, state string) error {
	_, err := tx.Exec(ctx, `UPDATE account SET parent_consent_state = nullif($2, '') WHERE id = $1`, accountID, state)
	return err
}

// ParentConsentStateOf reads the account's state, "" when it has none.
func ParentConsentStateOf(ctx context.Context, tx pgx.Tx, accountID string) (string, error) {
	var state string
	err := tx.QueryRow(ctx, `SELECT coalesce(parent_consent_state, '') FROM account WHERE id = $1`, accountID).Scan(&state)
	return state, translate(err)
}

// LatestConsentRequest is the account's newest request, ErrNotFound when none.
func LatestConsentRequest(ctx context.Context, tx pgx.Tx, accountID string) (*ConsentRequest, error) {
	return scanConsentRequest(tx.QueryRow(ctx, `SELECT `+consentRequestColumns+`
		FROM parent_consent_request r JOIN account a ON a.id = r.account_id
		WHERE r.account_id = $1 ORDER BY r.created_at DESC, r.id DESC LIMIT 1`, accountID))
}

// LockConsentRequest reads one request for update.
func LockConsentRequest(ctx context.Context, tx pgx.Tx, id string) (*ConsentRequest, error) {
	return scanConsentRequest(tx.QueryRow(ctx, `SELECT `+consentRequestColumns+`
		FROM parent_consent_request r JOIN account a ON a.id = r.account_id
		WHERE r.id = $1 FOR UPDATE OF r`, id))
}

// ConsentRequestsSince counts the account's requests made after since.
func ConsentRequestsSince(ctx context.Context, tx pgx.Tx, accountID string, since time.Time) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM parent_consent_request WHERE account_id = $1 AND created_at > $2`, accountID, since).Scan(&n)
	return n, err
}

// InsertConsentRequest stores a new request and closes every open one of the
// account as replaced, so only the newest link works.
func InsertConsentRequest(ctx context.Context, tx pgx.Tx, accountID, parentEmail string, now, expires time.Time) (string, error) {
	if _, err := tx.Exec(ctx, `UPDATE parent_consent_request SET decision = 'replaced', decided_at = $2
		WHERE account_id = $1 AND decided_at IS NULL`, accountID, now); err != nil {
		return "", err
	}
	var id string
	err := tx.QueryRow(ctx, `INSERT INTO parent_consent_request (account_id, parent_email, created_at, expires_at)
		VALUES ($1, $2, $3, $4) RETURNING id`, accountID, parentEmail, now, expires).Scan(&id)
	return id, err
}

// DeleteConsentRequest removes a request whose email could not be sent.
func DeleteConsentRequest(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `DELETE FROM parent_consent_request WHERE id = $1`, id)
	return err
}

// DecideConsentRequest closes an open request with its decision.
func DecideConsentRequest(ctx context.Context, tx pgx.Tx, id, decision string, at time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE parent_consent_request SET decision = $2, decided_at = $3 WHERE id = $1 AND decided_at IS NULL`, id, decision, at)
	return err
}

// CloseOpenConsentRequests closes every open request of the account (the band
// changed, so no link should still decide anything).
func CloseOpenConsentRequests(ctx context.Context, tx pgx.Tx, accountID string, at time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE parent_consent_request SET decision = 'replaced', decided_at = $2
		WHERE account_id = $1 AND decided_at IS NULL`, accountID, at)
	return err
}

// DueConsentReminders are open requests made before cutoff that have not been
// reminded and have not expired at now.
func DueConsentReminders(ctx context.Context, tx pgx.Tx, cutoff, now time.Time) ([]*ConsentRequest, error) {
	return consentRequests(ctx, tx, `SELECT `+consentRequestColumns+`
		FROM parent_consent_request r JOIN account a ON a.id = r.account_id
		WHERE r.decided_at IS NULL AND r.reminded_at IS NULL AND r.created_at <= $1 AND r.expires_at > $2
		ORDER BY r.created_at LIMIT 200 FOR UPDATE OF r SKIP LOCKED`, cutoff, now)
}

// MarkConsentReminded records the reminder.
func MarkConsentReminded(ctx context.Context, tx pgx.Tx, id string, at time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE parent_consent_request SET reminded_at = $2 WHERE id = $1`, id, at)
	return err
}

// ExpiredConsentRequests are open requests whose link has run out at now.
func ExpiredConsentRequests(ctx context.Context, tx pgx.Tx, now time.Time) ([]*ConsentRequest, error) {
	return consentRequests(ctx, tx, `SELECT `+consentRequestColumns+`
		FROM parent_consent_request r JOIN account a ON a.id = r.account_id
		WHERE r.decided_at IS NULL AND r.expires_at <= $1
		ORDER BY r.expires_at LIMIT 200 FOR UPDATE OF r SKIP LOCKED`, now)
}

func consentRequests(ctx context.Context, tx pgx.Tx, sql string, args ...any) ([]*ConsentRequest, error) {
	rows, err := tx.Query(ctx, sql, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []*ConsentRequest
	for rows.Next() {
		c, err := scanConsentRequest(rows)
		if err != nil {
			return nil, err
		}
		out = append(out, c)
	}
	return out, rows.Err()
}
