package repository

import (
	"context"
	"encoding/json"

	"github.com/jackc/pgx/v5"
)

// ExportRows are the rows of one table the account owns, as JSON objects.
// Each query reads whole rows, so a column added later is exported with it;
// the SQL names the columns to strip.
type ExportRows = json.RawMessage

func exportRows(ctx context.Context, tx pgx.Tx, sql string, args ...any) (ExportRows, error) {
	var raw []byte
	if err := tx.QueryRow(ctx, `SELECT coalesce(jsonb_agg(to_jsonb(x)), '[]'::jsonb) FROM (`+sql+`) x`, args...).Scan(&raw); err != nil {
		return nil, err
	}
	return raw, nil
}

// DesignerExport is the designer and social side of "Download my data":
// everything the account made or filed that GET /me/export does not already
// carry as a customer.
type DesignerExport struct {
	DesignerProfile ExportRows
	Posts           ExportRows
	Earnings        ExportRows
	Payouts         ExportRows
	Comments        ExportRows
	Messages        ExportRows
	Follows         ExportRows
	Blocks          ExportRows
	ReportsFiled    ExportRows
}

// ExportDesignerSide reads the account's own rows (the caller's transaction
// keeps every read inside what the account may see). designerID is empty for
// an account that is not a designer.
func ExportDesignerSide(ctx context.Context, tx pgx.Tx, accountID, designerID string) (*DesignerExport, error) {
	var out DesignerExport
	var err error
	// The provider's recipient reference is not the person's data.
	if out.DesignerProfile, err = exportRows(ctx, tx, `SELECT to_jsonb(d) - 'recipient_code' - 'payout_attempt_id' AS j FROM designer_profile d WHERE d.account_id = $1 AND d.kind = 'designer'`, accountID); err != nil {
		return nil, err
	}
	// A designer_profile row is one object, not a list.
	if string(out.DesignerProfile) == "[]" {
		out.DesignerProfile = json.RawMessage("null")
	} else {
		var list []struct {
			J json.RawMessage `json:"j"`
		}
		if err := json.Unmarshal(out.DesignerProfile, &list); err != nil {
			return nil, err
		}
		out.DesignerProfile = list[0].J
	}
	queries := []struct {
		dst  *ExportRows
		sql  string
		args []any
	}{
		{&out.Posts, `SELECT p.* FROM post p WHERE p.designer_id = NULLIF($1, '')::uuid ORDER BY p.created_at, p.id`, []any{designerID}},
		{&out.Payouts, `SELECT y.id, y.request_id, y.amount_cents, y.currency, y.state, y.created_at, y.updated_at FROM payout y
			WHERE y.designer_id = NULLIF($1, '')::uuid ORDER BY y.created_at, y.id`, []any{designerID}},
		{&out.Earnings, `SELECT y.currency, y.state, count(*) AS payouts, sum(y.amount_cents) AS amount_cents FROM payout y
			WHERE y.designer_id = NULLIF($1, '')::uuid GROUP BY y.currency, y.state ORDER BY y.currency, y.state`, []any{designerID}},
		{&out.Comments, `SELECT c.* FROM comment c WHERE c.author_id = $1 ORDER BY c.created_at, c.id`, []any{accountID}},
		{&out.Messages, `SELECT m.id, m.conversation_id, m.kind, m.body, m.shared_ref, m.reply_to_id, m.reaction, m.created_at FROM message m
			WHERE m.sender_id = $1 AND m.deleted_at IS NULL ORDER BY m.created_at, m.id`, []any{accountID}},
		{&out.Follows, `SELECT f.* FROM follow f WHERE f.follower_id = $1 ORDER BY f.created_at`, []any{accountID}},
		{&out.Blocks, `SELECT b.* FROM block b WHERE b.blocker_id = $1 ORDER BY b.created_at`, []any{accountID}},
		{&out.ReportsFiled, `SELECT r.id, r.subject_kind, r.subject_id, r.reason, r.detail, r.status, r.created_at FROM report r
			WHERE r.reporter_id = $1 ORDER BY r.created_at, r.id`, []any{accountID}},
	}
	for _, q := range queries {
		if *q.dst, err = exportRows(ctx, tx, q.sql, q.args...); err != nil {
			return nil, err
		}
	}
	return &out, nil
}
