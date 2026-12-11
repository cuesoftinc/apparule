package repository

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"
)

// ── Try On pictures (R59; docs/api.md §2.12) ─────────────────────────────

// TryOnRenderRow is one picture of a shopper in a look. Every read and write
// is scoped to the owning account by row-level security.
type TryOnRenderRow struct {
	ID          string
	AccountID   string
	Purpose     string
	PostID      *string
	VariantHash string
	Status      string
	JobID       string
	PersonKind  string
	ImageKey    *string
	FabricID    *string
	ColourID    *string
	Reason      *string
	RequestedAt time.Time
}

const tryOnRenderCols = `id, account_id, purpose, post_id, variant_hash, status, job_id, person_kind, image_key, fabric_id, colour_id, reason, requested_at`

func scanTryOnRender(r pgx.Row) (*TryOnRenderRow, error) {
	var t TryOnRenderRow
	err := r.Scan(&t.ID, &t.AccountID, &t.Purpose, &t.PostID, &t.VariantHash, &t.Status, &t.JobID, &t.PersonKind, &t.ImageKey, &t.FabricID, &t.ColourID, &t.Reason, &t.RequestedAt)
	return &t, err
}

// GetTryOnRender reads the caller's picture of a variant of a post (postID ""
// for a portrait); nil when none.
func GetTryOnRender(ctx context.Context, tx pgx.Tx, accountID, postID, hash string) (*TryOnRenderRow, error) {
	t, err := scanTryOnRender(tx.QueryRow(ctx, `SELECT `+tryOnRenderCols+` FROM try_on_render
		WHERE account_id = $1 AND post_id IS NOT DISTINCT FROM nullif($2, '')::uuid AND variant_hash = $3`, accountID, postID, hash))
	if err == pgx.ErrNoRows {
		return nil, nil
	}
	return t, err
}

// LatestTryOnRender is the caller's most recently requested picture of a
// post (postID "" for a portrait); nil when none.
func LatestTryOnRender(ctx context.Context, tx pgx.Tx, accountID, postID string) (*TryOnRenderRow, error) {
	t, err := scanTryOnRender(tx.QueryRow(ctx, `SELECT `+tryOnRenderCols+` FROM try_on_render
		WHERE account_id = $1 AND post_id IS NOT DISTINCT FROM nullif($2, '')::uuid ORDER BY requested_at DESC, id LIMIT 1`, accountID, postID))
	if err == pgx.ErrNoRows {
		return nil, nil
	}
	return t, err
}

// QueueTryOnRender writes the queued row of a variant of a post (postID ""
// for a portrait). A row that is failed, or has been open for longer than
// stale, is queued again under the new job; any other row is left as it is
// and the call reports false.
func QueueTryOnRender(ctx context.Context, tx pgx.Tx, accountID, postID, hash, jobID, kind string, fabricID, colourID *string, stale time.Duration) (bool, error) {
	conflict := `ON CONFLICT (account_id, post_id, variant_hash)`
	if postID == "" {
		conflict = `ON CONFLICT (account_id, variant_hash) WHERE purpose = 'portrait'`
	}
	tag, err := tx.Exec(ctx, `INSERT INTO try_on_render (account_id, purpose, post_id, variant_hash, status, job_id, person_kind, fabric_id, colour_id)
		VALUES ($1, CASE WHEN $2 = '' THEN 'portrait' ELSE 'try_on' END, nullif($2, '')::uuid, $3, 'queued', $4, $5, $6, $7) `+conflict+`
		DO UPDATE SET status = 'queued', job_id = EXCLUDED.job_id,
			person_kind = EXCLUDED.person_kind, fabric_id = EXCLUDED.fabric_id, colour_id = EXCLUDED.colour_id,
			image_key = NULL, reason = NULL, ready_at = NULL, requested_at = now(), updated_at = now()
		WHERE try_on_render.status = 'failed' OR (try_on_render.status IN ('queued', 'rendering') AND try_on_render.requested_at < now() - make_interval(secs => $8))`,
		accountID, postID, hash, jobID, kind, fabricID, colourID, stale.Seconds())
	return tag.RowsAffected() == 1, err
}

// LogTryOnRender records one render request for the rate limit; the log
// outlives a deleted picture, and a request older than two days goes.
func LogTryOnRender(ctx context.Context, tx pgx.Tx, accountID, postID string) error {
	if _, err := tx.Exec(ctx, `DELETE FROM try_on_render_request WHERE account_id = $1 AND requested_at < now() - interval '2 days'`, accountID); err != nil {
		return err
	}
	_, err := tx.Exec(ctx, `INSERT INTO try_on_render_request (account_id, purpose, post_id)
		VALUES ($1, CASE WHEN $2 = '' THEN 'portrait' ELSE 'try_on' END, nullif($2, '')::uuid)`, accountID, postID)
	return err
}

// CountTryOnRenders is how many renders the account requested within window,
// of every kind (postID "" and purpose ""), of one post, or of one purpose,
// and how long until the oldest of them leaves the window.
func CountTryOnRenders(ctx context.Context, tx pgx.Tx, accountID, postID, purpose string, window time.Duration) (int, time.Duration, error) {
	var n int
	var wait *float64
	err := tx.QueryRow(ctx, `SELECT count(*), extract(epoch FROM min(requested_at) + make_interval(secs => $3) - now())::float8
		FROM try_on_render_request
		WHERE account_id = $1 AND requested_at > now() - make_interval(secs => $3) AND ($2 = '' OR post_id::text = $2) AND ($4 = '' OR purpose = $4)`,
		accountID, postID, window.Seconds(), purpose).Scan(&n, &wait)
	if wait == nil {
		return n, 0, err
	}
	return n, time.Duration(*wait * float64(time.Second)), err
}

// TryOnRenderObjects lists the stored pictures every account holds of a post,
// read as the system before the post and its pictures' rows go.
func TryOnRenderObjects(ctx context.Context, tx pgx.Tx, postID string) ([]string, error) {
	return ids(ctx, tx, `SELECT image_key FROM try_on_render WHERE post_id = $1 AND image_key IS NOT NULL`, postID)
}

// FinishTryOnRender applies a worker result to the row whose current job is
// jobID and is still open; a stale or repeated result changes nothing.
func FinishTryOnRender(ctx context.Context, tx pgx.Tx, jobID, accountID, postID string, ready bool, imageKey, reason *string) (bool, error) {
	status := "failed"
	if ready {
		status = "ready"
	}
	tag, err := tx.Exec(ctx, `UPDATE try_on_render SET status = $4, image_key = $5, reason = $6,
			ready_at = CASE WHEN $4 = 'ready' THEN now() END, updated_at = now()
		WHERE job_id = $1 AND account_id = $2 AND post_id IS NOT DISTINCT FROM nullif($3, '')::uuid AND status IN ('queued', 'rendering')`,
		jobID, accountID, postID, status, imageKey, reason)
	return tag.RowsAffected() == 1, err
}

// FailTryOnRenderJob fails the open row of a job whose result could not be stored.
func FailTryOnRenderJob(ctx context.Context, tx pgx.Tx, jobID, reason string) error {
	_, err := tx.Exec(ctx, `UPDATE try_on_render SET status = 'failed', reason = $2, updated_at = now()
		WHERE job_id = $1 AND status IN ('queued', 'rendering')`, jobID, reason)
	return err
}

// TryOnRenderKeyHeld is true when a picture row names the key.
func TryOnRenderKeyHeld(ctx context.Context, tx pgx.Tx, key string) (bool, error) {
	var held bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM try_on_render WHERE image_key = $1)`, key).Scan(&held)
	return held, err
}

// DeleteTryOnRenders removes the account's pictures, narrowed to one post
// (postID) and to one purpose (try_on or portrait) when named, and to those
// made from the shopper's photo when photoOnly; it returns the stored files
// they held.
func DeleteTryOnRenders(ctx context.Context, tx pgx.Tx, accountID, postID, purpose string, photoOnly bool) ([]string, error) {
	return ids(ctx, tx, `WITH gone AS (DELETE FROM try_on_render WHERE account_id = $1 AND ($2 = '' OR post_id::text = $2)
			AND ($3 = '' OR purpose = $3) AND (NOT $4 OR person_kind = 'photo') RETURNING image_key)
		SELECT image_key FROM gone WHERE image_key IS NOT NULL`, accountID, postID, purpose, photoOnly)
}

// LatestPortrait is the caller's most recently requested portrait; nil when none.
func LatestPortrait(ctx context.Context, tx pgx.Tx, accountID string) (*TryOnRenderRow, error) {
	t, err := scanTryOnRender(tx.QueryRow(ctx, `SELECT `+tryOnRenderCols+` FROM try_on_render
		WHERE account_id = $1 AND purpose = 'portrait' ORDER BY requested_at DESC, id LIMIT 1`, accountID))
	if err == pgx.ErrNoRows {
		return nil, nil
	}
	return t, err
}

// SelfTemplate is the measurement template on the caller's own vault profile
// (women or men); nil before one is chosen.
func SelfTemplate(ctx context.Context, tx pgx.Tx, accountID string) (*string, error) {
	var t *string
	err := tx.QueryRow(ctx, `SELECT measurement_template FROM customer WHERE account_id = $1 AND kind = 'self'`, accountID).Scan(&t)
	return t, translate(err)
}

// PostRenderImageKey is the post photo a render takes the garment from: the
// first picture, or a Reel's poster; "" when the post has neither.
func PostRenderImageKey(ctx context.Context, tx pgx.Tx, postID string) (string, error) {
	var key *string
	err := tx.QueryRow(ctx, `SELECT CASE WHEN kind = 'image' THEN object_key ELSE poster_object_key END
		FROM post_media WHERE post_id = $1 ORDER BY position LIMIT 1`, postID).Scan(&key)
	if err == pgx.ErrNoRows || key == nil {
		return "", nil
	}
	return *key, err
}

// ── The consent to send the shopper's own photo to a try-on provider ──────

// TryOnPhotoConsent is whether the account allows its measurement photo to
// go to a try-on provider, when that last changed, and whether it keeps
// photo processing on (R38's Privacy switch: off means no photo is used).
func TryOnPhotoConsent(ctx context.Context, tx pgx.Tx, accountID string) (consented bool, at *time.Time, processing bool, err error) {
	err = tx.QueryRow(ctx, `SELECT try_on_photo_consent, try_on_photo_consent_at,
			coalesce((privacy_prefs->>'ai_processing')::boolean, true) FROM account WHERE id = $1`, accountID).Scan(&consented, &at, &processing)
	return consented, at, processing, translate(err)
}

// SetTryOnPhotoConsent stores the consent and the time it changed.
func SetTryOnPhotoConsent(ctx context.Context, tx pgx.Tx, accountID string, on bool) (*time.Time, error) {
	var at *time.Time
	err := tx.QueryRow(ctx, `UPDATE account SET try_on_photo_consent = $2, try_on_photo_consent_at = now() WHERE id = $1
		RETURNING try_on_photo_consent_at`, accountID, on).Scan(&at)
	return at, translate(err)
}
