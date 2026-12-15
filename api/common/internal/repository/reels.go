package repository

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// reelCols reads a Reel for viewer $1; the first post_media row carries the
// poster and the ladder prefix.
const reelCols = `p.id, p.kind, ` + accountRefCols + `, p.caption, p.style_tags, p.base_price_cents, coalesce(p.currency, ''), p.duration_ms,
	p.playback_state, p.playback_error_code, p.like_count, p.comment_count, p.repost_count, p.save_count, p.share_count, p.view_count,
	EXISTS (SELECT 1 FROM post_like l WHERE l.post_id = p.id AND l.account_id = $1),
	EXISTS (SELECT 1 FROM post_save sv WHERE sv.post_id = p.id AND sv.account_id = $1),
	EXISTS (SELECT 1 FROM repost r WHERE r.post_id = p.id AND r.account_id = $1),
	p.created_at, pm.poster_object_key, pm.hls_prefix,
	` + tryOnReadyCol + `, p.host_hidden_at IS NOT NULL`

const reelFrom = ` FROM post p JOIN designer_profile d ON d.id = p.designer_id JOIN account a ON a.id = d.account_id
	LEFT JOIN LATERAL (SELECT poster_object_key, hls_prefix FROM post_media m WHERE m.post_id = p.id ORDER BY position LIMIT 1) pm ON true`

// tryOnReadyCol is true when the post has a 3D garment ready to try on; the one
// place the Try On pill's rule lives, for posts and Reels.
const tryOnReadyCol = `EXISTS (SELECT 1 FROM post_garment3d g WHERE g.post_id = p.id AND g.status = 'ready')`

// reelVisible is the rule every read of a Reel shares: a Reel or replay, not
// hidden, ready (its author sees it in any state), the author active and not
// blocked either way. $1 is the viewer.
var reelVisible = ` p.kind IN ('reel', 'replay') AND p.hidden_at IS NULL AND (p.playback_state = 'ready' OR a.id = $1)` + notBlocked + ticketedReplayGate

func scanReels(rows pgx.Rows) ([]model.Reel, error) {
	return collect(rows, func(r pgx.Row) (*model.Reel, error) {
		var v model.Reel
		var price *int64
		var currency, state string
		var duration *int
		var errCode, poster, hls *string
		d := &v.Designer
		err := r.Scan(&v.ID, &v.Kind, &d.ID, &d.Username, &d.DisplayName, &d.AvatarURL, &d.IsDesigner, &d.Verified, &v.Caption, &v.StyleTags,
			&price, &currency, &duration, &state, &errCode, &v.LikeCount, &v.CommentCount, &v.RepostCount, &v.SaveCount, &v.ShareCount, &v.ViewCount,
			&v.Liked, &v.Saved, &v.Reposted, &v.CreatedAt, &poster, &hls, &v.TryOnReady, &v.HostHidden)
		if err != nil {
			return nil, err
		}
		if price != nil {
			v.Price = &model.MoneyAny{AmountMinor: *price, Currency: currency}
		}
		if duration != nil {
			v.DurationMS = *duration
		}
		if v.StyleTags == nil {
			v.StyleTags = []string{}
		}
		v.Playback = model.Playback{State: state, ErrorCode: errCode}
		if poster != nil {
			v.PosterKey = *poster
		}
		if state == "ready" && hls != nil {
			v.ManifestKey = *hls + "master.m3u8"
		}
		return &v, nil
	})
}

// getReelSQL reads Reel or replay $2 if viewer $1 may see it.
var getReelSQL = `SELECT ` + reelCols + reelFrom + ` WHERE p.id::text = $2 AND` + reelVisible

// GetReel reads a visible Reel or replay for the viewer.
func GetReel(ctx context.Context, tx pgx.Tx, viewerID, id string) (*model.Reel, error) {
	rows, err := tx.Query(ctx, getReelSQL, viewerID, id)
	if err != nil {
		return nil, err
	}
	list, err := scanReels(rows)
	if err != nil {
		return nil, err
	}
	if len(list) == 0 {
		return nil, ErrNotFound
	}
	return &list[0], nil
}

const postKindSQL = `SELECT kind FROM post WHERE id::text = $1`

// PostKind is the kind of a post, or ErrNotFound.
func PostKind(ctx context.Context, tx pgx.Tx, id string) (string, error) {
	var kind string
	err := tx.QueryRow(ctx, postKindSQL, id).Scan(&kind)
	return kind, translate(err)
}

// ReelsByIDs reads visible Reels in the given order (ranked pages).
func ReelsByIDs(ctx context.Context, tx pgx.Tx, viewerID string, ids []string) ([]model.Reel, error) {
	rows, err := tx.Query(ctx, `SELECT `+reelCols+reelFrom+` WHERE p.id::text = ANY($2) AND`+reelVisible, viewerID, ids)
	if err != nil {
		return nil, err
	}
	list, err := scanReels(rows)
	if err != nil {
		return nil, err
	}
	byID := make(map[string]model.Reel, len(list))
	for _, v := range list {
		byID[v.ID] = v
	}
	out := make([]model.Reel, 0, len(ids))
	for _, id := range ids {
		if v, ok := byID[id]; ok {
			out = append(out, v)
		}
	}
	return out, nil
}

// ReelsByDesigner is a designer's Reels grid, newest first.
func ReelsByDesigner(ctx context.Context, tx pgx.Tx, viewerID, designerID string, offset, limit int) ([]model.Reel, error) {
	rows, err := tx.Query(ctx, `SELECT `+reelCols+reelFrom+` WHERE d.id = $2 AND`+reelVisible+`
		ORDER BY p.created_at DESC, p.id OFFSET $3 LIMIT $4`, viewerID, designerID, offset, limit)
	if err != nil {
		return nil, err
	}
	return scanReels(rows)
}

// ForYouReelIDs ranks For You (v1): ready Reels of other accounts, newest
// first, with a 48-hour lift for designers the viewer follows and up to a few
// hours for engagement, so a followed Reel outranks a stranger's a little
// newer one (api.md §2.7 "follows and affinity plus a recency floor").
func ForYouReelIDs(ctx context.Context, tx pgx.Tx, viewerID string, max int) ([]string, error) {
	return ids(ctx, tx, `SELECT p.id::text`+reelFrom+`
		WHERE a.id <> $1 AND p.playback_state = 'ready' AND`+reelVisible+` AND`+discoverable+` AND NOT `+notInterestedHides+`
		ORDER BY extract(epoch FROM p.created_at)
			+ CASE WHEN EXISTS (SELECT 1 FROM follow f WHERE f.follower_id = $1 AND f.designer_id = d.id) THEN 172800 ELSE 0 END
			+ 3600 * ln(1 + p.like_count + 2 * p.repost_count + p.comment_count)
			- 172800 * `+notInterestedWeight+` DESC, p.id LIMIT $2`, viewerID, max)
}

// FollowingReelIDs ranks Following: Reels of followed designers and Reels
// followed accounts reposted, newest activity first, each once.
func FollowingReelIDs(ctx context.Context, tx pgx.Tx, viewerID string, max int) ([]string, error) {
	return ids(ctx, tx, `SELECT p.id::text`+reelFrom+`
		WHERE p.playback_state = 'ready' AND`+reelVisible+` AND`+discoverable+` AND NOT `+notInterestedHides+` AND (
			EXISTS (SELECT 1 FROM follow f WHERE f.follower_id = $1 AND f.designer_id = d.id)
			OR EXISTS (`+followedRepost+`))
		ORDER BY greatest(
			CASE WHEN EXISTS (SELECT 1 FROM follow f WHERE f.follower_id = $1 AND f.designer_id = d.id) THEN p.created_at END,
			(SELECT max(r.created_at) FROM repost r JOIN designer_profile rd ON rd.account_id = r.account_id
				JOIN follow rf ON rf.designer_id = rd.id AND rf.follower_id = $1 WHERE r.post_id = p.id AND NOT app_blocked($1, r.account_id))
		) DESC, p.id LIMIT $2`, viewerID, max)
}

// followedRepost is the reposts of post p by accounts the viewer follows.
const followedRepost = `SELECT 1 FROM repost r JOIN designer_profile rd ON rd.account_id = r.account_id
	JOIN follow rf ON rf.designer_id = rd.id AND rf.follower_id = $1
	WHERE r.post_id = p.id AND NOT app_blocked($1, r.account_id)`

// RepostedBy names, for each post, the most recent followed account that
// reposted it and how many other followed accounts did too.
func RepostedBy(ctx context.Context, tx pgx.Tx, viewerID string, postIDs []string) (map[string]model.RepostedBy, error) {
	rows, err := tx.Query(ctx, `SELECT DISTINCT ON (r.post_id) r.post_id::text, `+accountRefCols+`,
			(SELECT count(*) - 1 FROM repost r2 JOIN designer_profile rd2 ON rd2.account_id = r2.account_id
				JOIN follow rf2 ON rf2.designer_id = rd2.id AND rf2.follower_id = $1
				WHERE r2.post_id = r.post_id AND NOT app_blocked($1, r2.account_id))
		FROM repost r JOIN account a ON a.id = r.account_id JOIN designer_profile d ON d.account_id = a.id
		JOIN follow rf ON rf.designer_id = d.id AND rf.follower_id = $1
		WHERE r.post_id::text = ANY($2) AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND a.deletion_state = 'active' AND NOT app_blocked($1, a.id)
		ORDER BY r.post_id, r.created_at DESC`, viewerID, postIDs)
	if err != nil {
		return nil, err
	}
	type row struct {
		id string
		by model.RepostedBy
	}
	list, err := collect(rows, func(r pgx.Row) (*row, error) {
		var x row
		a := &x.by.Account
		err := r.Scan(&x.id, &a.ID, &a.Username, &a.DisplayName, &a.AvatarURL, &a.IsDesigner, &a.Verified, &x.by.Others)
		return &x, err
	})
	out := make(map[string]model.RepostedBy, len(list))
	for _, x := range list {
		out[x.id] = x.by
	}
	return out, err
}

// NewReel is a Reel ready to insert; the source and poster already sit under media/.
type NewReel struct {
	ID             string
	DesignerID     string
	Caption        string
	StyleTags      []string
	BasePriceCents *int64
	Currency       string
	TurnaroundDays int
	DurationMS     int
	Width          int
	Height         int
	AltText        string
	SourceKey      string
	PosterKey      *string
	JobRequestID   string
	JobID          string
	OwnerID        string
}

// InsertReel writes the post (processing), its one video row and the
// transcode job; the job id is returned by the caller's NewReel.
func InsertReel(ctx context.Context, tx pgx.Tx, r NewReel) error {
	if r.BasePriceCents != nil && r.Currency == "" {
		return ErrPriceWithoutCurrency
	}
	if r.StyleTags == nil {
		r.StyleTags = []string{}
	}
	if _, err := tx.Exec(ctx, `INSERT INTO post (id, designer_id, caption, style_tags, base_price_cents, currency, turnaround_days,
			kind, duration_ms, playback_state)
		VALUES ($1, $2, $3, $4, $5, nullif($6, ''), $7, 'reel', $8, 'processing')`,
		r.ID, r.DesignerID, r.Caption, r.StyleTags, r.BasePriceCents, r.Currency, r.TurnaroundDays, r.DurationMS); err != nil {
		return err
	}
	thumb := r.SourceKey
	if r.PosterKey != nil {
		thumb = *r.PosterKey
	}
	if _, err := tx.Exec(ctx, `INSERT INTO post_media (post_id, position, object_key, alt_text, width, height, kind, duration_ms, poster_object_key)
		VALUES ($1, 0, $2, $3, $4, $5, 'video', $6, $7)`, r.ID, thumb, r.AltText, r.Width, r.Height, r.DurationMS, r.PosterKey); err != nil {
		return err
	}
	// media_job is a system table: the author sees the stage on the post.
	return Bypass(ctx, tx, func() error {
		_, err := tx.Exec(ctx, `INSERT INTO media_job (id, owner_id, post_id, source_object_key, request_id) VALUES ($1, $2, $3, $4, $5)`,
			r.JobID, r.OwnerID, r.ID, r.SourceKey, r.JobRequestID)
		return err
	})
}

// MediaRowFull is an uploaded media row with its video fields.
type MediaRowFull struct {
	MediaRow
	MediaType  string
	DurationMS *int
	PosterKey  *string
}

// GetMediaFull reads media rows by id with their video fields.
func GetMediaFull(ctx context.Context, tx pgx.Tx, ids []string) ([]MediaRowFull, error) {
	rows, err := tx.Query(ctx, `SELECT m.id, m.batch_id, m.account_id, m.kind, m.position, m.object_key, m.width, m.height,
			m.size_bytes, m.stage, NULL::uuid, m.media_type, m.duration_ms, m.poster_object_key
		FROM media m WHERE m.id::text = ANY($1)`, ids)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*MediaRowFull, error) {
		var m MediaRowFull
		err := r.Scan(&m.ID, &m.BatchID, &m.AccountID, &m.Kind, &m.Position, &m.Key, &m.Width, &m.Height, &m.Size, &m.Stage,
			&m.RequestID, &m.MediaType, &m.DurationMS, &m.PosterKey)
		return &m, err
	})
}

// FillVideoBatch stores a batch's one uploaded video (media.uploaded with
// `video`) and marks it ready; a batch already filled is left alone.
func FillVideoBatch(ctx context.Context, tx pgx.Tx, batchID, accountID, kind string, key string, width, height int, size int64, durationMS int, posterKey *string) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE media_batch SET status = 'ready' WHERE id = $1 AND status = 'awaiting_upload'`, batchID)
	if err != nil || tag.RowsAffected() == 0 {
		return false, err
	}
	_, err = tx.Exec(ctx, `INSERT INTO media (batch_id, account_id, kind, position, object_key, width, height, size_bytes, media_type, duration_ms, poster_object_key)
		VALUES ($1, $2, $3, 0, $4, $5, $6, $7, 'video', $8, $9)`, batchID, accountID, kind, key, width, height, size, durationMS, posterKey)
	return err == nil, err
}

// TranscodeJob is a media_job row with the post it serves.
type TranscodeJob struct {
	ID           string
	PostID       string
	OwnerID      string
	State        string
	RequestID    string
	Attempts     int
	SourceKey    string
	CreatedAt    time.Time
	SourceWidth  int
	SourceHeight int
	DurationMS   int
	PosterKey    *string
	ErrorCode    string
}

// LockTranscodeJob reads a job under its row lock.
func LockTranscodeJob(ctx context.Context, tx pgx.Tx, id string) (*TranscodeJob, error) {
	var j TranscodeJob
	err := tx.QueryRow(ctx, `SELECT j.id, j.post_id, j.owner_id, j.state, j.request_id, j.attempts, j.source_object_key, j.created_at,
			coalesce(pm.width, 0), coalesce(pm.height, 0), coalesce(p.duration_ms, 0), pm.poster_object_key, coalesce(j.error_code, '')
		FROM media_job j JOIN post p ON p.id = j.post_id LEFT JOIN post_media pm ON pm.post_id = p.id AND pm.position = 0
		WHERE j.id::text = $1 FOR UPDATE OF j`, id).
		Scan(&j.ID, &j.PostID, &j.OwnerID, &j.State, &j.RequestID, &j.Attempts, &j.SourceKey, &j.CreatedAt,
			&j.SourceWidth, &j.SourceHeight, &j.DurationMS, &j.PosterKey, &j.ErrorCode)
	return &j, translate(err)
}

// FinishTranscode records a job's result and sets the post's playback.
func FinishTranscode(ctx context.Context, tx pgx.Tx, j *TranscodeJob, ready bool, providerJob, hlsPrefix, posterKey *string, durationMS *int, errCode *string) error {
	state := "failed"
	if ready {
		state = "ready"
	}
	if _, err := tx.Exec(ctx, `UPDATE media_job SET state = $2, provider_job = coalesce($3, provider_job), error_code = $4, finished_at = now()
		WHERE id = $1`, j.ID, state, providerJob, errCode); err != nil {
		return err
	}
	if !ready {
		_, err := tx.Exec(ctx, `UPDATE post SET playback_state = 'failed', playback_error_code = $2 WHERE id = $1`, j.PostID, errCode)
		return err
	}
	if _, err := tx.Exec(ctx, `UPDATE post SET playback_state = 'ready', playback_error_code = NULL,
			duration_ms = coalesce($2, duration_ms) WHERE id = $1`, j.PostID, durationMS); err != nil {
		return err
	}
	_, err := tx.Exec(ctx, `UPDATE post_media SET hls_prefix = $2, poster_object_key = coalesce($3, poster_object_key),
			object_key = coalesce($3, object_key), duration_ms = coalesce($4, duration_ms)
		WHERE post_id = $1 AND position = 0`, j.PostID, hlsPrefix, posterKey, durationMS)
	return err
}

// StuckTranscodeJobs lists queued or processing jobs that are due a re-send: a job waits base, then twice that
// for each send already made, never more than limit.
func StuckTranscodeJobs(ctx context.Context, tx pgx.Tx, base, limit time.Duration) ([]string, error) {
	return ids(ctx, tx, `SELECT id::text FROM media_job WHERE state IN ('queued', 'processing')
		AND created_at < now() - make_interval(secs => least($1::float8 * power(2, attempts), $2::float8)) ORDER BY created_at`,
		base.Seconds(), limit.Seconds())
}

// SpentTranscodeSources lists the sources of jobs ready for a day, to delete.
func SpentTranscodeSources(ctx context.Context, tx pgx.Tx, age time.Duration) (map[string]string, error) {
	rows, err := tx.Query(ctx, `SELECT id::text, source_object_key FROM media_job WHERE state = 'ready' AND source_deleted_at IS NULL
		AND finished_at < now() - make_interval(secs => $1) LIMIT 200`, age.Seconds())
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := map[string]string{}
	for rows.Next() {
		var id, key string
		if err := rows.Scan(&id, &key); err != nil {
			return nil, err
		}
		out[id] = key
	}
	return out, rows.Err()
}

func MarkTranscodeSourceDeleted(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `UPDATE media_job SET source_deleted_at = now() WHERE id = $1`, id)
	return err
}

// TouchTranscodeJob counts a re-send of a job.
func TouchTranscodeJob(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `UPDATE media_job SET attempts = attempts + 1, created_at = now() WHERE id = $1`, id)
	return err
}

// CountReelView counts a qualifying view when the account has none in the
// last 24 hours; it reports whether it counted.
func CountReelView(ctx context.Context, tx pgx.Tx, postID, accountID string) (bool, error) {
	tag, err := tx.Exec(ctx, `INSERT INTO reel_view (post_id, account_id) VALUES ($1, $2)
		ON CONFLICT (post_id, account_id) DO UPDATE SET viewed_at = now() WHERE reel_view.viewed_at < now() - interval '24 hours'`, postID, accountID)
	if err != nil || tag.RowsAffected() == 0 {
		return false, err
	}
	_, err = tx.Exec(ctx, `UPDATE post SET view_count = view_count + 1 WHERE id = $1`, postID)
	return err == nil, err
}

// ReelForView is what a view needs to qualify: the Reel's own length and
// whether the viewer may see it.
func ReelForView(ctx context.Context, tx pgx.Tx, viewerID, postID string) (durationMS int, authorAccount string, err error) {
	err = tx.QueryRow(ctx, `SELECT p.duration_ms, a.id`+reelFrom+` WHERE p.id::text = $2 AND p.playback_state = 'ready' AND`+reelVisible,
		viewerID, postID).Scan(&durationMS, &authorAccount)
	return durationMS, authorAccount, translate(err)
}

// ReelObjects are the objects a Reel owns besides its poster: the ladder's
// prefix (empty until ready) and the source video of its job.
func ReelObjects(ctx context.Context, tx pgx.Tx, postID string) (hlsPrefix string, sources []string, err error) {
	var prefix *string
	if err = tx.QueryRow(ctx, `SELECT hls_prefix FROM post_media WHERE post_id = $1 AND position = 0`, postID).Scan(&prefix); err != nil && err != pgx.ErrNoRows {
		return "", nil, err
	}
	if prefix != nil {
		hlsPrefix = *prefix
	}
	err = Bypass(ctx, tx, func() (err error) {
		sources, err = ids(ctx, tx, `SELECT source_object_key FROM media_job WHERE post_id = $1 AND source_deleted_at IS NULL
			AND NOT EXISTS (SELECT 1 FROM live_stream l WHERE l.replay_post_id = $1)`, postID)
		return err
	})
	return hlsPrefix, sources, err
}
