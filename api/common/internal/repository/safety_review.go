package repository

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// UnderReviewOf lists the caller's own items held back for a person to check:
// a photo upload sent for review and a story hidden by reports, newest first.
func UnderReviewOf(ctx context.Context, tx pgx.Tx, account string) ([]model.UnderReviewItem, error) {
	rows, err := tx.Query(ctx, `
		SELECT target_id::text, 'post', decided_at, (appeal_images->0->>'key'), ''
		  FROM upload_moderation
		 WHERE account_id = $1::uuid AND appeal_status = 'in_review' AND target_kind = 'post_media'
		UNION ALL
		SELECT id::text, 'story', created_at, coalesce(poster_object_key, object_key), coalesce(text_overlay, '')
		  FROM story_item
		 WHERE author_id = $1::uuid AND hidden_by_moderation AND deleted_at IS NULL AND expires_at > now()
		ORDER BY 3 DESC`, account)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []model.UnderReviewItem{}
	for rows.Next() {
		var it model.UnderReviewItem
		var key *string
		if err := rows.Scan(&it.ID, &it.Kind, &it.PostedAt, &key, &it.Title); err != nil {
			return nil, err
		}
		it.ThumbKey = key
		it.Step, it.Steps = 2, 4
		out = append(out, it)
	}
	return out, rows.Err()
}

// OpenRestrictionAppeal is when the caller's appeal of a messaging restriction
// was filed, nil when no appeal waits for an answer.
func OpenRestrictionAppeal(ctx context.Context, tx pgx.Tx, account string) (*time.Time, error) {
	var at *time.Time
	err := Bypass(ctx, tx, func() error {
		return tx.QueryRow(ctx, `SELECT max(created_at) FROM report WHERE subject_kind = 'account' AND subject_id = $1
			AND reason = 'appeal' AND status = 'open' AND reporter_id IS NULL`, account).Scan(&at)
	})
	return at, err
}
