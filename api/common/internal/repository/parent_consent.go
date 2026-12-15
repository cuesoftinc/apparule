package repository

import (
	"context"
	"encoding/json"
	"errors"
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
	// ParentName is what the child gave for the parent; blank once forgotten with the address.
	ParentName string
	CreatedAt  time.Time
	ExpiresAt  time.Time
	// SentAt is set once the email was accepted; an unsent request decides nothing.
	SentAt     *time.Time
	RemindedAt *time.Time
	DecidedAt  *time.Time
	Decision   *string
	// The child's account, for the parent's page and the email.
	Username    string
	DisplayName string
	AccountMail string
	State       string
}

const consentRequestColumns = `r.id, r.account_id, r.parent_email, coalesce(r.parent_name, ''), r.created_at, r.expires_at, r.sent_at, r.reminded_at, r.decided_at, r.decision,
	a.username, a.display_name, coalesce(a.email, ''), coalesce(a.parent_consent_state, '')`

func scanConsentRequest(row pgx.Row) (*ConsentRequest, error) {
	var c ConsentRequest
	err := row.Scan(&c.ID, &c.AccountID, &c.ParentEmail, &c.ParentName, &c.CreatedAt, &c.ExpiresAt, &c.SentAt, &c.RemindedAt, &c.DecidedAt, &c.Decision,
		&c.Username, &c.DisplayName, &c.AccountMail, &c.State)
	if err != nil {
		return nil, translate(err)
	}
	return &c, nil
}

// SetParentConsentState records the account's state; "" clears it.
func SetParentConsentState(ctx context.Context, tx pgx.Tx, accountID, state string) error {
	TouchAuth(tx, accountID)
	_, err := tx.Exec(ctx, `UPDATE account SET parent_consent_state = nullif($2, '') WHERE id = $1`, accountID, state)
	return err
}

// LockParentConsentState reads the account's state for update: every
// writer of a consent decision or a newly sent link takes it first, so they
// run one after another.
func LockParentConsentState(ctx context.Context, tx pgx.Tx, accountID string) (string, error) {
	var state string
	err := tx.QueryRow(ctx, `SELECT coalesce(parent_consent_state, '') FROM account WHERE id = $1 FOR UPDATE`, accountID).Scan(&state)
	return state, translate(err)
}

// ConsentRequestAccount is the account a request belongs to, ErrNotFound
// when there is no such request.
func ConsentRequestAccount(ctx context.Context, tx pgx.Tx, id string) (string, error) {
	var accountID string
	err := tx.QueryRow(ctx, `SELECT account_id FROM parent_consent_request WHERE id = $1`, id).Scan(&accountID)
	return accountID, translate(err)
}

// WithdrawConsentRequest turns an approval into a decline at at: the parent
// took it back from the same link.
func WithdrawConsentRequest(ctx context.Context, tx pgx.Tx, id string, at time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE parent_consent_request SET decision = 'declined', decided_at = $2 WHERE id = $1 AND decision = 'approved'`, id, at)
	return err
}

// ParentConsentStateOf reads the account's state, "" when it has none.
func ParentConsentStateOf(ctx context.Context, tx pgx.Tx, accountID string) (string, error) {
	var state string
	err := tx.QueryRow(ctx, `SELECT coalesce(parent_consent_state, '') FROM account WHERE id = $1`, accountID).Scan(&state)
	return state, translate(err)
}

// LatestConsentRequest is the account's newest sent request, ErrNotFound when none.
func LatestConsentRequest(ctx context.Context, tx pgx.Tx, accountID string) (*ConsentRequest, error) {
	return scanConsentRequest(tx.QueryRow(ctx, `SELECT `+consentRequestColumns+`
		FROM parent_consent_request r JOIN account a ON a.id = r.account_id
		WHERE r.account_id = $1 AND r.sent_at IS NOT NULL ORDER BY r.created_at DESC, r.id DESC LIMIT 1`, accountID))
}

// CurrentConsentRequest is the sent request GET /me shows: the newest one
// still open, else the newest one, ErrNotFound when none was sent.
func CurrentConsentRequest(ctx context.Context, tx pgx.Tx, accountID string) (*ConsentRequest, error) {
	return scanConsentRequest(tx.QueryRow(ctx, `SELECT `+consentRequestColumns+`
		FROM parent_consent_request r JOIN account a ON a.id = r.account_id
		WHERE r.account_id = $1 AND r.sent_at IS NOT NULL
		ORDER BY r.decided_at IS NULL DESC, r.created_at DESC, r.id DESC LIMIT 1`, accountID))
}

// DeclinedConsentEmail is the address of the newest parent or guardian who
// declined the account, "" when nobody has.
func DeclinedConsentEmail(ctx context.Context, tx pgx.Tx, accountID string) (string, error) {
	var email string
	err := tx.QueryRow(ctx, `SELECT parent_email FROM parent_consent_request
		WHERE account_id = $1 AND decision = 'declined' ORDER BY decided_at DESC LIMIT 1`, accountID).Scan(&email)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", nil
	}
	return email, err
}

// DeclinedConsentAt is when the newest decline was made.
func DeclinedConsentAt(ctx context.Context, tx pgx.Tx, accountID string) (time.Time, error) {
	var at time.Time
	err := tx.QueryRow(ctx, `SELECT decided_at FROM parent_consent_request
		WHERE account_id = $1 AND decision = 'declined' ORDER BY decided_at DESC LIMIT 1`, accountID).Scan(&at)
	return at, translate(err)
}

// ConsentRequestsTo counts the account's requests to one address made after
// since. Another account's requests never count, so nobody can use up the
// links a child may send to their own parent.
func ConsentRequestsTo(ctx context.Context, tx pgx.Tx, accountID, parentEmail string, since time.Time) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM parent_consent_request WHERE account_id = $1 AND parent_email = $2 AND created_at > $3`,
		accountID, parentEmail, since).Scan(&n)
	return n, err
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

// InsertConsentRequest stores a new request, not yet sent. Every earlier
// link keeps working until MarkConsentSent replaces it, so an email that
// fails never kills a link the parent already holds.
func InsertConsentRequest(ctx context.Context, tx pgx.Tx, accountID, parentEmail, parentName string, now, expires time.Time) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `INSERT INTO parent_consent_request (account_id, parent_email, parent_name, created_at, expires_at)
		VALUES ($1, $2, $3, $4, $5) RETURNING id`, accountID, parentEmail, parentName, now, expires).Scan(&id)
	return id, err
}

// MarkConsentSent records that the request's email was accepted, and closes
// every other open, sent request of the account as replaced, so only the
// newest sent link works. A request closed before its email was accepted is
// never marked (ErrNotFound), and one whose email is still going out is left
// open: whichever is accepted last replaces the other.
func MarkConsentSent(ctx context.Context, tx pgx.Tx, id string, at time.Time) (accountID string, err error) {
	if err := tx.QueryRow(ctx, `UPDATE parent_consent_request SET sent_at = $2
		WHERE id = $1 AND sent_at IS NULL AND decided_at IS NULL
		RETURNING account_id`, id, at).Scan(&accountID); err != nil {
		return "", translate(err)
	}
	_, err = tx.Exec(ctx, `UPDATE parent_consent_request SET decision = 'replaced', decided_at = $3
		WHERE account_id = $1 AND id <> $2 AND decided_at IS NULL AND sent_at IS NOT NULL`, accountID, id, at)
	return accountID, err
}

// DeleteConsentRequest removes a request whose email could not be sent.
func DeleteConsentRequest(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `DELETE FROM parent_consent_request WHERE id = $1`, id)
	return err
}

// DecideConsentRequest closes an open request with its decision. An approval
// stores the terms and privacy versions the account had accepted, so the
// agreement is kept per document version.
func DecideConsentRequest(ctx context.Context, tx pgx.Tx, id, decision string, at time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE parent_consent_request r SET decision = $2, decided_at = $3,
		agreed_versions = CASE WHEN $2 = 'approved' THEN
			(SELECT coalesce(jsonb_object_agg(l.document, l.version), '{}'::jsonb) FROM (
				SELECT DISTINCT ON (c.document) c.document, c.version FROM consent_record c
				WHERE c.account_id = r.account_id AND c.document IN ('tos', 'privacy') ORDER BY c.document, c.seq DESC) l)
		END
		WHERE r.id = $1 AND r.decided_at IS NULL`, id, decision, at)
	return err
}

// ParentAgreedVersions are the document versions the newest approval covers;
// nil when no parent approved.
func ParentAgreedVersions(ctx context.Context, tx pgx.Tx, accountID string) (map[string]string, error) {
	var raw []byte
	err := tx.QueryRow(ctx, `SELECT agreed_versions FROM parent_consent_request
		WHERE account_id = $1 AND decision = 'approved' AND agreed_versions IS NOT NULL ORDER BY decided_at DESC LIMIT 1`, accountID).Scan(&raw)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	var out map[string]string
	return out, json.Unmarshal(raw, &out)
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
		WHERE r.decided_at IS NULL AND r.sent_at IS NOT NULL AND r.reminded_at IS NULL AND r.created_at <= $1 AND r.expires_at > $2
		ORDER BY r.created_at LIMIT 200 FOR UPDATE OF r SKIP LOCKED`, cutoff, now)
}

// MarkConsentReminded claims the reminder before it is sent, so two sweeps
// never send it twice.
func MarkConsentReminded(ctx context.Context, tx pgx.Tx, id string, at time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE parent_consent_request SET reminded_at = $2 WHERE id = $1`, id, at)
	return err
}

// UnmarkConsentReminded gives back a reminder that could not be sent, so the
// next sweep tries it again.
func UnmarkConsentReminded(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `UPDATE parent_consent_request SET reminded_at = NULL WHERE id = $1 AND decided_at IS NULL`, id)
	return err
}

// ForgetConsentAddresses blanks the parent's address and name on every request that
// was replaced or ran out before cutoff, the account's newest included. The
// declined address stays (only that parent may be asked again), and so does
// the one that approved (the record of who agreed).
func ForgetConsentAddresses(ctx context.Context, tx pgx.Tx, cutoff time.Time) (int64, error) {
	tag, err := tx.Exec(ctx, `UPDATE parent_consent_request SET parent_email = '', parent_name = NULL
		WHERE decision IN ('replaced', 'expired') AND decided_at < $1 AND (parent_email <> '' OR parent_name IS NOT NULL)`, cutoff)
	return tag.RowsAffected(), err
}

// ExpiredConsentRequests are open requests whose link has run out at now.
func ExpiredConsentRequests(ctx context.Context, tx pgx.Tx, now time.Time) ([]*ConsentRequest, error) {
	return consentRequests(ctx, tx, `SELECT `+consentRequestColumns+`
		FROM parent_consent_request r JOIN account a ON a.id = r.account_id
		WHERE r.decided_at IS NULL AND r.sent_at IS NOT NULL AND r.expires_at <= $1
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
