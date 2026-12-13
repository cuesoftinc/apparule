package repository

import (
	"context"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// ClientRow is a client book entry with the ids the service layer needs.
type ClientRow struct {
	model.Client
	// LinkedAccountID is the client's Apparule account while their share is
	// active; empty otherwise.
	LinkedAccountID string
}

const clientCols = `c.id, c.display_name, coalesce(c.contact, ''), c.notes, c.measurement_template, c.origin, c.created_at, c.updated_at,
	sh.id, sh.status, sh.requested_by, ca.username, ca.display_name, ca.avatar_url, sh.consented_at, sh.revoked_at, sh.client_account_id::text, coalesce(ca.parent_held, false),
	(SELECT count(*) FROM measurement_session s WHERE s.customer_id = c.id AND s.status IN ('pending_save', 'complete')),
	(SELECT max(s.created_at) FROM measurement_session s WHERE s.customer_id = c.id AND s.status IN ('pending_save', 'complete'))`

const clientFrom = ` FROM customer c
	LEFT JOIN client_share sh ON sh.customer_id = c.id
	LEFT JOIN account ca ON ca.id = sh.client_account_id`

func scanClient(r pgx.Row) (*ClientRow, error) {
	var c ClientRow
	var shareID, status, requestedBy, username, display, linked *string
	var avatar *string
	var held bool
	var consented, revoked *time.Time
	err := r.Scan(&c.ID, &c.Name, &c.Contact, &c.Notes, &c.Template, &c.Origin, &c.CreatedAt, &c.UpdatedAt,
		&shareID, &status, &requestedBy, &username, &display, &avatar, &consented, &revoked, &linked, &held,
		&c.SessionCount, &c.MeasuredAt)
	if err != nil {
		return nil, translate(err)
	}
	if shareID != nil {
		c.Share = &model.ClientShare{ID: *shareID, Status: *status, RequestedBy: *requestedBy, Username: *username,
			DisplayName: *display, AvatarURL: avatar, ConsentedAt: consented, RevokedAt: revoked}
		if held {
			// A held 13 to 17 account shows the designer nothing of itself
			// until its parent approves, and nothing of it is read.
			c.Share.Username, c.Share.DisplayName, c.Share.AvatarURL = "", "", nil
		} else if *status == "active" {
			c.LinkedAccountID = *linked
		}
	}
	return &c, nil
}

// GetClient reads one client of the caller's book (the workspace policy hides
// every other designer's).
func GetClient(ctx context.Context, tx pgx.Tx, workspaceID, id string) (*ClientRow, error) {
	return scanClient(tx.QueryRow(ctx, `SELECT `+clientCols+clientFrom+`
		WHERE c.id = $1 AND c.workspace_id = $2 AND c.kind = 'client' AND c.deleted_at IS NULL`, id, workspaceID))
}

// ListClients returns the caller's book, filtered by a case-insensitive match
// on name or contact, in name order.
func ListClients(ctx context.Context, tx pgx.Tx, workspaceID, query string, limit int) ([]*ClientRow, error) {
	like := "%" + strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`).Replace(strings.TrimSpace(query)) + "%"
	rows, err := tx.Query(ctx, `SELECT `+clientCols+clientFrom+`
		WHERE c.workspace_id = $1 AND c.kind = 'client' AND c.deleted_at IS NULL
			AND ($2 = '%%' OR c.display_name ILIKE $2 OR c.contact ILIKE $2)
		ORDER BY lower(c.display_name), c.id LIMIT $3`, workspaceID, like, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []*ClientRow
	for rows.Next() {
		c, err := scanClient(rows)
		if err != nil {
			return nil, err
		}
		out = append(out, c)
	}
	return out, rows.Err()
}

// InsertClient adds an entry made by hand.
func InsertClient(ctx context.Context, tx pgx.Tx, workspaceID, name, contact, notes string, template *string) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `INSERT INTO customer (workspace_id, kind, display_name, contact, notes, measurement_template)
		VALUES ($1, 'client', $2, nullif($3, ''), $4, $5) RETURNING id`, workspaceID, name, contact, notes, template).Scan(&id)
	return id, translate(err)
}

// InsertSharedClient adds the entry a client's own share makes in a designer's
// book. The caller is the client, so it runs under Bypass.
func InsertSharedClient(ctx context.Context, tx pgx.Tx, workspaceID, accountID, name string) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `INSERT INTO customer (workspace_id, kind, display_name, origin, source_account_id, measurement_template)
		VALUES ($1, 'client', $2, 'shared', $3, (SELECT measurement_template FROM customer WHERE account_id = $3 AND kind = 'self')) RETURNING id`, workspaceID, name, accountID).Scan(&id)
	return id, translate(err)
}

// ClientPatch holds the fields a PATCH changes; nil fields stay.
type ClientPatch struct {
	Name     *string
	Contact  *string
	Notes    *string
	Template *string
}

func UpdateClient(ctx context.Context, tx pgx.Tx, workspaceID, id string, p ClientPatch) error {
	tag, err := tx.Exec(ctx, `UPDATE customer SET display_name = coalesce($3, display_name),
			contact = CASE WHEN $4::text IS NULL THEN contact ELSE nullif($4, '') END,
			notes = coalesce($5, notes), measurement_template = coalesce($6, measurement_template), updated_at = now()
		WHERE id = $1 AND workspace_id = $2 AND kind = 'client' AND deleted_at IS NULL`,
		id, workspaceID, p.Name, p.Contact, p.Notes, p.Template)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return ErrNotFound
	}
	return nil
}

// TouchClient moves an entry's updated_at forward.
func TouchClient(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `UPDATE customer SET updated_at = now() WHERE id = $1`, id)
	return err
}

// ClientCaptureKeys lists the stored photos and exports of a client's sessions.
func ClientCaptureKeys(ctx context.Context, tx pgx.Tx, id string) ([]string, error) {
	rows, err := tx.Query(ctx, `SELECT ca.object_key FROM capture_asset ca JOIN measurement_session s ON s.id = ca.session_id WHERE s.customer_id = $1
		UNION SELECT se.object_key FROM session_export se JOIN measurement_session s ON s.id = se.session_id WHERE s.customer_id = $1`, id)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*string, error) {
		var k string
		return &k, r.Scan(&k)
	})
}

// DeleteClient removes an entry with its sessions, measurements and share.
func DeleteClient(ctx context.Context, tx pgx.Tx, workspaceID, id string) error {
	tag, err := tx.Exec(ctx, `DELETE FROM customer WHERE id = $1 AND workspace_id = $2 AND kind = 'client'`, id, workspaceID)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return ErrNotFound
	}
	return nil
}

// SharedStats counts the saved sessions and the newest date of each client
// account named. It reads the clients' own vaults, so the caller has checked
// each share is active and runs it under Bypass.
func SharedStats(ctx context.Context, tx pgx.Tx, accountIDs []string) (map[string]model.Client, error) {
	out := map[string]model.Client{}
	if len(accountIDs) == 0 {
		return out, nil
	}
	rows, err := tx.Query(ctx, `SELECT sc.account_id::text, count(*), max(s.created_at)
		FROM measurement_session s JOIN customer sc ON sc.id = s.customer_id AND sc.kind = 'self'
		WHERE sc.account_id = ANY($1::uuid[]) AND s.status = 'complete' GROUP BY 1`, accountIDs)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var id string
		var c model.Client
		if err := rows.Scan(&id, &c.SessionCount, &c.MeasuredAt); err != nil {
			return nil, err
		}
		out[id] = c
	}
	return out, rows.Err()
}

// SharedSessions lists a client account's saved sessions, newest first. The
// caller has checked the share is active and runs it under Bypass.
func SharedSessions(ctx context.Context, tx pgx.Tx, accountID string) ([]*SessionRow, error) {
	var self string
	if err := tx.QueryRow(ctx, `SELECT id FROM customer WHERE account_id = $1 AND kind = 'self'`, accountID).Scan(&self); err != nil {
		return nil, translate(err)
	}
	all, err := ListSessions(ctx, tx, self, 0, 200)
	if err != nil {
		return nil, err
	}
	out := all[:0]
	for _, s := range all {
		if s.Status == "complete" {
			out = append(out, s)
		}
	}
	return out, nil
}

// OrderCounts counts the orders each client account placed with the designer.
func OrderCounts(ctx context.Context, tx pgx.Tx, designerAccountID string, clientAccountIDs []string) (map[string]int, error) {
	out := map[string]int{}
	if len(clientAccountIDs) == 0 {
		return out, nil
	}
	rows, err := tx.Query(ctx, `SELECT customer_account_id::text, count(*) FROM request
		WHERE designer_account_id = $1 AND customer_account_id = ANY($2::uuid[]) GROUP BY 1`, designerAccountID, clientAccountIDs)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var id string
		var n int
		if err := rows.Scan(&id, &n); err != nil {
			return nil, err
		}
		out[id] = n
	}
	return out, rows.Err()
}

// ClientOrders lists the orders a client account placed with the designer, newest first.
func ClientOrders(ctx context.Context, tx pgx.Tx, designerAccountID, clientAccountID string) ([]model.ClientOrder, error) {
	rows, err := tx.Query(ctx, `SELECT id, order_number, post_caption, status, quote_cents, currency, created_at FROM request
		WHERE designer_account_id = $1 AND customer_account_id = $2 ORDER BY created_at DESC, id LIMIT 100`, designerAccountID, clientAccountID)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.ClientOrder, error) {
		var o model.ClientOrder
		return &o, r.Scan(&o.ID, &o.OrderNumber, &o.Caption, &o.Status, &o.QuoteCents, &o.Currency, &o.CreatedAt)
	})
}

// ── Shares ──────────────────────────────────────────────────────────────

// ShareRow is a share with both accounts.
type ShareRow struct {
	ID              string
	CustomerID      string
	DesignerAccount string
	ClientAccount   string
	Status          string
	RequestedBy     string
	ConsentedAt     *time.Time
	RevokedAt       *time.Time
	CreatedAt       time.Time
}

const shareCols = `id, customer_id, designer_account_id::text, client_account_id::text, status, requested_by, consented_at, revoked_at, created_at`

func scanShare(r pgx.Row) (*ShareRow, error) {
	var s ShareRow
	err := r.Scan(&s.ID, &s.CustomerID, &s.DesignerAccount, &s.ClientAccount, &s.Status, &s.RequestedBy, &s.ConsentedAt, &s.RevokedAt, &s.CreatedAt)
	return &s, translate(err)
}

func ShareByID(ctx context.Context, tx pgx.Tx, id string) (*ShareRow, error) {
	return scanShare(tx.QueryRow(ctx, `SELECT `+shareCols+` FROM client_share WHERE id = $1`, id))
}

func ShareByPair(ctx context.Context, tx pgx.Tx, designerAccount, clientAccount string) (*ShareRow, error) {
	return scanShare(tx.QueryRow(ctx, `SELECT `+shareCols+` FROM client_share WHERE designer_account_id = $1 AND client_account_id = $2`,
		designerAccount, clientAccount))
}

func ShareByCustomer(ctx context.Context, tx pgx.Tx, customerID string) (*ShareRow, error) {
	return scanShare(tx.QueryRow(ctx, `SELECT `+shareCols+` FROM client_share WHERE customer_id = $1`, customerID))
}

func InsertShare(ctx context.Context, tx pgx.Tx, customerID, designerAccount, clientAccount, status, requestedBy string) error {
	_, err := tx.Exec(ctx, `INSERT INTO client_share (customer_id, designer_account_id, client_account_id, status, requested_by, consented_at)
		VALUES ($1, $2, $3, $4, $5, CASE WHEN $4 = 'active' THEN now() END)`, customerID, designerAccount, clientAccount, status, requestedBy)
	return translate(err)
}

// SetShareStatus moves a share to status, stamping the consent or the revoke.
func SetShareStatus(ctx context.Context, tx pgx.Tx, id, status string) error {
	_, err := tx.Exec(ctx, `UPDATE client_share SET status = $2,
			consented_at = CASE WHEN $2 = 'active' THEN now() ELSE consented_at END,
			revoked_at = CASE WHEN $2 IN ('revoked', 'declined') THEN now() WHEN $2 = 'active' THEN NULL ELSE revoked_at END
		WHERE id = $1`, id, status)
	return err
}

// ClientShares lists the shares that name the account as the client, newest
// first, with the designer each names.
func ClientShares(ctx context.Context, tx pgx.Tx, clientAccountID string) ([]model.MeasurementShare, error) {
	rows, err := tx.Query(ctx, `SELECT sh.id, sh.status, sh.requested_by, da.username, coalesce(d.display_name, da.display_name), da.avatar_url,
			sh.consented_at, sh.revoked_at, sh.created_at
		FROM client_share sh JOIN account da ON da.id = sh.designer_account_id LEFT JOIN designer_profile d ON d.account_id = da.id
		WHERE sh.client_account_id = $1 ORDER BY sh.created_at DESC, sh.id`, clientAccountID)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.MeasurementShare, error) {
		var s model.MeasurementShare
		return &s, r.Scan(&s.ID, &s.Status, &s.RequestedBy, &s.Username, &s.DisplayName, &s.AvatarURL, &s.ConsentedAt, &s.RevokedAt, &s.CreatedAt)
	})
}

// DesignerWorkspace finds a designer's workspace and display name from the
// account; the caller is not a member, so it runs under Bypass.
func DesignerWorkspace(ctx context.Context, tx pgx.Tx, designerAccountID string) (workspaceID string, err error) {
	err = tx.QueryRow(ctx, `SELECT c.workspace_id FROM customer c JOIN designer_profile d ON d.account_id = c.account_id
		WHERE c.account_id = $1 AND c.kind = 'self' AND d.kind = 'designer'`, designerAccountID).Scan(&workspaceID)
	return workspaceID, translate(err)
}

// AccountNames reads an account's username and display name.
func AccountNames(ctx context.Context, tx pgx.Tx, accountID string) (username, display string, err error) {
	err = tx.QueryRow(ctx, `SELECT username, display_name FROM account WHERE id = $1`, accountID).Scan(&username, &display)
	return username, display, translate(err)
}

// DesignerBrandName is the brand a designer gave when they became one, or "" when they have no designer profile.
func DesignerBrandName(ctx context.Context, tx pgx.Tx, accountID string) (string, error) {
	var name string
	err := tx.QueryRow(ctx, `SELECT coalesce((SELECT display_name FROM designer_profile WHERE account_id = $1), '')`, accountID).Scan(&name)
	return name, translate(err)
}

// DeleteShare removes a share row.
func DeleteShare(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `DELETE FROM client_share WHERE id = $1`, id)
	return err
}

// EndSharesOfClient ends every open share the account is the client of: a
// request waiting for a parent reads declined, a running share reads revoked.
// A parent's decline or withdrawal calls it.
func EndSharesOfClient(ctx context.Context, tx pgx.Tx, clientAccountID string) error {
	_, err := tx.Exec(ctx, `UPDATE client_share SET status = CASE status WHEN 'pending' THEN 'declined' ELSE 'revoked' END, revoked_at = now()
		WHERE client_account_id = $1 AND status IN ('pending', 'active')`, clientAccountID)
	return err
}

// EndSharesOfHeldClient ends the open shares of an account that is held for
// its parent (parent_held): a request waiting reads declined, a running share
// revoked. It does nothing for an account that is not held.
func EndSharesOfHeldClient(ctx context.Context, tx pgx.Tx, clientAccountID string) error {
	_, err := tx.Exec(ctx, `UPDATE client_share SET status = CASE status WHEN 'pending' THEN 'declined' ELSE 'revoked' END, revoked_at = now()
		WHERE client_account_id = $1 AND status IN ('pending', 'active')
			AND EXISTS (SELECT 1 FROM account WHERE id = $1 AND parent_held)`, clientAccountID)
	return err
}

// ShareTargetState reads the age band and the parent consent state of an
// account a designer asks to share, "" for each that is unset.
func ShareTargetState(ctx context.Context, tx pgx.Tx, accountID string) (band, consent string, err error) {
	err = tx.QueryRow(ctx, `SELECT coalesce(age_band, ''), coalesce(parent_consent_state, '') FROM account WHERE id = $1`, accountID).Scan(&band, &consent)
	return band, consent, translate(err)
}

// HeldShareRequest is a designer's request that waited for a parent.
type HeldShareRequest struct {
	DesignerUsername string
}

// PendingDesignerRequests lists the designers whose request to the account
// is still pending.
func PendingDesignerRequests(ctx context.Context, tx pgx.Tx, clientAccountID string) ([]HeldShareRequest, error) {
	rows, err := tx.Query(ctx, `SELECT da.username FROM client_share sh JOIN account da ON da.id = sh.designer_account_id
		WHERE sh.client_account_id = $1 AND sh.status = 'pending' AND sh.requested_by = 'designer' ORDER BY sh.created_at`, clientAccountID)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*HeldShareRequest, error) {
		var h HeldShareRequest
		return &h, r.Scan(&h.DesignerUsername)
	})
}
