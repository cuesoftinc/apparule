package repository

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// ── Post to 3D (docs/api.md §2.12) ───────────────────────────────────────

// Garment3DRow is a post's 3D garment row.
type Garment3DRow struct {
	PostID     string
	Source     string
	Status     string
	JobID      *string
	GLBKey     *string
	PreviewKey *string
	Wearer     *string
	BaseColour *string
	Reason     *string
}

const garment3DCols = `post_id, source, status, job_id, glb_key, preview_key, wearer, base_colour, reason`

func scanGarment3D(r pgx.Row) (*Garment3DRow, error) {
	var g Garment3DRow
	err := r.Scan(&g.PostID, &g.Source, &g.Status, &g.JobID, &g.GLBKey, &g.PreviewKey, &g.Wearer, &g.BaseColour, &g.Reason)
	return &g, err
}

// GetGarment3D reads a post's garment; nil when the post has none.
func GetGarment3D(ctx context.Context, tx pgx.Tx, postID string) (*Garment3DRow, error) {
	g, err := scanGarment3D(tx.QueryRow(ctx, `SELECT `+garment3DCols+` FROM post_garment3d WHERE post_id = $1`, postID))
	if err == pgx.ErrNoRows {
		return nil, nil
	}
	return g, err
}

// QueueGarment3D writes the queued row of a post once; it reports whether
// this call wrote it (a post already queued, ready or failed is left alone).
func QueueGarment3D(ctx context.Context, tx pgx.Tx, postID, jobID, inputHash string) (bool, error) {
	tag, err := tx.Exec(ctx, `INSERT INTO post_garment3d (post_id, source, status, job_id, input_hash) VALUES ($1, 'post', 'queued', $2, $3)
		ON CONFLICT (post_id) DO NOTHING`, postID, jobID, inputHash)
	return tag.RowsAffected() == 1, err
}

// FinishGarment3D applies a worker result to the row whose current job is
// jobID and is still open; a stale or repeated result changes nothing.
func FinishGarment3D(ctx context.Context, tx pgx.Tx, jobID, postID string, ready bool, glb, preview, wearer, colour, reason, category *string) (bool, error) {
	status := "failed"
	if ready {
		status = "ready"
	}
	tag, err := tx.Exec(ctx, `UPDATE post_garment3d SET status = $3, glb_key = $4, preview_key = $5, wearer = $6, base_colour = $7, reason = $8,
			category = CASE WHEN $3 = 'ready' THEN COALESCE($9, category) ELSE category END,
			ready_at = CASE WHEN $3 = 'ready' THEN now() END, updated_at = now()
		WHERE post_id = $2 AND job_id = $1 AND status IN ('queued', 'processing')`, jobID, postID, status, glb, preview, wearer, colour, reason, category)
	return tag.RowsAffected() == 1, err
}

// GarmentEligiblePost is the one rule for a post that may have a 3D garment made: a published photo post, not hidden, its pictures ready.
// It returns the caption the request carries; ok is false for any other post. Every path that queues a garment job asks it, and
// PostsWithoutGarment3D and PostsWithOpenGarment3D select by the same rule.
func GarmentEligiblePost(ctx context.Context, tx pgx.Tx, postID string) (caption string, ok bool, err error) {
	err = tx.QueryRow(ctx, `SELECT p.caption FROM post p WHERE p.id = $1 AND p.kind = 'image' AND p.hidden_at IS NULL AND p.playback_state = 'ready'`,
		postID).Scan(&caption)
	if err == pgx.ErrNoRows {
		return "", false, nil
	}
	return caption, err == nil, err
}

// PostGarmentLength is the garment length (cm) the post's seller gave, nil when none.
func PostGarmentLength(ctx context.Context, tx pgx.Tx, postID string) (*float64, error) {
	var cm *float64
	err := tx.QueryRow(ctx, `SELECT garment_length_cm FROM post WHERE id = $1`, postID).Scan(&cm)
	if err == pgx.ErrNoRows {
		return nil, nil
	}
	return cm, err
}

// SetGarment3DHemCut records whether the reader saw the hem cut off by the photo, for the job that is still open on the row.
func SetGarment3DHemCut(ctx context.Context, tx pgx.Tx, jobID, postID string, hemCut bool) error {
	_, err := tx.Exec(ctx, `UPDATE post_garment3d SET hem_cut = $3 WHERE post_id = $2 AND job_id = $1 AND source = 'post'`, jobID, postID, hemCut)
	return err
}

// AttachSketchGarment makes a ready sketch the post's garment.
func AttachSketchGarment(ctx context.Context, tx pgx.Tx, postID string, s *SketchRow) error {
	_, err := tx.Exec(ctx, `INSERT INTO post_garment3d (post_id, source, status, job_id, glb_key, preview_key, wearer, base_colour, ready_at)
		VALUES ($1, 'sketch', 'ready', $2, $3, $4, $5, $6, now())
		ON CONFLICT (post_id) DO UPDATE SET source = 'sketch', status = 'ready', job_id = EXCLUDED.job_id, glb_key = EXCLUDED.glb_key,
			preview_key = EXCLUDED.preview_key, wearer = EXCLUDED.wearer, base_colour = EXCLUDED.base_colour, reason = NULL,
			ready_at = now(), updated_at = now()`,
		postID, s.JobID, s.GLBKey, s.PreviewKey, s.Wearer, s.BaseColour)
	return err
}

// FailGarment3DJob fails the open row of a job whose result could not be stored.
func FailGarment3DJob(ctx context.Context, tx pgx.Tx, jobID, reason string) error {
	if _, err := tx.Exec(ctx, `UPDATE post_garment3d SET status = 'failed', reason = $2, updated_at = now()
		WHERE job_id = $1 AND status IN ('queued', 'processing')`, jobID, reason); err != nil {
		return err
	}
	_, err := tx.Exec(ctx, `UPDATE designer_garment_sketch SET status = 'failed', reason = $2, updated_at = now()
		WHERE job_id = $1 AND status IN ('queued', 'processing')`, jobID, reason)
	return err
}

// ExpireOpenGarment3D fails the garment requests, a post's and a designer sketch's, whose result was lost (a worker dead-lettered it, a bus fault
// dropped it), so the person is not left on "Making the 3D Dress" for ever and the garment3d.open_age_seconds gauge returns to zero. A request is lost
// when it has been queued or processing since before hardCutoff (a bulk redraw is a first-in, first-out backlog that can run for hours, so only a day
// is certainly lost), or since before idleCutoff while no request has been answered, ready or failed by the worker (not by this expiry), since activeSince: a queue that is answering
// requests is only busy, one that answers none for an hour is not working. A result that lands later changes nothing (a finish only takes an open
// row). Both tables the gauge reads (OpenGarment3D) are covered, and a post's garment comes back with a redraw or REQUEUE=failed.
func ExpireOpenGarment3D(ctx context.Context, tx pgx.Tx, hardCutoff, idleCutoff, activeSince time.Time) (posts, sketches int64, err error) {
	const reason = "The 3D dress did not come back in time."
	const lost = `status IN ('queued', 'processing') AND (updated_at < $1 OR (updated_at < $2 AND NOT EXISTS (
			SELECT 1 FROM post_garment3d WHERE (status = 'ready' OR (status = 'failed' AND reason IS DISTINCT FROM $4)) AND updated_at > $3
			UNION ALL SELECT 1 FROM designer_garment_sketch WHERE (status = 'ready' OR (status = 'failed' AND reason IS DISTINCT FROM $4)) AND updated_at > $3)))`
	tag, err := tx.Exec(ctx, `UPDATE post_garment3d SET status = 'failed', reason = $4, updated_at = now()
		WHERE `+lost, hardCutoff, idleCutoff, activeSince, reason)
	if err != nil {
		return 0, 0, err
	}
	posts = tag.RowsAffected()
	tag, err = tx.Exec(ctx, `UPDATE designer_garment_sketch SET status = 'failed', reason = $4, updated_at = now()
		WHERE `+lost, hardCutoff, idleCutoff, activeSince, reason)
	return posts, tag.RowsAffected(), err
}

// PostImageKeys is a post's first max image keys, in order.
func PostImageKeys(ctx context.Context, tx pgx.Tx, postID string, max int) ([]string, error) {
	return ids(ctx, tx, `SELECT object_key FROM post_media WHERE post_id = $1 AND kind = 'image' ORDER BY position LIMIT $2`, postID, max)
}

// UnqueuedPost is a published photo post with no garment row.
type UnqueuedPost struct {
	ID      string
	Caption string
}

// PostsWithoutGarment3D lists up to limit published photo posts lacking a
// post_garment3d row, oldest first.
func PostsWithoutGarment3D(ctx context.Context, tx pgx.Tx, limit int) ([]UnqueuedPost, error) {
	rows, err := tx.Query(ctx, `SELECT p.id, p.caption FROM post p
		WHERE p.kind = 'image' AND p.hidden_at IS NULL AND p.playback_state = 'ready'
			AND NOT EXISTS (SELECT 1 FROM post_garment3d g WHERE g.post_id = p.id)
			AND EXISTS (SELECT 1 FROM post_media m WHERE m.post_id = p.id AND m.kind = 'image')
		ORDER BY p.created_at, p.id LIMIT $1`, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*UnqueuedPost, error) {
		var p UnqueuedPost
		return &p, r.Scan(&p.ID, &p.Caption)
	})
}

// PostsWithOpenGarment3D lists up to limit published photo posts whose garment has one of statuses and was last touched
// before cutoff, oldest first.
func PostsWithOpenGarment3D(ctx context.Context, tx pgx.Tx, statuses []string, cutoff time.Time, limit int) ([]UnqueuedPost, error) {
	rows, err := tx.Query(ctx, `SELECT p.id, p.caption FROM post p JOIN post_garment3d g ON g.post_id = p.id
		WHERE p.kind = 'image' AND p.hidden_at IS NULL AND p.playback_state = 'ready'
			AND g.source = 'post' AND g.status = ANY($1) AND g.updated_at < $2
		ORDER BY g.updated_at, p.id LIMIT $3`, statuses, cutoff, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*UnqueuedPost, error) {
		var p UnqueuedPost
		return &p, r.Scan(&p.ID, &p.Caption)
	})
}

// RequeueGarment3D gives a garment row of one of statuses a new job; the old job's result then changes nothing. It returns the
// category the garment already has when the post's inputs (inputHash) are the ones it was read from, else nil: a post whose
// photos, caption or tags changed starts its reading over, and the stored category is cleared.
func RequeueGarment3D(ctx context.Context, tx pgx.Tx, postID, jobID string, statuses []string, inputHash string) (bool, *string, error) {
	var kept *string
	err := tx.QueryRow(ctx, `WITH old AS (SELECT category, input_hash IS NOT DISTINCT FROM $4 AS same FROM post_garment3d
			WHERE post_id = $1 AND source = 'post' AND status = ANY($3) FOR UPDATE),
		upd AS (UPDATE post_garment3d g SET job_id = $2, status = 'queued', reason = NULL, updated_at = now(),
			category = CASE WHEN old.same THEN old.category END, input_hash = $4
			FROM old WHERE g.post_id = $1 RETURNING 1)
		SELECT CASE WHEN old.same THEN old.category END FROM old, upd`, postID, jobID, statuses, inputHash).Scan(&kept)
	if err == pgx.ErrNoRows {
		return false, nil, nil
	}
	return err == nil, kept, err
}

// GarmentObjects lists the stored files a post's garment holds.
func GarmentObjects(ctx context.Context, tx pgx.Tx, postID string) ([]string, error) {
	return ids(ctx, tx, `SELECT k FROM post_garment3d g, unnest(ARRAY[g.glb_key, g.preview_key]) k
			WHERE g.post_id = $1 AND g.source = 'post' AND k IS NOT NULL
		UNION SELECT k FROM garment_fit f, unnest(ARRAY[f.glb_key]) k WHERE f.post_id = $1`, postID)
}

// ── Sketches ─────────────────────────────────────────────────────────────

// SketchRow is a designer's garment sketch.
type SketchRow struct {
	ID         string
	DesignerID string
	Title      string
	ImageKey   string
	WearerHint *string
	Status     string
	JobID      *string
	GLBKey     *string
	PreviewKey *string
	Wearer     *string
	BaseColour *string
	Reason     *string
	CreatedAt  time.Time
}

const sketchCols = `id, designer_id, title, image_key, wearer_hint, status, job_id, glb_key, preview_key, wearer_hint, base_colour, reason, created_at`

func scanSketch(r pgx.Row) (*SketchRow, error) {
	var s SketchRow
	err := r.Scan(&s.ID, &s.DesignerID, &s.Title, &s.ImageKey, &s.WearerHint, &s.Status, &s.JobID, &s.GLBKey, &s.PreviewKey,
		&s.Wearer, &s.BaseColour, &s.Reason, &s.CreatedAt)
	return &s, translate(err)
}

// InsertSketch stores a queued sketch.
func InsertSketch(ctx context.Context, tx pgx.Tx, id, designerID, title, imageKey string, wearerHint *string, jobID string) error {
	_, err := tx.Exec(ctx, `INSERT INTO designer_garment_sketch (id, designer_id, title, image_key, wearer_hint, status, job_id)
		VALUES ($1, $2, $3, $4, $5, 'queued', $6)`, id, designerID, title, imageKey, wearerHint, jobID)
	return err
}

// SketchesOf lists a designer's sketches, newest first.
func SketchesOf(ctx context.Context, tx pgx.Tx, designerID string, limit int) ([]SketchRow, error) {
	rows, err := tx.Query(ctx, `SELECT `+sketchCols+` FROM designer_garment_sketch WHERE designer_id = $1
		ORDER BY created_at DESC, id LIMIT $2`, designerID, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, scanSketch)
}

// GetSketch reads a designer's own sketch.
func GetSketch(ctx context.Context, tx pgx.Tx, designerID, id string) (*SketchRow, error) {
	return scanSketch(tx.QueryRow(ctx, `SELECT `+sketchCols+` FROM designer_garment_sketch WHERE id = $2 AND designer_id = $1`, designerID, id))
}

// CountSketchesToday is how many sketches a designer made in the last day.
func CountSketchesToday(ctx context.Context, tx pgx.Tx, designerID string) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM designer_garment_sketch WHERE designer_id = $1 AND created_at > now() - interval '1 day'`, designerID).Scan(&n)
	return n, err
}

// FinishSketch applies a worker result to the sketch whose current job is jobID.
func FinishSketch(ctx context.Context, tx pgx.Tx, jobID, sketchID string, ready bool, glb, preview, wearer, colour, reason *string) (bool, error) {
	status := "failed"
	if ready {
		status = "ready"
	}
	tag, err := tx.Exec(ctx, `UPDATE designer_garment_sketch SET status = $3, glb_key = $4, preview_key = $5,
			wearer_hint = coalesce($6, wearer_hint), base_colour = $7, reason = $8, updated_at = now()
		WHERE id = $2 AND job_id = $1 AND status IN ('queued', 'processing')`, jobID, sketchID, status, glb, preview, wearer, colour, reason)
	return tag.RowsAffected() == 1, err
}

// ── Fits ─────────────────────────────────────────────────────────────────

// GetGarmentFit is the cached fit key for a post, account and measurements; "" when none.
func GetGarmentFit(ctx context.Context, tx pgx.Tx, postID, accountID, hash string) (string, error) {
	var key string
	err := tx.QueryRow(ctx, `SELECT glb_key FROM garment_fit WHERE post_id = $1 AND account_id = $2 AND measures_hash = $3`,
		postID, accountID, hash).Scan(&key)
	if err == pgx.ErrNoRows {
		return "", nil
	}
	return key, err
}

// PutGarmentFit caches a fit.
func PutGarmentFit(ctx context.Context, tx pgx.Tx, postID, accountID, hash, key string) error {
	_, err := tx.Exec(ctx, `INSERT INTO garment_fit (post_id, account_id, measures_hash, glb_key) VALUES ($1, $2, $3, $4)
		ON CONFLICT (post_id, account_id, measures_hash) DO UPDATE SET glb_key = EXCLUDED.glb_key, created_at = now()`,
		postID, accountID, hash, key)
	return err
}

// Garment3DView is the wire shape of a garment row before its keys are signed.
func Garment3DView(g *Garment3DRow) *model.Garment3D {
	if g == nil {
		return nil
	}
	return &model.Garment3D{Status: g.Status, Kind: g.Source, Wearer: g.Wearer, BaseColour: g.BaseColour}
}

// PostGarmentContext is the words of a post besides its caption that name what it sells: its style tags and its pictures' descriptions.
func PostGarmentContext(ctx context.Context, tx pgx.Tx, postID string) (tags, alts []string, err error) {
	if err = tx.QueryRow(ctx, `SELECT style_tags FROM post WHERE id = $1`, postID).Scan(&tags); err != nil {
		return nil, nil, err
	}
	alts, err = ids(ctx, tx, `SELECT alt_text FROM post_media WHERE post_id = $1 AND kind = 'image' ORDER BY position`, postID)
	return tags, alts, err
}
