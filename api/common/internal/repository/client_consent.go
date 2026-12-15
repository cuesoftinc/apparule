package repository

import (
	"context"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
)

// The decisions a consent ask ends in. replaced and cancelled close an ask that nobody answered: a newer link took its
// place, or the designer withdrew it.
const (
	ConsentGranted   = "granted"
	ConsentDeclined  = "declined"
	ConsentReplaced  = "replaced"
	ConsentCancelled = "cancelled"
)

// ClientConsentRow is one ask of a shop customer, with the names its page shows.
type ClientConsentRow struct {
	ID            string
	CustomerID    string
	DesignerID    string
	Channel       string
	RecipientHash string
	CopyHash      string
	// Measures is the JSON the page listed, ["bust", ...].
	Measures    []byte
	CreatedAt   time.Time
	ExpiresAt   time.Time
	SentAt      *time.Time
	OpenedAt    *time.Time
	Decision    *string
	DecidedAt   *time.Time
	TextVersion *string
	AgeBand     *string
	AnsweredBy  *string
	RevokedAt   *time.Time
	// SupersededAt is set on an agreement a later one replaced.
	SupersededAt *time.Time
	// SuspendedAt and ResolvedAt: held for staff review, and when staff settled it (SuspensionOutcome upheld or voided).
	SuspendedAt          *time.Time
	SuspensionOutcome    *string
	SuspensionResolvedAt *time.Time
	// The client's entry and the designer, for the page.
	ClientName    string
	ClientContact string
	DesignerUser  string
	DesignerName  string
}

const clientConsentCols = `k.id, k.customer_id, k.designer_account_id, k.channel, k.recipient_hash, k.copy_hash, k.measures, k.created_at, k.expires_at, k.sent_at, k.opened_at,
	k.decision, k.decided_at, k.text_version, k.age_band, k.answered_by, k.revoked_at, k.superseded_at, k.suspended_at, k.suspension_outcome, k.suspension_resolved_at,
	c.display_name, coalesce(c.contact, ''), d.username, coalesce(nullif(p.display_name, ''), nullif(d.display_name, ''), d.username)`

const clientConsentFrom = ` FROM client_consent k JOIN customer c ON c.id = k.customer_id JOIN account d ON d.id = k.designer_account_id
	LEFT JOIN designer_profile p ON p.account_id = d.id`

func scanClientConsent(r pgx.Row) (*ClientConsentRow, error) { return scanClientConsentFrom(r) }

// scanClientConsentFrom scans a consent row, after the columns in lead.
func scanClientConsentFrom(r pgx.Row, lead ...any) (*ClientConsentRow, error) {
	var c ClientConsentRow
	var customer *string // null once its entry was deleted
	err := r.Scan(append(lead, &c.ID, &customer, &c.DesignerID, &c.Channel, &c.RecipientHash, &c.CopyHash, &c.Measures, &c.CreatedAt, &c.ExpiresAt, &c.SentAt, &c.OpenedAt,
		&c.Decision, &c.DecidedAt, &c.TextVersion, &c.AgeBand, &c.AnsweredBy, &c.RevokedAt, &c.SupersededAt, &c.SuspendedAt, &c.SuspensionOutcome, &c.SuspensionResolvedAt, &c.ClientName, &c.ClientContact, &c.DesignerUser, &c.DesignerName)...)
	if err != nil {
		return nil, translate(err)
	}
	if customer != nil {
		c.CustomerID = *customer
	}
	return &c, nil
}

// LockClientConsentCustomer serialises the sends, the answers and the cancels for one client entry, and the limit
// checks of one recipient, until the transaction ends. The client is always locked first, then the recipient.
func LockClientConsentCustomer(ctx context.Context, tx pgx.Tx, customerID string) error {
	_, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtext('client-consent-customer:' || $1))`, customerID)
	return err
}

func LockClientConsentRecipient(ctx context.Context, tx pgx.Tx, recipientHash string) error {
	_, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtext('client-consent-recipient:' || $1))`, recipientHash)
	return err
}

// InsertClientConsent records an ask before it is sent; it counts toward the limits at once and is removed if the
// message cannot be sent.
func InsertClientConsent(ctx context.Context, tx pgx.Tx, customerID, designerID, workspaceID, channel, recipientHash, copyHash string, measures []byte, now, expires time.Time) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `INSERT INTO client_consent (customer_id, designer_account_id, workspace_id, channel, recipient_hash, copy_hash, measures, created_at, expires_at)
		VALUES ($1, $2, $8, $3, $4, $9, $5, $6, $7) RETURNING id`, customerID, designerID, channel, recipientHash, measures, now, expires, workspaceID, copyHash).Scan(&id)
	return id, translate(err)
}

// MarkClientConsentSent records that the provider accepted the message and closes every other unanswered, sent ask of
// the client entry as replaced, so only the newest sent link decides. An ask closed before its message was accepted
// is never marked (ErrNotFound).
func MarkClientConsentSent(ctx context.Context, tx pgx.Tx, id string, at time.Time) error {
	var customerID *string
	if err := tx.QueryRow(ctx, `UPDATE client_consent SET sent_at = $2 WHERE id = $1 AND sent_at IS NULL AND decided_at IS NULL RETURNING customer_id`,
		id, at).Scan(&customerID); err != nil {
		return translate(err)
	}
	if customerID == nil {
		return nil // the entry was deleted while the message was on its way: nothing left to replace
	}
	_, err := tx.Exec(ctx, `UPDATE client_consent SET decision = 'replaced', decided_at = $3
		WHERE customer_id = $1 AND id <> $2 AND decided_at IS NULL AND sent_at IS NOT NULL`, *customerID, id, at)
	return err
}

func DeleteClientConsent(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `DELETE FROM client_consent WHERE id = $1`, id)
	return err
}

// ClientConsentCustomer is the client entry an ask belongs to, ErrNotFound when there is no such ask.
func ClientConsentCustomer(ctx context.Context, tx pgx.Tx, id string) (string, error) {
	var customerID *string
	err := tx.QueryRow(ctx, `SELECT customer_id FROM client_consent WHERE id = $1`, id).Scan(&customerID)
	if err != nil {
		return "", translate(err)
	}
	if customerID == nil {
		return "", ErrNotFound // its entry was deleted
	}
	return *customerID, nil
}

// LockClientConsent reads one ask with the names its page shows.
func LockClientConsent(ctx context.Context, tx pgx.Tx, id string) (*ClientConsentRow, error) {
	return scanClientConsent(tx.QueryRow(ctx, `SELECT `+clientConsentCols+clientConsentFrom+` WHERE k.id = $1 FOR UPDATE OF k`, id))
}

func MarkClientConsentOpened(ctx context.Context, tx pgx.Tx, id string, at time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE client_consent SET opened_at = $2 WHERE id = $1 AND opened_at IS NULL`, id, at)
	return err
}

// DecideClientConsent closes an unanswered ask with the customer's answer.
func DecideClientConsent(ctx context.Context, tx pgx.Tx, id, decision, textVersion, ageBand, answeredBy string, at time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE client_consent SET decision = $2, decided_at = $3, text_version = $4, age_band = $5, answered_by = $6
		WHERE id = $1 AND decided_at IS NULL`, id, decision, at, textVersion, ageBand, answeredBy)
	return err
}

// SupersedeClientConsents marks every earlier agreement of the client entry as replaced by the agreement just given.
func SupersedeClientConsents(ctx context.Context, tx pgx.Tx, customerID, keepID string, at time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE client_consent SET superseded_at = $3 WHERE customer_id = $1 AND id <> $2 AND decision = 'granted' AND superseded_at IS NULL`,
		customerID, keepID, at)
	return err
}

// RevokeClientConsent records that a granted answer was withdrawn.
func RevokeClientConsent(ctx context.Context, tx pgx.Tx, id string, at time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE client_consent SET revoked_at = $2 WHERE id = $1 AND decision = 'granted' AND revoked_at IS NULL`, id, at)
	return err
}

// CancelClientConsents withdraws every ask of the client entry that nobody answered.
func CancelClientConsents(ctx context.Context, tx pgx.Tx, customerID string, at time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE client_consent SET decision = 'cancelled', decided_at = $2 WHERE customer_id = $1 AND decided_at IS NULL`, customerID, at)
	return err
}

// LatestClientConsents is the newest ask of each client entry named that was sent and not replaced or cancelled: the
// one whose state the designer reads. It reads every member's rows, so it runs under Bypass after the caller's
// access to the entries is checked.
func LatestClientConsents(ctx context.Context, tx pgx.Tx, customerIDs []string) (map[string]*ClientConsentRow, error) {
	out := map[string]*ClientConsentRow{}
	if len(customerIDs) == 0 {
		return out, nil
	}
	rows, err := tx.Query(ctx, `SELECT DISTINCT ON (k.customer_id) `+clientConsentCols+clientConsentFrom+`
		WHERE k.customer_id = ANY($1::uuid[]) AND k.sent_at IS NOT NULL AND (k.decision IS NULL OR k.decision IN ('granted', 'declined'))
		ORDER BY k.customer_id, k.created_at DESC, k.id DESC`, customerIDs)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		c, err := scanClientConsent(rows)
		if err != nil {
			return nil, err
		}
		out[c.CustomerID] = c
	}
	return out, rows.Err()
}

// LastClientConsentAt is when the newest ask for a client entry was made, nil when none was.
// It reads the entry's asks and the workspace's asks to the same recipient, which outlive a deleted entry.
func LastClientConsentAt(ctx context.Context, tx pgx.Tx, customerID, designerID, workspaceID, recipientHash string) (*time.Time, error) {
	var at *time.Time
	err := tx.QueryRow(ctx, `SELECT max(created_at) FROM client_consent WHERE customer_id = $1 OR (recipient_hash = $4 AND (designer_account_id = $2 OR workspace_id = $3))`,
		customerID, designerID, workspaceID, recipientHash).Scan(&at)
	return at, err
}

// LastClientConsentEndAt is when the customer last declined or withdrew, nil when never.
// Like LastClientConsentAt it also reads the workspace's asks to the same recipient.
func LastClientConsentEndAt(ctx context.Context, tx pgx.Tx, customerID, designerID, workspaceID, recipientHash string) (*time.Time, error) {
	var at *time.Time
	err := tx.QueryRow(ctx, `SELECT max(CASE WHEN decision = 'declined' THEN decided_at ELSE revoked_at END) FROM client_consent
		WHERE (customer_id = $1 OR (recipient_hash = $4 AND (designer_account_id = $2 OR workspace_id = $3))) AND (decision = 'declined' OR revoked_at IS NOT NULL)`,
		customerID, designerID, workspaceID, recipientHash).Scan(&at)
	return at, err
}

// ClientConsentsBy counts the asks a designer made since a time.
func ClientConsentsBy(ctx context.Context, tx pgx.Tx, designerID string, since time.Time) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM client_consent WHERE designer_account_id = $1 AND created_at > $2`, designerID, since).Scan(&n)
	return n, err
}

// ClientConsentsTo counts the asks any designer made to one recipient since a time; under Bypass.
func ClientConsentsTo(ctx context.Context, tx pgx.Tx, recipientHash string, since time.Time) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM client_consent WHERE recipient_hash = $1 AND created_at > $2`, recipientHash, since).Scan(&n)
	return n, err
}

// ClientConsentClosed reports whether an ask was answered, replaced or cancelled, and locks its row until the
// transaction ends, so a cancel waits for a delivery that has passed this check. An ask that is gone reads closed.
func ClientConsentClosed(ctx context.Context, tx pgx.Tx, id string) (bool, error) {
	var closed bool
	err := tx.QueryRow(ctx, `SELECT decided_at IS NOT NULL FROM client_consent WHERE id = $1 FOR UPDATE`, id).Scan(&closed)
	if err != nil {
		return true, ignoreNoRows(err)
	}
	return closed, nil
}

// DeleteClientSessions removes every measurement session of a client entry with its measurements, photos and exports.
// The caller deletes the stored objects (ClientCaptureKeys, read first) once the transaction commits.
func DeleteClientSessions(ctx context.Context, tx pgx.Tx, customerID string) error {
	_, err := tx.Exec(ctx, `DELETE FROM measurement_session WHERE customer_id = $1`, customerID)
	return err
}

// FirstConflictingConsent is the first agreement of the client entry given after a time to a recipient other than
// the one named: the point from which what is held for the entry may belong to someone else. Nil when there is none.
func FirstConflictingConsent(ctx context.Context, tx pgx.Tx, customerID string, after time.Time, recipientHash string) (*ClientConsentRow, error) {
	return scanClientConsentOrNil(tx.QueryRow(ctx, `SELECT `+clientConsentCols+clientConsentFrom+`
		WHERE k.customer_id = $1 AND k.decision = 'granted' AND k.decided_at > $2 AND k.recipient_hash <> $3
		ORDER BY k.decided_at ASC LIMIT 1`, customerID, after, recipientHash))
}

// RunStart is when the unbroken run of agreements to one recipient that ends with the agreement given at "at" began: the
// earliest agreement to that recipient with no agreement to another recipient between it and "at".
func RunStart(ctx context.Context, tx pgx.Tx, customerID string, at time.Time, recipientHash string) (time.Time, error) {
	var start time.Time
	err := tx.QueryRow(ctx, `SELECT min(decided_at) FROM client_consent
		WHERE customer_id = $1 AND decision = 'granted' AND recipient_hash = $3 AND decided_at <= $2
		AND decided_at > coalesce((SELECT max(decided_at) FROM client_consent
			WHERE customer_id = $1 AND decision = 'granted' AND recipient_hash <> $3 AND decided_at < $2), '-infinity'::timestamptz)`,
		customerID, at, recipientHash).Scan(&start)
	return start, err
}

// StandingConsent is the entry's agreement that stands now: granted, not withdrawn and not replaced. Nil when none.
func StandingConsent(ctx context.Context, tx pgx.Tx, customerID string) (*ClientConsentRow, error) {
	return scanClientConsentOrNil(tx.QueryRow(ctx, `SELECT `+clientConsentCols+clientConsentFrom+`
		WHERE k.customer_id = $1 AND k.decision = 'granted' AND k.revoked_at IS NULL AND k.superseded_at IS NULL
		ORDER BY k.decided_at DESC LIMIT 1`, customerID))
}

// SuspendClientConsent holds an agreement for staff review.
func SuspendClientConsent(ctx context.Context, tx pgx.Tx, id string, at time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE client_consent SET suspended_at = coalesce(suspended_at, $2)
		WHERE id = $1 AND decision = 'granted' AND revoked_at IS NULL AND suspension_resolved_at IS NULL`, id, at)
	return err
}

// ResolveClientConsentSuspension records staff's decision. A void also withdraws the agreement.
func ResolveClientConsentSuspension(ctx context.Context, tx pgx.Tx, id, outcome string, at time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE client_consent SET suspension_outcome = $2, suspension_resolved_at = $3,
		revoked_at = CASE WHEN $2 = 'voided' THEN coalesce(revoked_at, $3) ELSE revoked_at END
		WHERE id = $1 AND suspended_at IS NOT NULL AND suspension_resolved_at IS NULL`, id, outcome, at)
	return err
}

// CloseConsentConflictReport closes the open staff report that names an agreement.
func CloseConsentConflictReport(ctx context.Context, tx pgx.Tx, consentID, staffID string, at time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE report SET status = 'actioned', action = 'dismiss', actioned_by = $2, actioned_at = $3
		WHERE source = 'system' AND status = 'open' AND subject_kind = 'account' AND detail LIKE $1`, "Consent conflict:%Consent id: "+consentID+"%", staffID, at)
	return err
}

func scanClientConsentOrNil(r pgx.Row) (*ClientConsentRow, error) {
	c, err := scanClientConsent(r)
	if err == ErrNotFound {
		return nil, nil
	}
	return c, err
}

// ClientSessionsBetween lists the entry's sessions recorded from one time up to another.
func ClientSessionsBetween(ctx context.Context, tx pgx.Tx, customerID string, from, to time.Time) ([]string, error) {
	return ids(ctx, tx, `SELECT id::text FROM measurement_session WHERE customer_id = $1 AND created_at >= $2 AND created_at < $3`, customerID, from, to)
}

// RevokeClientCopiesCovering ends and clears the copy links an agreement covered: every copy whose measurements were taken
// from one time up to another (measured_at, not when the copy went out), and every copy sent to the agreement's recipient.
func RevokeClientCopiesCovering(ctx context.Context, tx pgx.Tx, customerID string, from, to time.Time, copyHash string, at time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE client_copy SET revoked_at = coalesce(revoked_at, $5), measurements = '[]'::jsonb, measured_at = NULL
		WHERE customer_id = $1 AND (recipient_hash = $4 OR (measured_at >= $2 AND measured_at < $3))`, customerID, from, to, copyHash, at)
	return err
}

// SessionObjectKeys lists the stored photos and exports of the sessions named.
func SessionObjectKeys(ctx context.Context, tx pgx.Tx, sessionIDs []string) ([]string, error) {
	rows, err := tx.Query(ctx, `SELECT object_key FROM capture_asset WHERE session_id = ANY($1::uuid[])
		UNION SELECT object_key FROM session_export WHERE session_id = ANY($1::uuid[])`, sessionIDs)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var keys []string
	for rows.Next() {
		var k string
		if err := rows.Scan(&k); err != nil {
			return nil, err
		}
		keys = append(keys, k)
	}
	return keys, rows.Err()
}

// DeleteSessionsByID removes the sessions named with their measurements, photos and exports.
func DeleteSessionsByID(ctx context.Context, tx pgx.Tx, sessionIDs []string) error {
	_, err := tx.Exec(ctx, `DELETE FROM measurement_session WHERE id = ANY($1::uuid[])`, sessionIDs)
	return err
}

// ClientContact is an entry's contact, empty when it has none.
func ClientContact(ctx context.Context, tx pgx.Tx, customerID string) (string, error) {
	var c string
	err := tx.QueryRow(ctx, `SELECT coalesce(contact, '') FROM customer WHERE id = $1`, customerID).Scan(&c)
	return c, translate(err)
}

// ClientContacts is the contact of each entry, "" for an entry with none, in one query.
func ClientContacts(ctx context.Context, tx pgx.Tx, ids []string) (map[string]string, error) {
	rows, err := tx.Query(ctx, `SELECT id::text, coalesce(contact, '') FROM customer WHERE id = ANY($1::uuid[])`, ids)
	if err != nil {
		return nil, translate(err)
	}
	defer rows.Close()
	out := map[string]string{}
	for rows.Next() {
		var id, contact string
		if err := rows.Scan(&id, &contact); err != nil {
			return nil, translate(err)
		}
		out[id] = contact
	}
	return out, translate(rows.Err())
}

// LatestConsentsToRecipients is LatestConsentToRecipient for many entries in one query: hashes maps an entry to the
// hash of its contact, and the result maps an entry to the newest sent ask to that contact made for another entry.
func LatestConsentsToRecipients(ctx context.Context, tx pgx.Tx, hashes map[string]string) (map[string]*ClientConsentRow, error) {
	out := map[string]*ClientConsentRow{}
	if len(hashes) == 0 {
		return out, nil
	}
	ids, hs := make([]string, 0, len(hashes)), make([]string, 0, len(hashes))
	for id, h := range hashes {
		ids, hs = append(ids, id), append(hs, h)
	}
	rows, err := tx.Query(ctx, `SELECT DISTINCT ON (t.cid) t.cid::text, `+strings.Replace(clientConsentCols, "c.display_name,", "coalesce(c.display_name, ''),", 1)+`
		FROM unnest($1::uuid[], $2::text[]) AS t(cid, h)
		JOIN customer e ON e.id = t.cid
		JOIN client_consent k ON k.recipient_hash = t.h AND k.workspace_id = e.workspace_id
		LEFT JOIN customer c ON c.id = k.customer_id JOIN account d ON d.id = k.designer_account_id
		LEFT JOIN designer_profile p ON p.account_id = d.id
		WHERE k.customer_id IS DISTINCT FROM t.cid AND k.sent_at IS NOT NULL AND (k.decision IS NULL OR k.decision IN ('granted', 'declined'))
		ORDER BY t.cid, k.created_at DESC, k.id DESC`, ids, hs)
	if err != nil {
		return nil, translate(err)
	}
	defer rows.Close()
	for rows.Next() {
		var cid string
		r, err := scanClientConsentFrom(rows, &cid)
		if err != nil {
			return nil, err
		}
		out[cid] = r
	}
	return out, translate(rows.Err())
}

// LatestConsentToRecipient is the newest sent ask, in the entry's workspace, to a recipient, made for another entry or for
// an entry that was deleted. A designer who deletes an entry and makes it again for the same contact inherits it.
func LatestConsentToRecipient(ctx context.Context, tx pgx.Tx, customerID, recipientHash string) (*ClientConsentRow, error) {
	return scanClientConsentOrNil(tx.QueryRow(ctx, `SELECT `+strings.Replace(clientConsentCols, "c.display_name,", "coalesce(c.display_name, ''),", 1)+`
		FROM client_consent k LEFT JOIN customer c ON c.id = k.customer_id JOIN account d ON d.id = k.designer_account_id
		LEFT JOIN designer_profile p ON p.account_id = d.id
		WHERE k.workspace_id = (SELECT workspace_id FROM customer WHERE id = $1) AND k.recipient_hash = $2
		AND k.customer_id IS DISTINCT FROM $1::uuid AND k.sent_at IS NOT NULL AND (k.decision IS NULL OR k.decision IN ('granted', 'declined'))
		ORDER BY k.created_at DESC, k.id DESC LIMIT 1`, customerID, recipientHash))
}
