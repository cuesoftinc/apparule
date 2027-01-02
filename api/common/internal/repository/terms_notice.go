package repository

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"
)

// TermsUpdateKind is the notice that the terms change: text is its first sentence, params the rest (body, link, url).
const TermsUpdateKind = "terms_update"

// TermsNotice is the row written to every account that reads the product in Language; Default also takes the accounts with no language.
type TermsNotice struct {
	Ref, Language, Skip, Text string
	Default                   bool
	Params                    map[string]string
}

// InsertTermsNotices writes the row once per account, also to one without an email address (0009).
func InsertTermsNotices(ctx context.Context, tx pgx.Tx, n TermsNotice) (int64, error) {
	tag, err := tx.Exec(ctx, `INSERT INTO notification (account_id, kind, payload_ref, text, params)
		SELECT a.id, $1, $2, $3, $4 FROM account a
		WHERE (a.language = $5 OR ($6 AND a.language IS NULL)) AND a.deletion_state = 'active' AND coalesce(a.email, '') !~* $7
			AND NOT EXISTS (SELECT 1 FROM notification x WHERE x.account_id = a.id AND x.kind = $1 AND x.payload_ref = $2)`,
		TermsUpdateKind, n.Ref, n.Text, mustJSON(n.Params), n.Language, n.Default, n.Skip)
	return tag.RowsAffected(), err
}

// TermsMail is one designer's mail of the notice.
type TermsMail struct {
	ID, AccountID, Email, DisplayName, Language, Text string
	CreatedAt                                         time.Time
}

// TakeTermsMails marks the rows of up to limit designers as mailed and returns them.
func TakeTermsMails(ctx context.Context, tx pgx.Tx, ref, skip string, limit int) ([]TermsMail, error) {
	rows, err := tx.Query(ctx, `UPDATE notification n SET params = n.params || '{"mailed":"1"}'
		FROM account a WHERE a.id = n.account_id AND n.id IN (
			SELECT x.id FROM notification x JOIN account b ON b.id = x.account_id JOIN designer_profile d ON d.account_id = b.id
			WHERE x.kind = $1 AND x.payload_ref = $2 AND NOT x.params ? 'mailed' AND b.deletion_state = 'active' AND b.email <> '' AND b.email !~* $3
			ORDER BY x.created_at, x.id LIMIT $4 FOR UPDATE OF x SKIP LOCKED)
		RETURNING n.id, n.account_id, a.email, a.display_name, coalesce(a.language, ''), n.text, n.created_at`, TermsUpdateKind, ref, skip, limit)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(r pgx.CollectableRow) (m TermsMail, err error) {
		err = r.Scan(&m.ID, &m.AccountID, &m.Email, &m.DisplayName, &m.Language, &m.Text, &m.CreatedAt)
		return m, err
	})
}
