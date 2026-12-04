package repository

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"
)

// HeldImage is one copy of an unsure upload in review/.
type HeldImage struct {
	Key    string `json:"key"`
	Width  int    `json:"width"`
	Height int    `json:"height"`
	Size   int64  `json:"size"`
}

// Decision is the upload gate's record of one upload (scores and versions
// only), with the appeal when the outcome was refused_unsure.
type Decision struct {
	ID            string
	AccountID     string
	TicketID      string
	TargetKind    string
	TargetID      string
	GateKind      string
	Outcome       string
	Reason        *string
	Message       *string
	Index         *int
	DecidedAt     time.Time
	AppealStatus  *string
	AppealExpires *time.Time
	AppealImages  []HeldImage
	AppealReport  *string
}

// NewDecision is moderation.decided as stored.
type NewDecision struct {
	Decision
	Checks        []string
	ModelVersion  string
	PolicyVersion string
	Items         json.RawMessage
	TokenSHA256   string
}

const decisionCols = `decision_id, account_id, ticket_id, target_kind, target_id, gate_kind, outcome, reason, message, item_index,
	decided_at, appeal_status, appeal_expires_at, appeal_images, appeal_report_id`

func scanDecision(r pgx.Row) (*Decision, error) {
	var d Decision
	var images []byte
	if err := r.Scan(&d.ID, &d.AccountID, &d.TicketID, &d.TargetKind, &d.TargetID, &d.GateKind, &d.Outcome, &d.Reason, &d.Message,
		&d.Index, &d.DecidedAt, &d.AppealStatus, &d.AppealExpires, &images, &d.AppealReport); err != nil {
		return nil, translate(err)
	}
	if len(images) > 0 {
		if err := json.Unmarshal(images, &d.AppealImages); err != nil {
			return nil, err
		}
	}
	return &d, nil
}

// TicketMatches reports whether the upload ticket exists for that account
// and target, so a decision about an unknown upload is dropped.
func TicketMatches(ctx context.Context, tx pgx.Tx, jti, accountID, kind, targetID string) (bool, error) {
	var ok bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM upload_ticket WHERE jti::text = $1 AND account_id = $2
		AND target_kind = $3 AND target_id::text = $4)`, jti, accountID, kind, targetID).Scan(&ok)
	return ok, err
}

// InsertDecision stores a decision once; a replayed event changes nothing.
func InsertDecision(ctx context.Context, tx pgx.Tx, d NewDecision) (bool, error) {
	var status *string
	var images any
	var token *string
	var expires *time.Time
	if d.Outcome == "refused_unsure" {
		s := "available"
		status, token, expires = &s, &d.TokenSHA256, d.AppealExpires
		images = mustJSON(d.AppealImages)
	}
	tag, err := tx.Exec(ctx, `INSERT INTO upload_moderation (decision_id, account_id, ticket_id, target_kind, target_id, gate_kind,
			outcome, reason, message, checks, model_version, policy_version, item_index, items, decided_at,
			appeal_token_sha256, appeal_images, appeal_expires_at, appeal_status)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, $16, $17, $18, $19)
		ON CONFLICT DO NOTHING`,
		d.ID, d.AccountID, d.TicketID, d.TargetKind, d.TargetID, d.GateKind, d.Outcome, d.Reason, d.Message, d.Checks,
		d.ModelVersion, d.PolicyVersion, d.Index, []byte(d.Items), d.DecidedAt, token, images, expires, status)
	return tag.RowsAffected() == 1, err
}

// DecisionByToken locks the decision an appeal token belongs to.
func DecisionByToken(ctx context.Context, tx pgx.Tx, tokenSHA256 string) (*Decision, error) {
	return scanDecision(tx.QueryRow(ctx, `SELECT `+decisionCols+` FROM upload_moderation WHERE appeal_token_sha256 = $1 FOR UPDATE`, tokenSHA256))
}

// DecisionByReport locks the decision a queue report is about.
func DecisionByReport(ctx context.Context, tx pgx.Tx, reportID string) (*Decision, error) {
	return scanDecision(tx.QueryRow(ctx, `SELECT `+decisionCols+` FROM upload_moderation WHERE appeal_report_id = $1 FOR UPDATE`, reportID))
}

// DecisionByID reads a decision by id (the subject of an appeal report).
func DecisionByID(ctx context.Context, tx pgx.Tx, id string) (*Decision, error) {
	return scanDecision(tx.QueryRow(ctx, `SELECT `+decisionCols+` FROM upload_moderation WHERE decision_id::text = $1`, id))
}

// LatestDecision is the newest decision about a batch, nil when there is none.
func LatestDecision(ctx context.Context, tx pgx.Tx, targetID string) (*Decision, error) {
	d, err := scanDecision(tx.QueryRow(ctx, `SELECT `+decisionCols+` FROM upload_moderation WHERE target_id::text = $1
		ORDER BY decided_at DESC, created_at DESC LIMIT 1`, targetID))
	if errors.Is(err, ErrNotFound) {
		return nil, nil
	}
	return d, err
}

// FileAppeal moves a decision and its batch to in_review, tied to the report.
func FileAppeal(ctx context.Context, tx pgx.Tx, decisionID, reportID, batchID string) error {
	if _, err := tx.Exec(ctx, `UPDATE upload_moderation SET appeal_status = 'in_review', appeal_report_id = $2 WHERE decision_id = $1`,
		decisionID, reportID); err != nil {
		return err
	}
	_, err := tx.Exec(ctx, `UPDATE media_batch SET status = 'in_review' WHERE id = $1`, batchID)
	return err
}

// LockBatchForAppeal reads a batch under its row lock; a missing one is not found.
func LockBatchForAppeal(ctx context.Context, tx pgx.Tx, batchID string) (status, accountID string, err error) {
	err = tx.QueryRow(ctx, `SELECT status, account_id FROM media_batch WHERE id = $1 FOR UPDATE`, batchID).Scan(&status, &accountID)
	return status, accountID, translate(err)
}

// FillReviewedBatch stores the images of an approved appeal and marks the
// batch ready. A batch that is no longer in review is left alone.
func FillReviewedBatch(ctx context.Context, tx pgx.Tx, batchID string, images []MediaRow) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE media_batch SET status = 'ready' WHERE id = $1 AND status = 'in_review'`, batchID)
	if err != nil || tag.RowsAffected() == 0 {
		return false, err
	}
	for i, m := range images {
		if _, err := tx.Exec(ctx, `INSERT INTO media (batch_id, account_id, kind, position, object_key, width, height, size_bytes)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`, batchID, m.AccountID, m.Kind, i, m.Key, m.Width, m.Height, m.Size); err != nil {
			return false, err
		}
	}
	return true, nil
}

// CloseAppeal records staff's answer: the held copies are dropped from the
// row (the caller deletes the objects) and a refusal marks the batch refused.
func CloseAppeal(ctx context.Context, tx pgx.Tx, decisionID, batchID, status string) error {
	if _, err := tx.Exec(ctx, `UPDATE upload_moderation SET appeal_status = $2, appeal_images = NULL WHERE decision_id = $1`,
		decisionID, status); err != nil {
		return err
	}
	// The held copy is deleted: the queue row keeps no link to it.
	if _, err := tx.Exec(ctx, `UPDATE report SET subject_preview = subject_preview - 'thumb_key'
		WHERE id = (SELECT appeal_report_id FROM upload_moderation WHERE decision_id = $1)`, decisionID); err != nil {
		return err
	}
	if status != "approved" {
		_, err := tx.Exec(ctx, `UPDATE media_batch SET status = 'refused' WHERE id = $1 AND status = 'in_review'`, batchID)
		return err
	}
	return nil
}

// ExpireAppeals ends appeals that can no longer be answered: past their
// window, or whose batch is gone or already filled by another upload. A
// report still open for one is dismissed. It returns the held copies to delete.
func ExpireAppeals(ctx context.Context, tx pgx.Tx) ([]string, error) {
	rows, err := tx.Query(ctx, `SELECT decision_id, target_id, appeal_report_id, appeal_images FROM upload_moderation m
		WHERE appeal_status IN ('available', 'in_review') AND (appeal_expires_at < now() OR (appeal_status = 'available'
			AND NOT EXISTS (SELECT 1 FROM media_batch b WHERE b.id = m.target_id AND b.status = 'awaiting_upload')))
		FOR UPDATE`)
	if err != nil {
		return nil, err
	}
	type due struct {
		decision, target string
		report           *string
		images           []byte
	}
	var list []due
	for rows.Next() {
		var d due
		if err := rows.Scan(&d.decision, &d.target, &d.report, &d.images); err != nil {
			rows.Close()
			return nil, err
		}
		list = append(list, d)
	}
	rows.Close()
	if err := rows.Err(); err != nil {
		return nil, err
	}
	var keys []string
	for _, d := range list {
		var held []HeldImage
		if len(d.images) > 0 {
			if err := json.Unmarshal(d.images, &held); err != nil {
				return nil, err
			}
		}
		for _, h := range held {
			keys = append(keys, h.Key)
		}
		if err := CloseAppeal(ctx, tx, d.decision, d.target, "expired"); err != nil {
			return nil, err
		}
		if d.report != nil {
			if _, err := tx.Exec(ctx, `UPDATE report SET status = 'dismissed', action = 'dismiss', actioned_at = now()
				WHERE id = $1 AND status = 'open'`, *d.report); err != nil {
				return nil, err
			}
		}
	}
	return keys, nil
}

// RefusalPauseEnd is when an account's uploads resume after too many refusals,
// nil when they are not paused. A burst is `limit` refusals within `window`;
// the pause runs `pause` from the latest refusal that completed one. A refusal
// the person's appeal overturned does not count.
func RefusalPauseEnd(ctx context.Context, tx pgx.Tx, accountID string, limit int, window, pause time.Duration, now time.Time) (*time.Time, error) {
	var last *time.Time
	err := tx.QueryRow(ctx, fmt.Sprintf(`SELECT max(decided_at) FROM (
			SELECT decided_at, count(*) OVER (ORDER BY decided_at RANGE BETWEEN INTERVAL '%d seconds' PRECEDING AND CURRENT ROW) AS burst
			FROM upload_moderation
			WHERE account_id = $1 AND outcome <> 'allowed' AND appeal_status IS DISTINCT FROM 'approved'
				AND decided_at > $2::timestamptz - make_interval(secs => $3)
		) refusals WHERE burst >= $4`, int(window/time.Second)),
		accountID, now, (window + pause).Seconds(), limit).Scan(&last)
	if err != nil || last == nil {
		return nil, err
	}
	until := last.Add(pause)
	if !until.After(now) {
		return nil, nil
	}
	return &until, nil
}
