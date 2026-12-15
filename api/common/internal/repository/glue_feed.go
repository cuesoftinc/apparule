package repository

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// visiblePost is the one rule every feed, tab and repost list applies to a post
// (data-model.md §7.1, §7.9): not held, a Reel ready, its author live and not
// blocked either way. p is the post, a its author's account, $1 the viewer.
var visiblePost = `p.hidden_at IS NULL AND p.playback_state = 'ready' AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND a.deletion_state = 'active' AND NOT app_blocked($1, a.id)` + pressHeld + ` AND ` + replayAccess("$1")

// FollowingIDs ranks the Following tab: posts and Reels by followed designers,
// plus those followed accounts reposted, each once, newest first. A repost of a
// post whose author is followed does not move it; a reposted post by someone
// else sorts by its latest followed repost.
func FollowingIDs(ctx context.Context, tx pgx.Tx, viewerID string, max int) ([]string, error) {
	return ids(ctx, tx, followingSQL, viewerID, max)
}

// followingSQL ranks the Following tab for viewer $1, at most $2 posts.
var followingSQL = `
		WITH followed AS (
			SELECT d.id AS designer_id, d.account_id FROM follow f JOIN designer_profile d ON d.id = f.designer_id WHERE f.follower_id = $1
		), own AS (
			SELECT p.id, p.created_at AS at FROM post p
			JOIN designer_profile d ON d.id = p.designer_id JOIN account a ON a.id = d.account_id
			WHERE p.designer_id IN (SELECT designer_id FROM followed) AND ` + visiblePost + ` AND NOT ` + notInterestedHides + `
		), shared AS (
			SELECT r.post_id AS id, max(r.created_at) AS at FROM repost r
			JOIN followed f ON f.account_id = r.account_id
			JOIN account ra ON ra.id = r.account_id
			JOIN post p ON p.id = r.post_id JOIN designer_profile d ON d.id = p.designer_id JOIN account a ON a.id = d.account_id
			WHERE ` + visiblePost + ` AND` + discoverable + ` AND r.account_id <> a.id AND ra.suspended_at IS NULL AND ra.parent_held IS NOT TRUE AND NOT app_blocked($1, r.account_id)
				AND r.post_id NOT IN (SELECT id FROM own) AND NOT ` + notInterestedHides + `
			GROUP BY r.post_id
		)
		SELECT id::text FROM (SELECT id, at FROM own UNION ALL SELECT id, at FROM shared) x ORDER BY at DESC, id LIMIT $2`

// ForYouIDs ranks the For You tab: every visible post and Reel of someone else,
// engagement over age with followed designers ahead. It never carries a repost.
// A post the viewer said Not interested in is left out, and one from the same
// designer or with the same style tags ranks lower for a while (notInterestedWeight).
func ForYouIDs(ctx context.Context, tx pgx.Tx, viewerID string, max int) ([]string, error) {
	return ids(ctx, tx, forYouSQL, viewerID, max)
}

// forYouSQL ranks the For You tab for viewer $1, at most $2 posts.
var forYouSQL = `
		SELECT p.id::text FROM post p JOIN designer_profile d ON d.id = p.designer_id JOIN account a ON a.id = d.account_id
		WHERE a.id <> $1 AND ` + visiblePost + ` AND` + discoverable + ` AND NOT ` + notInterestedHides + `
		ORDER BY (1 + p.like_count + 2 * p.comment_count + 3 * p.repost_count)::float8
			* CASE WHEN EXISTS (SELECT 1 FROM follow f WHERE f.follower_id = $1 AND f.designer_id = d.id) THEN 3 ELSE 1 END
			/ power(extract(epoch FROM now() - p.created_at) / 3600.0 + 2, 1.5)
			/ (1 + 3 * ` + notInterestedWeight + `) DESC, p.created_at DESC, p.id LIMIT $2`

// FeedMeta is what a feed card adds to the post's own columns.
type FeedMeta struct {
	Kind        string
	DurationMS  *int
	ViewCount   int
	RepostCount int
	Reposted    bool
	PosterKey   *string
	State       string
	// HLSPrefix is the first media's ladder prefix once it is transcoded.
	HLSPrefix *string
}

func FeedMetaFor(ctx context.Context, tx pgx.Tx, viewerID string, ids []string) (map[string]FeedMeta, error) {
	rows, err := tx.Query(ctx, feedMetaSQL, viewerID, ids)
	if err != nil {
		return nil, err
	}
	return scanFeedMeta(rows)
}

const feedMetaSQL = `SELECT p.id::text, p.kind, p.duration_ms, p.view_count, p.repost_count,
			EXISTS (SELECT 1 FROM repost r WHERE r.post_id = p.id AND r.account_id = $1),
			pm.poster_object_key, p.playback_state, pm.hls_prefix
		FROM post p LEFT JOIN LATERAL (SELECT poster_object_key, hls_prefix FROM post_media m WHERE m.post_id = p.id ORDER BY m.position LIMIT 1) pm ON true
		WHERE p.id::text = ANY($2)`

func scanFeedMeta(rows pgx.Rows) (map[string]FeedMeta, error) {
	defer rows.Close()
	out := map[string]FeedMeta{}
	for rows.Next() {
		var id string
		var m FeedMeta
		if err := rows.Scan(&id, &m.Kind, &m.DurationMS, &m.ViewCount, &m.RepostCount, &m.Reposted, &m.PosterKey, &m.State, &m.HLSPrefix); err != nil {
			return nil, err
		}
		out[id] = m
	}
	return out, rows.Err()
}

// RepostedByFollowed attributes each post to the viewer's most recent followed
// reposter and counts the other followed accounts that reposted it (C43).
func RepostedByFollowed(ctx context.Context, tx pgx.Tx, viewerID string, ids []string) (map[string]*model.RepostedBy, error) {
	rows, err := tx.Query(ctx, repostedByFollowedSQL, viewerID, ids)
	if err != nil {
		return nil, err
	}
	return scanRepostedBy(rows)
}

const repostedByFollowedSQL = `SELECT r.post_id::text, a.id, a.username, a.display_name, a.avatar_url, d.verified
		FROM repost r JOIN designer_profile d ON d.account_id = r.account_id JOIN account a ON a.id = r.account_id
		JOIN follow f ON f.designer_id = d.id AND f.follower_id = $1
		JOIN post p ON p.id = r.post_id JOIN designer_profile pd ON pd.id = p.designer_id
		WHERE r.post_id::text = ANY($2) AND r.account_id <> pd.account_id AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND NOT app_blocked($1, a.id)
		ORDER BY r.post_id, r.created_at DESC, a.id`

func scanRepostedBy(rows pgx.Rows) (map[string]*model.RepostedBy, error) {
	defer rows.Close()
	out := map[string]*model.RepostedBy{}
	for rows.Next() {
		var post string
		ref := model.AccountRef{IsDesigner: true}
		if err := rows.Scan(&post, &ref.ID, &ref.Username, &ref.DisplayName, &ref.AvatarURL, &ref.Verified); err != nil {
			return nil, err
		}
		if by := out[post]; by != nil {
			by.Others++
		} else {
			out[post] = &model.RepostedBy{Account: ref}
		}
	}
	return out, rows.Err()
}

// ── Reposts ─────────────────────────────────────────────────────────────

// RepostablePost is nil when the viewer may repost the post: it exists, is not
// held, is ready, and neither author nor viewer blocked the other.
func RepostablePost(ctx context.Context, tx pgx.Tx, viewerID, postID string) error {
	if !IsUUID(postID) {
		return ErrNotFound
	}
	var ok bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM post p JOIN designer_profile d ON d.id = p.designer_id JOIN account a ON a.id = d.account_id
		WHERE p.id = $2 AND `+visiblePost+`)`, viewerID, postID).Scan(&ok)
	if err != nil {
		return err
	}
	if !ok {
		return ErrNotFound
	}
	return nil
}

// SetRepost is the idempotent toggle; the count moves in the same transaction
// as the row (S-10).
func SetRepost(ctx context.Context, tx pgx.Tx, postID, accountID string, on bool) (model.RepostState, error) {
	var count int
	var err error
	if on {
		err = tx.QueryRow(ctx, `WITH ins AS (INSERT INTO repost (post_id, account_id) VALUES ($1, $2) ON CONFLICT DO NOTHING RETURNING 1)
			UPDATE post SET repost_count = repost_count + (SELECT count(*) FROM ins)::int WHERE id = $1 RETURNING repost_count`, postID, accountID).Scan(&count)
	} else {
		err = tx.QueryRow(ctx, `WITH del AS (DELETE FROM repost WHERE post_id = $1 AND account_id = $2 RETURNING 1)
			UPDATE post SET repost_count = greatest(repost_count - (SELECT count(*) FROM del)::int, 0) WHERE id = $1 RETURNING repost_count`, postID, accountID).Scan(&count)
	}
	return model.RepostState{Reposted: on, RepostCount: count}, translate(err)
}

// RepostCursor is the keyset position of the Reposts tab.
type RepostCursor struct {
	At     time.Time
	PostID string
}

// RepostedIDs lists what an account reposted that the viewer may see, newest
// repost first, after the cursor.
func RepostedIDs(ctx context.Context, tx pgx.Tx, viewerID, accountID string, after *RepostCursor, limit int) ([]string, []time.Time, error) {
	at, id := time.Now().Add(24*time.Hour), "ffffffff-ffff-ffff-ffff-ffffffffffff"
	if after != nil {
		at, id = after.At, after.PostID
	}
	rows, err := tx.Query(ctx, `SELECT p.id::text, r.created_at FROM repost r
		JOIN post p ON p.id = r.post_id JOIN designer_profile d ON d.id = p.designer_id JOIN account a ON a.id = d.account_id
		WHERE r.account_id = $2 AND `+visiblePost+` AND ($2::uuid = $1::uuid OR`+discoverable+`) AND (r.created_at, p.id) < ($3, $4::uuid)
		ORDER BY r.created_at DESC, p.id DESC LIMIT $5`, viewerID, accountID, at, id, limit)
	if err != nil {
		return nil, nil, err
	}
	defer rows.Close()
	var out []string
	var times []time.Time
	for rows.Next() {
		var pid string
		var t time.Time
		if err := rows.Scan(&pid, &t); err != nil {
			return nil, nil, err
		}
		out = append(out, pid)
		times = append(times, t)
	}
	return out, times, rows.Err()
}

// ── Blocks ──────────────────────────────────────────────────────────────

// BlockedBy lists the caller's blocked accounts, newest block first.
func BlockedBy(ctx context.Context, tx pgx.Tx, blockerID string, offset, limit int) ([]model.BlockedAccount, error) {
	rows, err := tx.Query(ctx, `SELECT a.id, a.username, a.display_name, a.avatar_url, (d.id IS NOT NULL AND d.kind = 'designer'), coalesce(d.verified, false), b.created_at
		FROM block b JOIN account a ON a.id = b.blocked_id LEFT JOIN designer_profile d ON d.account_id = a.id
		WHERE b.blocker_id = $1 ORDER BY b.created_at DESC, a.id OFFSET $2 LIMIT $3`, blockerID, offset, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.BlockedAccount, error) {
		var b model.BlockedAccount
		a := &b.Account
		return &b, r.Scan(&a.ID, &a.Username, &a.DisplayName, &a.AvatarURL, &a.IsDesigner, &a.Verified, &b.BlockedAt)
	})
}

// ── Age band ────────────────────────────────────────────────────────────

// AgeBandOf reads the stored band, "" until the account answers.
func AgeBandOf(ctx context.Context, tx pgx.Tx, accountID string) (string, error) {
	var band *string
	if err := tx.QueryRow(ctx, `SELECT age_band FROM account WHERE id = $1 FOR UPDATE`, accountID).Scan(&band); err != nil {
		return "", translate(err)
	}
	if band == nil {
		return "", nil
	}
	return *band, nil
}

func SetAgeBand(ctx context.Context, tx pgx.Tx, accountID, band string) error {
	TouchAuth(tx, accountID)
	_, err := tx.Exec(ctx, `UPDATE account SET age_band = $2, age_checked_at = now(), is_private = is_private OR $2 = '13_17' WHERE id = $1`, accountID, band)
	return err
}

// TagPost tags accounts on a post, once each.
func TagPost(ctx context.Context, tx pgx.Tx, postID string, accounts []string) error {
	for _, a := range accounts {
		if _, err := tx.Exec(ctx, `INSERT INTO post_tag (post_id, account_id) VALUES ($1::uuid, $2::uuid) ON CONFLICT DO NOTHING`, postID, a); err != nil {
			return err
		}
	}
	return nil
}

// UntagSelf takes the caller's own tag off a post; true when there was one.
func UntagSelf(ctx context.Context, tx pgx.Tx, postID, account string) (bool, error) {
	tag, err := tx.Exec(ctx, `DELETE FROM post_tag WHERE post_id = $1::uuid AND account_id = $2::uuid`, postID, account)
	return tag.RowsAffected() == 1, err
}

// TaggedIDs lists the posts an account is tagged in that the viewer may see,
// newest tag first, after the cursor.
func TaggedIDs(ctx context.Context, tx pgx.Tx, viewerID, accountID string, after *RepostCursor, limit int) ([]string, []time.Time, error) {
	return taggedIDs(ctx, tx, viewerID, accountID, after, limit, false)
}

// TaggedModelIDs is TaggedIDs for the looks that tag the account as a model.
func TaggedModelIDs(ctx context.Context, tx pgx.Tx, viewerID, accountID string, after *RepostCursor, limit int) ([]string, []time.Time, error) {
	return taggedIDs(ctx, tx, viewerID, accountID, after, limit, true)
}

func taggedIDs(ctx context.Context, tx pgx.Tx, viewerID, accountID string, after *RepostCursor, limit int, modelOnly bool) ([]string, []time.Time, error) {
	at, id := time.Now().Add(24*time.Hour), "ffffffff-ffff-ffff-ffff-ffffffffffff"
	if after != nil {
		at, id = after.At, after.PostID
	}
	rows, err := tx.Query(ctx, `SELECT p.id::text, t.created_at FROM post_tag t
		JOIN post p ON p.id = t.post_id JOIN designer_profile d ON d.id = p.designer_id JOIN account a ON a.id = d.account_id
		WHERE t.account_id = $2 AND ($6 OR t.model) AND `+visiblePost+` AND ($2::uuid = $1::uuid OR`+discoverable+`) AND (t.created_at, p.id) < ($3, $4::uuid)
		ORDER BY t.created_at DESC, p.id DESC LIMIT $5`, viewerID, accountID, at, id, limit, !modelOnly)
	if err != nil {
		return nil, nil, err
	}
	defer rows.Close()
	var out []string
	var times []time.Time
	for rows.Next() {
		var pid string
		var t time.Time
		if err := rows.Scan(&pid, &t); err != nil {
			return nil, nil, err
		}
		out = append(out, pid)
		times = append(times, t)
	}
	return out, times, rows.Err()
}
