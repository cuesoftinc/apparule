package repository

import (
	"context"
	"encoding/json"
	"errors"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

const reportCols = `r.id, r.reporter_id, ra.username, r.subject_kind, r.subject_id, r.subject_preview, r.reason, r.detail,
	r.status, r.action, r.action_days, r.actioned_by, ma.username, r.actioned_at, r.created_at, r.source, r.due_at`

const reportFrom = ` FROM report r LEFT JOIN account ra ON ra.id = r.reporter_id LEFT JOIN account ma ON ma.id = r.actioned_by`

// storedPreview is report.subject_preview: the image as a key, never a URL.
type storedPreview struct {
	Text           string  `json:"text"`
	ThumbKey       *string `json:"thumb_key,omitempty"`
	AuthorUsername *string `json:"author_username"`
}

func scanReport(r pgx.Row) (*model.Report, error) {
	var rep model.Report
	var preview []byte
	var byID, byName, reporterID, reporterName *string
	var days *int16
	err := r.Scan(&rep.ID, &reporterID, &reporterName, &rep.SubjectKind, &rep.SubjectID, &preview, &rep.Reason,
		&rep.Detail, &rep.Status, &rep.Action, &days, &byID, &byName, &rep.ActionedAt, &rep.CreatedAt, &rep.Source, &rep.DueAt)
	if err != nil {
		return nil, translate(err)
	}
	var stored storedPreview
	_ = json.Unmarshal(preview, &stored)
	rep.SubjectPreview = model.ReportPreview{Text: stored.Text, ThumbKey: stored.ThumbKey, AuthorUsername: stored.AuthorUsername}
	if reporterID != nil && reporterName != nil {
		rep.Reporter = &model.Ref{ID: *reporterID, Username: *reporterName}
	}
	if byID != nil {
		rep.ActionedBy = &model.Ref{ID: *byID, Username: *byName}
	}
	if days != nil {
		d := int(*days)
		rep.ActionDays = &d
	}
	return &rep, nil
}

// InsertReport files a user report with the review target its reason sets
// (D86). The upload gate's appeals use it too.
func InsertReport(ctx context.Context, tx pgx.Tx, reporterID, kind, subjectID, reason string, detail *string, preview model.ReportPreview) (*model.Report, error) {
	return InsertReportAt(ctx, tx, NewReport{ReporterID: reporterID, Kind: kind, SubjectID: subjectID, Reason: reason, Detail: detail,
		Preview: preview, DueAt: DueAt(reason, time.Now()), SubjectAccountID: &reporterID})
}

// NewReport is a report to file; an empty ID takes the database's, an empty
// ReporterID is a system report.
type NewReport struct {
	ID         string
	ReporterID string
	Kind       string
	SubjectID  string
	Reason     string
	Detail     *string
	Preview    model.ReportPreview
	DueAt      time.Time
	// SubjectAccountID is the account the subject belongs to; an account
	// report takes its subject's (migration 0075).
	SubjectAccountID *string
}

// DueAt is the D86 review target: minor_safety within 1 hour, scam and
// impersonation within 4, the rest within 24.
func DueAt(reason string, from time.Time) time.Time {
	switch reason {
	case "minor_safety":
		return from.Add(time.Hour)
	case "scam", "impersonation":
		return from.Add(4 * time.Hour)
	}
	return from.Add(24 * time.Hour)
}

func InsertReportAt(ctx context.Context, tx pgx.Tx, n NewReport) (*model.Report, error) {
	var reporter any
	source := "system"
	if n.ReporterID != "" {
		reporter, source = n.ReporterID, "user"
	}
	var id string
	if err := tx.QueryRow(ctx, `INSERT INTO report (id, reporter_id, subject_kind, subject_id, subject_preview, reason, detail, source, due_at, subject_account_id)
		VALUES (coalesce(nullif($1, '')::uuid, gen_random_uuid()), $2, $3, $4, $5, $6, $7, $8, $9, $10) RETURNING id`,
		n.ID, reporter, n.Kind, n.SubjectID,
		mustJSON(storedPreview{Text: n.Preview.Text, ThumbKey: n.Preview.ThumbKey, AuthorUsername: n.Preview.AuthorUsername}),
		n.Reason, n.Detail, source, n.DueAt, n.SubjectAccountID).Scan(&id); err != nil {
		return nil, err
	}
	return scanReport(tx.QueryRow(ctx, `SELECT `+reportCols+reportFrom+` WHERE r.id = $1`, id))
}

// SetReportPreview replaces a report's preview.
func SetReportPreview(ctx context.Context, tx pgx.Tx, id string, p model.ReportPreview) error {
	_, err := tx.Exec(ctx, `UPDATE report SET subject_preview = $2 WHERE id = $1`, id,
		mustJSON(storedPreview{Text: p.Text, ThumbKey: p.ThumbKey, AuthorUsername: p.AuthorUsername}))
	return err
}

// OpenReportBy is the reporter's own open report on a subject, if any: a second
// report from the same account adds nothing (D81 counts distinct reporters). A
// block's staff row is not a report the account made.
func OpenReportBy(ctx context.Context, tx pgx.Tx, reporterID, kind, subjectID string) (*model.Report, error) {
	r, err := scanReport(tx.QueryRow(ctx, `SELECT `+reportCols+reportFrom+`
		WHERE r.reporter_id = $1 AND r.subject_kind = $2 AND r.subject_id = $3 AND r.status = 'open' AND r.reason <> 'blocked' LIMIT 1`, reporterID, kind, subjectID))
	if errors.Is(err, ErrNotFound) {
		return nil, nil
	}
	return r, err
}

// DistinctReporters counts the accounts with an open report on a subject; a
// block signal is not a report. A reporter sees only their own rows, so the
// count lifts row-level security.
func DistinctReporters(ctx context.Context, tx pgx.Tx, kind, subjectID string) (int, error) {
	var n int
	err := Bypass(ctx, tx, func() error {
		return tx.QueryRow(ctx, `SELECT count(DISTINCT reporter_id) FROM report
			WHERE subject_kind = $1 AND subject_id = $2 AND status = 'open' AND reporter_id IS NOT NULL
			AND reason <> 'blocked'`, kind, subjectID).Scan(&n)
	})
	return n, err
}

// reportQueueSQL lists one open row per subject and per kind of row: people's
// reports on a subject share a row, and the block signals on it share their
// own, so a block never stands for a report (or a report for a block). Each
// row carries the distinct reporters (or blockers) in its group and the
// evidence hold.
const reportQueueSQL = `WITH open AS (
		SELECT DISTINCT ON (r.subject_kind, r.subject_id, r.reason = 'blocked') r.*,
			(SELECT count(DISTINCT coalesce(x.reporter_id::text, x.id::text)) FROM report x
			 WHERE x.status = 'open' AND x.subject_kind = r.subject_kind AND x.subject_id = r.subject_id
			 AND (x.reason = 'blocked') = (r.reason = 'blocked')) AS report_count
		FROM report r WHERE r.status = 'open' AND ($1 = '' OR r.subject_kind = $1)
		ORDER BY r.subject_kind, r.subject_id, r.reason = 'blocked', r.reason = 'minor_safety' DESC, r.due_at NULLS LAST, r.created_at, r.id
	), rows AS (
		SELECT o.*, 0 AS grp FROM open o
		UNION ALL
		SELECT r.*, (SELECT count(*) FROM report x WHERE x.status = 'open' AND x.subject_kind = r.subject_kind AND x.subject_id = r.subject_id
			AND (x.reason = 'blocked') = (r.reason = 'blocked')), 1
		FROM report r WHERE r.status = 'actioned' AND ($1 = '' OR r.subject_kind = $1)
	)
	SELECT r.id, r.reporter_id, ra.username, r.subject_kind, r.subject_id, r.subject_preview, r.reason, r.detail,
		r.status, r.action, r.action_days, r.actioned_by, ma.username, r.actioned_at, r.created_at, r.source, r.due_at,
		r.report_count, h.held_until, h.messages, h.object_keys,
		(SELECT c.kind FROM conversation c WHERE r.subject_kind = 'conversation' AND c.id::text = r.subject_id)
	FROM rows r LEFT JOIN account ra ON ra.id = r.reporter_id LEFT JOIN account ma ON ma.id = r.actioned_by
	LEFT JOIN LATERAL (SELECT held_until, messages, object_keys FROM evidence_hold e WHERE e.subject_kind = r.subject_kind AND e.subject_id = r.subject_id
		AND e.held_until > now() ORDER BY e.created_at DESC LIMIT 1) h ON true
	ORDER BY r.grp, CASE WHEN r.grp = 0 THEN r.reason = 'minor_safety' END DESC NULLS LAST, CASE WHEN r.grp = 0 THEN r.due_at END NULLS LAST, CASE WHEN r.grp = 0 THEN r.report_count END DESC,
		CASE WHEN r.grp = 1 THEN r.actioned_at END DESC NULLS LAST, r.created_at, r.id
	OFFSET $2 LIMIT $3`

// ModerationQueue lists open reports first, one row per subject (a child
// safety report when the subject has one, else the oldest target, with the
// distinct reporters counted) and one more for its block signals: child
// safety rows (minor_safety) on top, then by the D86 review target and then by
// report count; actioned ones follow as the audit trail, and
// dismissed reports leave the queue (pages.md B7a). A message or conversation
// row shows only the evidence hold, never the message table.
func ModerationQueue(ctx context.Context, tx pgx.Tx, kind string, offset, limit int) ([]model.Report, error) {
	rows, err := tx.Query(ctx, reportQueueSQL, kind, offset, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.Report, error) {
		var count int
		var until *time.Time
		var held []byte
		var heldKeys []string
		var convKind *string
		var rep model.Report
		var preview []byte
		var byID, byName, reporterID, reporterName *string
		var days *int16
		if err := r.Scan(&rep.ID, &reporterID, &reporterName, &rep.SubjectKind, &rep.SubjectID, &preview, &rep.Reason,
			&rep.Detail, &rep.Status, &rep.Action, &days, &byID, &byName, &rep.ActionedAt, &rep.CreatedAt, &rep.Source, &rep.DueAt,
			&count, &until, &held, &heldKeys, &convKind); err != nil {
			return nil, translate(err)
		}
		var stored storedPreview
		_ = json.Unmarshal(preview, &stored)
		rep.SubjectPreview = model.ReportPreview{Text: stored.Text, ThumbKey: stored.ThumbKey, AuthorUsername: stored.AuthorUsername}
		// A story's media is purged after its day; staff read the held copy, which lives 30 days.
		if rep.SubjectKind == "story" && len(heldKeys) > 0 {
			rep.SubjectPreview.ThumbKey = &heldKeys[0]
		}
		if reporterID != nil && reporterName != nil {
			rep.Reporter = &model.Ref{ID: *reporterID, Username: *reporterName}
		}
		if byID != nil {
			rep.ActionedBy = &model.Ref{ID: *byID, Username: *byName}
		}
		if days != nil {
			d := int(*days)
			rep.ActionDays = &d
		}
		rep.ReportCount = &count
		rep.EvidenceHoldUntil = until
		rep.Preview = &model.QueuePreview{Text: rep.SubjectPreview.Text, AuthorUsername: rep.SubjectPreview.AuthorUsername, ConversationKind: convKind}
		if len(held) > 0 {
			_ = json.Unmarshal(held, &rep.Preview.Messages)
		}
		if rep.SubjectKind == "live" {
			for _, k := range heldKeys {
				if strings.HasSuffix(k, ".jpg") {
					rep.Preview.FrameKeys = append(rep.Preview.FrameKeys, k)
				}
			}
		}
		return &rep, nil
	})
}

func GetReport(ctx context.Context, tx pgx.Tx, id string) (*model.Report, error) {
	return scanReport(tx.QueryRow(ctx, `SELECT `+reportCols+reportFrom+` WHERE r.id::text = $1`, id))
}

// ActOnReport records the staff action on one report.
func ActOnReport(ctx context.Context, tx pgx.Tx, id, action, moderatorID string) error {
	return ActOnReportDays(ctx, tx, id, action, 0, moderatorID)
}

// ActOnReportDays is ActOnReport with the days of a restrict_messaging action.
func ActOnReportDays(ctx context.Context, tx pgx.Tx, id, action string, days int, moderatorID string) error {
	status := "actioned"
	if action == "dismiss" {
		status = "dismissed"
	}
	var d any
	if days > 0 {
		d = days
	}
	_, err := tx.Exec(ctx, `UPDATE report SET status = $2, action = $3, action_days = $5, actioned_by = $4, actioned_at = now() WHERE id::text = $1`,
		id, status, action, moderatorID, d)
	return err
}

// ReportCaseParties are the accounts a staff decision on a reported subject is about: whoever the subject belongs to
// (SubjectOwner), the designer a reported review is about, every member a reported conversation has had (whoever's
// messages or membership the decision acts on), and everyone with an open report on it (block signals included),
// since one decision answers them all.
func ReportCaseParties(ctx context.Context, tx pgx.Tx, kind, subjectID string) ([]string, error) {
	effective := kind
	if kind == "live" && strings.HasPrefix(subjectID, "live_comment:") {
		effective = "live_comment"
	}
	owner, err := SubjectOwner(ctx, tx, effective, subjectID)
	if err != nil {
		return nil, err
	}
	out := []string{owner}
	if effective == "review" {
		var designer string
		err := tx.QueryRow(ctx, `SELECT designer_account_id::text FROM review WHERE id::text = $1`, subjectID).Scan(&designer)
		if err != nil && translate(err) != ErrNotFound {
			return nil, err
		}
		out = append(out, designer)
	}
	if effective == "conversation" {
		rows, err := tx.Query(ctx, `SELECT account_id::text FROM conversation_member WHERE conversation_id::text = $1`, subjectID)
		if err != nil {
			return nil, err
		}
		members, err := pgx.CollectRows(rows, pgx.RowTo[string])
		if err != nil {
			return nil, err
		}
		out = append(out, members...)
	}
	rows, err := tx.Query(ctx, `SELECT DISTINCT reporter_id::text FROM report WHERE subject_kind = $1 AND subject_id = $2
		AND status = 'open' AND reporter_id IS NOT NULL`, kind, subjectID)
	if err != nil {
		return nil, err
	}
	reporters, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		return nil, err
	}
	return append(out, reporters...), nil
}

// OpenReporters are the accounts with an open report on a subject that a
// staff decision answers: people's own reports, not block signals.
// keepChildSafety leaves out the child safety reports a dismissal of another
// row does not answer (CloseSiblingReports).
func OpenReporters(ctx context.Context, tx pgx.Tx, kind, subjectID string, keepChildSafety bool) ([]string, error) {
	rows, err := tx.Query(ctx, `SELECT DISTINCT reporter_id::text FROM report WHERE subject_kind = $1 AND subject_id = $2
		AND status = 'open' AND source = 'user' AND reporter_id IS NOT NULL AND reason NOT IN ('blocked', 'appeal')
		AND NOT ($3 AND reason = 'minor_safety')
		ORDER BY 1`, kind, subjectID, keepChildSafety)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowTo[string])
}

// CloseSiblingReports answers every other open row on the subject in the
// acted row's group the same way, so one staff action settles the subject for
// all its reporters. A block signal settles only block signals and a report
// only reports: dismissing a block never dismisses someone's report. A child
// safety report is dismissed only by a decision on it: dismissing another
// report on the subject leaves it open.
func CloseSiblingReports(ctx context.Context, tx pgx.Tx, kind, subjectID, exceptID, action string, days int, moderatorID string) error {
	status := "actioned"
	if action == "dismiss" {
		status = "dismissed"
	}
	var d any
	if days > 0 {
		d = days
	}
	_, err := tx.Exec(ctx, `UPDATE report SET status = $4, action = $5, action_days = $7, actioned_by = $6, actioned_at = now()
		WHERE subject_kind = $1 AND subject_id = $2 AND status = 'open' AND id::text <> $3
		AND (reason = 'blocked') = (SELECT a.reason = 'blocked' FROM report a WHERE a.id::text = $3)
		AND NOT ($4 = 'dismissed' AND reason = 'minor_safety' AND (SELECT a.reason FROM report a WHERE a.id::text = $3) <> 'minor_safety')`,
		kind, subjectID, exceptID, status, action, moderatorID, d)
	return err
}

// ReportSubject previews a reported post, comment or account.
func ReportSubject(ctx context.Context, tx pgx.Tx, kind, id string) (preview model.ReportPreview, thumbKey *string, authorID *string, err error) {
	switch kind {
	case "post":
		err = tx.QueryRow(ctx, `SELECT p.caption, a.username, d.account_id,
				(SELECT object_key FROM post_media m WHERE m.post_id = p.id ORDER BY position LIMIT 1)
			FROM post p JOIN designer_profile d ON d.id = p.designer_id JOIN account a ON a.id = d.account_id WHERE p.id::text = $1`, id).
			Scan(&preview.Text, &preview.AuthorUsername, &authorID, &thumbKey)
	case "comment":
		err = tx.QueryRow(ctx, `SELECT c.body, a.username, a.id FROM comment c JOIN account a ON a.id = c.author_id WHERE c.id::text = $1`, id).
			Scan(&preview.Text, &preview.AuthorUsername, &authorID)
	case "upload":
		err = tx.QueryRow(ctx, `SELECT a.username, a.username, a.id FROM upload_moderation m JOIN account a ON a.id = m.account_id
			WHERE m.decision_id::text = $1`, id).Scan(&preview.Text, &preview.AuthorUsername, &authorID)
	default:
		err = tx.QueryRow(ctx, `SELECT username, username, id FROM account WHERE id::text = $1 OR lower(username) = lower($1)`, id).
			Scan(&preview.Text, &preview.AuthorUsername, &authorID)
	}
	return preview, thumbKey, authorID, translate(err)
}

func HideComment(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `UPDATE comment SET hidden_by_moderation = true WHERE id::text = $1`, id)
	return err
}

func SuspendAccount(ctx context.Context, tx pgx.Tx, id string) error {
	TouchAuth(tx, id)
	_, err := tx.Exec(ctx, `UPDATE account SET suspended_at = coalesce(suspended_at, now()) WHERE id = $1`, id)
	return err
}

// ── Instance requests (APP-002) ─────────────────────────────────────────

func InsertInstanceRequest(ctx context.Context, tx pgx.Tx, workspaceID, accountID, notes string) (*model.InstanceRequest, error) {
	var r model.InstanceRequest
	err := tx.QueryRow(ctx, `INSERT INTO instance_request (workspace_id, account_id, notes) VALUES ($1, $2, $3)
		RETURNING id, status, notes, instance_url, staff_note, created_at, updated_at`, workspaceID, accountID, notes).
		Scan(&r.ID, &r.Status, &r.Notes, &r.InstanceURL, &r.StaffNote, &r.CreatedAt, &r.UpdatedAt)
	return &r, err
}

func ListInstanceRequests(ctx context.Context, tx pgx.Tx, workspaceID string) ([]model.InstanceRequest, error) {
	rows, err := tx.Query(ctx, `SELECT id, status, notes, instance_url, staff_note, created_at, updated_at FROM instance_request WHERE workspace_id = $1
		ORDER BY created_at DESC`, workspaceID)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.InstanceRequest, error) {
		var x model.InstanceRequest
		return &x, r.Scan(&x.ID, &x.Status, &x.Notes, &x.InstanceURL, &x.StaffNote, &x.CreatedAt, &x.UpdatedAt)
	})
}
