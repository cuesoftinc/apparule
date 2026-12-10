package repository

import (
	"context"
	"encoding/json"
	"regexp"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// ReportTarget is a reported subject as the reporter may see it: ErrNotFound
// stands for everything they may not (missing, expired, hidden, blocked either
// way), so a report never confirms what it cannot see (flows/trust-safety.md §1).
type ReportTarget struct {
	// SubjectID is the stored id: the account id for a username, the plain
	// comment id for a live comment kept as live_comment:{id}.
	SubjectID string
	Preview   model.ReportPreview
	OwnerID   *string
	// MediaKeys are copied under evidence/ when the report is filed (§2).
	MediaKeys []string
	// Messages are the reported message and the lines around it, or a
	// conversation's last 20; message text lives nowhere else for staff.
	Messages []model.EvidenceLine
}

var uuidRe = regexp.MustCompile(`^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$`)

func lowerID(id string) string { return strings.ToLower(strings.TrimSpace(id)) }

// IsUUID reports whether s is a canonical uuid.
func IsUUID(s string) bool { return uuidRe.MatchString(s) }

// ResolveReportTarget reads the subject for the reporter. It runs as the
// reporter, so row-level security already hides other people's conversations.
func ResolveReportTarget(ctx context.Context, tx pgx.Tx, viewerID, kind, id string) (*ReportTarget, error) {
	id = strings.TrimSpace(id)
	if id == "" {
		return nil, ErrNotFound
	}
	switch kind {
	case "post", "reel":
		return postTarget(ctx, tx, viewerID, kind, id)
	case "comment":
		return commentTarget(ctx, tx, viewerID, id)
	case "account":
		return accountTarget(ctx, tx, viewerID, id)
	case "story":
		return storyTarget(ctx, tx, viewerID, id)
	case "live":
		return liveTarget(ctx, tx, viewerID, id)
	case "event":
		return eventTarget(ctx, tx, viewerID, id)
	case "message":
		return messageTarget(ctx, tx, viewerID, id)
	case "conversation":
		return conversationTarget(ctx, tx, viewerID, id)
	case "ad":
		return adTarget(ctx, tx, viewerID, id)
	case "review":
		return reviewTarget(ctx, tx, viewerID, id)
	}
	return nil, ErrNotFound
}

func postTarget(ctx context.Context, tx pgx.Tx, viewerID, kind, id string) (*ReportTarget, error) {
	if !IsUUID(id) {
		return nil, ErrNotFound
	}
	t := &ReportTarget{SubjectID: strings.ToLower(id)}
	var key, poster *string
	err := tx.QueryRow(ctx, `SELECT p.caption, a.username, a.id,
			(SELECT object_key FROM post_media m WHERE m.post_id = p.id ORDER BY position LIMIT 1),
			(SELECT poster_object_key FROM post_media m WHERE m.post_id = p.id ORDER BY position LIMIT 1)
		FROM post p JOIN designer_profile d ON d.id = p.designer_id JOIN account a ON a.id = d.account_id
		WHERE p.id = $1 AND `+readableFor("$2")+` AND ($3 = 'post' OR p.kind IN ('reel', 'replay'))
			AND NOT app_blocked($2, a.id)`, id, viewerID, kind).
		Scan(&t.Preview.Text, &t.Preview.AuthorUsername, &t.OwnerID, &key, &poster)
	if err != nil {
		return nil, translate(err)
	}
	t.Preview.ThumbKey = firstNonNil(poster, key)
	if t.Preview.ThumbKey != nil {
		t.MediaKeys = []string{*t.Preview.ThumbKey}
	}
	return t, nil
}

func commentTarget(ctx context.Context, tx pgx.Tx, viewerID, id string) (*ReportTarget, error) {
	if !IsUUID(id) {
		return nil, ErrNotFound
	}
	t := &ReportTarget{SubjectID: strings.ToLower(id)}
	err := tx.QueryRow(ctx, `SELECT c.body, a.username, a.id
		FROM `+commentFrom+`
		WHERE c.id = $2 AND `+commentVisible+` AND EXISTS (SELECT 1 FROM post p JOIN designer_profile d ON d.id = p.designer_id JOIN account a ON a.id = d.account_id
			WHERE p.id = c.post_id AND `+readableFor("$1")+` AND NOT app_blocked($1, a.id))`, viewerID, id).
		Scan(&t.Preview.Text, &t.Preview.AuthorUsername, &t.OwnerID)
	return t, translate(err)
}

func accountTarget(ctx context.Context, tx pgx.Tx, viewerID, id string) (*ReportTarget, error) {
	t := &ReportTarget{}
	err := tx.QueryRow(ctx, `SELECT a.id::text, a.username, a.username, a.id FROM account a
		WHERE (a.id::text = $1 OR lower(a.username) = lower($1)) AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND NOT app_blocked($2, a.id)`, id, viewerID).
		Scan(&t.SubjectID, &t.Preview.Text, &t.Preview.AuthorUsername, &t.OwnerID)
	return t, translate(err)
}

func storyTarget(ctx context.Context, tx pgx.Tx, viewerID, id string) (*ReportTarget, error) {
	if !IsUUID(id) {
		return nil, ErrNotFound
	}
	t := &ReportTarget{SubjectID: strings.ToLower(id)}
	var key, poster *string
	var text *string
	err := tx.QueryRow(ctx, `SELECT coalesce(s.text_overlay, ''), a.username, a.id, s.object_key, s.poster_object_key`+storyFrom+`
		WHERE s.id = $2::uuid AND s.deleted_at IS NULL AND NOT s.hidden_by_moderation AND s.expires_at > now()
			AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND NOT app_blocked($1, a.id)
			AND (s.author_id = $1 OR `+storyAudience+`)`, viewerID, id).
		Scan(&text, &t.Preview.AuthorUsername, &t.OwnerID, &key, &poster)
	if err != nil {
		return nil, translate(err)
	}
	t.Preview.Text = "Story by " + *t.Preview.AuthorUsername
	if text != nil && *text != "" {
		t.Preview.Text += ": " + *text
	}
	t.Preview.ThumbKey = firstNonNil(poster, key)
	if key != nil {
		t.MediaKeys = append(t.MediaKeys, *key)
	}
	if poster != nil {
		t.MediaKeys = append(t.MediaKeys, *poster)
	}
	return t, nil
}

func liveTarget(ctx context.Context, tx pgx.Tx, viewerID, id string) (*ReportTarget, error) {
	if rest, ok := strings.CutPrefix(id, "live_comment:"); ok {
		if !IsUUID(rest) {
			return nil, ErrNotFound
		}
		t := &ReportTarget{SubjectID: "live_comment:" + strings.ToLower(rest)}
		err := tx.QueryRow(ctx, `SELECT c.body, a.username, a.id
			FROM live_comment c JOIN account a ON a.id = c.author_id JOIN live_stream l ON l.id = c.stream_id`+liveHostJoin+`
			WHERE c.id = $2 AND NOT c.hidden_by_moderation AND l.status IN ('live', 'ended')
				AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND NOT app_blocked(a.id, $1)`+liveVisible, viewerID, rest).
			Scan(&t.Preview.Text, &t.Preview.AuthorUsername, &t.OwnerID)
		return t, translate(err)
	}
	if !IsUUID(id) {
		return nil, ErrNotFound
	}
	t := &ReportTarget{SubjectID: strings.ToLower(id)}
	var title string
	var recording *string
	err := tx.QueryRow(ctx, `SELECT l.title, ha.username, ha.id, l.recording_object_key
		FROM live_stream l`+liveHostJoin+`
		WHERE l.id = $2 AND l.status IN ('live', 'ended')`+liveVisible, viewerID, id).
		Scan(&title, &t.Preview.AuthorUsername, &t.OwnerID, &recording)
	if err != nil {
		return nil, translate(err)
	}
	t.Preview.Text = "Live: " + title
	if recording != nil {
		t.MediaKeys = []string{*recording}
	}
	return t, nil
}

func eventTarget(ctx context.Context, tx pgx.Tx, viewerID, id string) (*ReportTarget, error) {
	if !IsUUID(id) {
		return nil, ErrNotFound
	}
	t := &ReportTarget{SubjectID: strings.ToLower(id)}
	err := tx.QueryRow(ctx, `SELECT e.title, a.username, a.id
		FROM event e`+eventHostJoin+` JOIN account a ON a.id = e.created_by
		WHERE e.id = $2 AND `+eventShown+` AND NOT app_blocked($1, a.id)`, viewerID, id).
		Scan(&t.Preview.Text, &t.Preview.AuthorUsername, &t.OwnerID)
	return t, translate(err)
}

// evidenceLines reads up to before lines before the anchor, the anchor and up
// to after lines after it, oldest first.
func evidenceLines(ctx context.Context, tx pgx.Tx, conversationID string, anchorID string, before, after int) ([]model.EvidenceLine, []string, error) {
	rows, err := tx.Query(ctx, `
		WITH anchor AS (SELECT created_at, id FROM message WHERE id::text = $2),
		w AS (
			(SELECT m.* FROM message m, anchor a WHERE m.conversation_id = $1 AND m.id::text <> $2 AND (m.created_at, m.id) < (a.created_at, a.id)
				ORDER BY m.created_at DESC, m.id DESC LIMIT $3)
			UNION ALL
			(SELECT m.* FROM message m, anchor a WHERE m.conversation_id = $1 AND m.id::text = $2)
			UNION ALL
			(SELECT m.* FROM message m, anchor a WHERE m.conversation_id = $1 AND m.id::text <> $2 AND (m.created_at, m.id) > (a.created_at, a.id)
				ORDER BY m.created_at, m.id LIMIT $4)
		)
		SELECT w.id, u.username, w.kind, w.body, w.id::text = $2, w.created_at, (SELECT array_agg(am.object_key ORDER BY a.position) FROM message_attachment a JOIN media am ON am.id = a.media_id WHERE a.message_id = w.id), w.shared_ref
		FROM w LEFT JOIN account u ON u.id = w.sender_id WHERE w.deleted_at IS NULL ORDER BY w.created_at, w.id`,
		conversationID, anchorID, before, after)
	if err != nil {
		return nil, nil, err
	}
	return scanEvidence(rows)
}

func scanEvidence(rows pgx.Rows) ([]model.EvidenceLine, []string, error) {
	defer rows.Close()
	var out []model.EvidenceLine
	var keys []string
	for rows.Next() {
		var l model.EvidenceLine
		var photos []string
		var ref []byte
		if err := rows.Scan(&l.ID, &l.Sender, &l.Kind, &l.Body, &l.Reported, &l.CreatedAt, &photos, &ref); err != nil {
			return nil, nil, err
		}
		if len(ref) > 0 {
			var r model.SharedRef
			if json.Unmarshal(ref, &r) == nil && r.Type != "" {
				l.SharedRef = &model.SharedRef{Type: r.Type, ID: r.ID}
			}
		}
		out = append(out, l)
		keys = append(keys, photos...)
	}
	return out, keys, rows.Err()
}

func messageTarget(ctx context.Context, tx pgx.Tx, viewerID, id string) (*ReportTarget, error) {
	if !IsUUID(id) {
		return nil, ErrNotFound
	}
	t := &ReportTarget{SubjectID: strings.ToLower(id)}
	var conv string
	var sender *string
	// Row-level security limits this to messages in the reporter's conversations.
	err := tx.QueryRow(ctx, `SELECT m.conversation_id::text, u.username, u.id::text FROM message m LEFT JOIN account u ON u.id = m.sender_id
		JOIN conversation_member cm ON cm.conversation_id = m.conversation_id AND cm.account_id = $2 AND cm.state IN ('active', 'requested')
		WHERE m.id = $1 AND m.deleted_at IS NULL AND m.kind <> 'system'`, id, viewerID).Scan(&conv, &t.Preview.AuthorUsername, &sender)
	if err != nil {
		return nil, translate(err)
	}
	t.OwnerID = sender
	t.Preview.Text = "Message held as evidence"
	lines, keys, err := evidenceLines(ctx, tx, conv, t.SubjectID, 10, 10)
	if err != nil {
		return nil, err
	}
	t.Messages, t.MediaKeys = lines, keys
	return t, nil
}

func conversationTarget(ctx context.Context, tx pgx.Tx, viewerID, id string) (*ReportTarget, error) {
	if !IsUUID(id) {
		return nil, ErrNotFound
	}
	t := &ReportTarget{SubjectID: strings.ToLower(id)}
	var kind string
	err := tx.QueryRow(ctx, `SELECT c.kind FROM conversation c
		JOIN conversation_member cm ON cm.conversation_id = c.id AND cm.account_id = $2 AND cm.state IN ('active', 'requested')
		WHERE c.id = $1`, id, viewerID).Scan(&kind)
	if err != nil {
		return nil, translate(err)
	}
	t.Preview.Text = "Conversation held as evidence (" + kind + ")"
	rows, err := tx.Query(ctx, `SELECT m.id, u.username, m.kind, m.body, false, m.created_at, (SELECT array_agg(am.object_key ORDER BY a.position) FROM message_attachment a JOIN media am ON am.id = a.media_id WHERE a.message_id = m.id), m.shared_ref
		FROM (SELECT * FROM message WHERE conversation_id = $1 AND deleted_at IS NULL AND kind <> 'system'
			ORDER BY created_at DESC, id DESC LIMIT 20) m LEFT JOIN account u ON u.id = m.sender_id ORDER BY m.created_at, m.id`, id)
	if err != nil {
		return nil, err
	}
	t.Messages, t.MediaKeys, err = scanEvidence(rows)
	return t, err
}

// adTarget accepts a campaign or a creative id. Campaign rows belong to the
// advertiser alone, so the read lifts row-level security for this one lookup.
func adTarget(ctx context.Context, tx pgx.Tx, viewerID, id string) (*ReportTarget, error) {
	if !IsUUID(id) {
		return nil, ErrNotFound
	}
	t := &ReportTarget{}
	err := Bypass(ctx, tx, func() error {
		return tx.QueryRow(ctx, `SELECT c.id::text, c.name, a.username, a.id
			FROM ad_campaign c JOIN account a ON a.id = c.account_id
			LEFT JOIN ad_creative k ON k.campaign_id = c.id
			WHERE (c.id = $1 OR k.id = $1) AND c.status IN ('scheduled', 'active', 'paused', 'budget_used', 'ended')
				AND c.account_id <> $2 AND NOT app_blocked($2, a.id)`, id, viewerID).
			Scan(&t.SubjectID, &t.Preview.Text, &t.Preview.AuthorUsername, &t.OwnerID)
	})
	return t, translate(err)
}

func firstNonNil(a, b *string) *string {
	if a != nil {
		return a
	}
	return b
}

// ── evidence hold ───────────────────────────────────────────────────────

// EvidenceHoldDays is how long a report keeps what it needs (flows/trust-safety.md §2).
const EvidenceHoldDays = 30

type NewEvidence struct {
	ReportID  string
	Kind      string
	SubjectID string
	Keys      []string
	Messages  []model.EvidenceLine
	Until     time.Time
}

// HasEvidence reports an unexpired hold on the subject.
func HasEvidence(ctx context.Context, tx pgx.Tx, kind, subjectID string) (bool, error) {
	var ok bool
	err := Bypass(ctx, tx, func() error {
		return tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM evidence_hold WHERE subject_kind = $1 AND subject_id = $2 AND held_until > now())`,
			kind, subjectID).Scan(&ok)
	})
	return ok, err
}

func InsertEvidence(ctx context.Context, tx pgx.Tx, e NewEvidence) error {
	keys := e.Keys
	if keys == nil {
		keys = []string{}
	}
	var messages any
	if len(e.Messages) > 0 {
		messages = mustJSON(e.Messages)
	}
	return Bypass(ctx, tx, func() error {
		_, err := tx.Exec(ctx, `INSERT INTO evidence_hold (report_id, subject_kind, subject_id, object_keys, messages, held_until)
			VALUES ($1, $2, $3, $4, $5, $6)`, e.ReportID, e.Kind, e.SubjectID, keys, messages, e.Until)
		return err
	})
}

// DeleteEvidence drops the holds that belong to dismissed reports on a subject
// and returns the copied object keys to delete once the transaction commits.
// A hold stays while any other report on the subject is open or was actioned:
// it is the proof for that report.
func DeleteEvidence(ctx context.Context, tx pgx.Tx, kind, subjectID string) ([]string, error) {
	var keys []string
	err := Bypass(ctx, tx, func() error {
		_, err := heldKeys(ctx, tx, &keys, `DELETE FROM evidence_hold h WHERE h.subject_kind = $1 AND h.subject_id = $2
			AND EXISTS (SELECT 1 FROM report d WHERE d.id = h.report_id AND d.status = 'dismissed')
			AND NOT EXISTS (SELECT 1 FROM report r WHERE r.subject_kind = h.subject_kind AND r.subject_id = h.subject_id
				AND r.status IN ('open', 'actioned'))
			RETURNING h.object_keys`, kind, subjectID)
		return err
	})
	return keys, err
}

// ScrubErasedReports blanks the preview of every report whose subject an
// account deletion erased (subject_erased) once EvidenceHoldDays have passed
// since the report, open or closed, or sooner once it is closed and no
// evidence is held on its subject (flows/auth.md §4).
func ScrubErasedReports(ctx context.Context, tx pgx.Tx) (int64, error) {
	var n int64
	err := Bypass(ctx, tx, func() error {
		tag, err := tx.Exec(ctx, `UPDATE report r SET subject_preview = '{"text": ""}'
			WHERE r.subject_erased AND r.subject_preview <> '{"text": ""}'::jsonb
				AND (r.created_at <= now() - make_interval(days => $1)
					OR r.status <> 'open' AND NOT EXISTS (SELECT 1 FROM evidence_hold h
						WHERE h.subject_kind = r.subject_kind AND h.subject_id = r.subject_id AND h.held_until > now()))`, EvidenceHoldDays)
		n = tag.RowsAffected()
		return err
	})
	return n, err
}

// ExpireEvidence deletes the holds past held_until and returns their copies.
func ExpireEvidence(ctx context.Context, tx pgx.Tx) (keys []string, holds int, err error) {
	err = Bypass(ctx, tx, func() error {
		var err error
		holds, err = heldKeys(ctx, tx, &keys, `DELETE FROM evidence_hold WHERE held_until < now() RETURNING object_keys`)
		return err
	})
	return keys, holds, err
}

// heldKeys runs a DELETE ... RETURNING object_keys, appends the keys to out and
// returns how many rows went.
func heldKeys(ctx context.Context, tx pgx.Tx, out *[]string, sql string, args ...any) (int, error) {
	rows, err := tx.Query(ctx, sql, args...)
	if err != nil {
		return 0, err
	}
	lists, err := collect(rows, func(r pgx.Row) (*[]string, error) {
		var k []string
		return &k, r.Scan(&k)
	})
	for _, l := range lists {
		*out = append(*out, l...)
	}
	return len(lists), err
}
