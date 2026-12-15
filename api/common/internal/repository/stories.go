package repository

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// StoryWindow is how many stories an account may post in any rolling 24 hours (D67).
const StoryWindow = 30

// accountRefCols reads an AccountRef for account alias a and its optional
// designer profile alias d.
const accountRefCols = `a.id, a.username, coalesce(d.display_name, a.display_name), a.avatar_url, (d.id IS NOT NULL AND d.kind = 'designer'), coalesce(d.verified, false)`

// storyCols reads a story with its author, media and the viewer's seen flag
// ($1 is the viewer). The look is read apart.
const storyCols = `s.id, ` + accountRefCols + `, s.kind, s.object_key, s.poster_object_key, s.width, s.height, s.duration_ms,
	s.audience, s.text_overlay, s.look_post_id, s.view_count, s.hidden_by_moderation, s.created_at, s.expires_at,
	EXISTS (SELECT 1 FROM story_view v WHERE v.story_id = s.id AND v.viewer_id = $1)`

const storyFrom = ` FROM story_item s JOIN account a ON a.id = s.author_id LEFT JOIN designer_profile d ON d.account_id = a.id`

// StoryRow is a story and the look it tags.
type StoryRow struct {
	model.Story
	AuthorID string
	LookID   *string
}

func scanStories(ctx context.Context, tx pgx.Tx, rows pgx.Rows, viewerID string) ([]StoryRow, error) {
	list, err := collect(rows, func(r pgx.Row) (*StoryRow, error) {
		var s StoryRow
		var hidden bool
		var views int
		a := &s.Author
		err := r.Scan(&s.ID, &a.ID, &a.Username, &a.DisplayName, &a.AvatarURL, &a.IsDesigner, &a.Verified, &s.Kind, &s.Media.Key,
			&s.Media.PosterKey, &s.Media.Width, &s.Media.Height, &s.Media.DurationMS, &s.Audience, &s.TextOverlay, &s.LookID,
			&views, &hidden, &s.CreatedAt, &s.ExpiresAt, &s.Seen)
		if err != nil {
			return nil, err
		}
		s.AuthorID = a.ID
		s.UnderReview = hidden
		if a.ID == viewerID {
			s.ViewCount = &views
		}
		return &s, nil
	})
	if err != nil {
		return nil, err
	}
	for i := range list {
		if list[i].LookID == nil {
			continue
		}
		look, err := storyLook(ctx, tx, viewerID, *list[i].LookID)
		if err != nil {
			return nil, err
		}
		list[i].Look = look
	}
	return list, nil
}

// storyLook reads the tagged look; a look that is hidden, not ready, blocked
// from the viewer or by an account the viewer may not discover (D72) is left
// off the story.
func storyLook(ctx context.Context, tx pgx.Tx, viewerID, postID string) (*model.StoryLook, error) {
	var l model.StoryLook
	var price *int64
	var currency string
	var ref model.AccountRef
	err := tx.QueryRow(ctx, `SELECT p.id, p.caption, p.base_price_cents, coalesce(p.currency, ''), `+accountRefCols+`
		FROM post p JOIN designer_profile d ON d.id = p.designer_id JOIN account a ON a.id = d.account_id
		WHERE p.id = $2 AND p.hidden_at IS NULL AND p.playback_state = 'ready' AND `+replayAccess("$1")+notBlocked+` AND`+discoverable, viewerID, postID).
		Scan(&l.PostID, &l.Caption, &price, &currency, &ref.ID, &ref.Username, &ref.DisplayName, &ref.AvatarURL, &ref.IsDesigner, &ref.Verified)
	if err == pgx.ErrNoRows {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	if price != nil {
		l.Price = &model.MoneyAny{AmountMinor: *price, Currency: currency}
	}
	l.Designer = &ref
	return &l, nil
}

// storyAudience is who may see a story: followers only, or everyone for a
// story whose author is 18 and over; an author who is not (or has no band) is
// followers only whatever the story says (D72). $1 is the viewer.
var storyAudience = storyAudienceFor("$1")

// storyAudienceFor is storyAudience with the viewer read from another placeholder.
func storyAudienceFor(viewer string) string {
	return `((s.audience = 'everyone' AND a.age_band = '18_plus')
		OR EXISTS (SELECT 1 FROM follow f WHERE f.follower_id = ` + viewer + ` AND f.designer_id = d.id))`
}

// storyVisible is the rule every read of someone else's story shares: not
// deleted, not expired, not hidden for review, the author active and not
// blocked either way, and the story's audience (storyAudience). $1 is the
// viewer. The author's own reads skip it.
var storyVisible = `s.deleted_at IS NULL AND s.expires_at > now() AND NOT s.hidden_by_moderation AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE
	AND NOT app_blocked($1, a.id) AND ` + storyAudience

// StoryAudienceOpen reports that the story's audience includes the viewer,
// whatever else is the matter with the story: the rule a reply and a report
// share with every read.
func StoryAudienceOpen(ctx context.Context, tx pgx.Tx, viewerID, id string) (bool, error) {
	var open bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1`+storyFrom+` WHERE s.id::text = $2 AND `+storyAudience+`)`, viewerID, id).Scan(&open)
	return open, err
}

// StoriesOf reads one account's stories oldest first for a viewer: an
// author sees their own live stories (including one under review); anyone
// else sees what storyVisible lets through.
func StoriesOf(ctx context.Context, tx pgx.Tx, viewerID, authorID string) ([]StoryRow, error) {
	rows, err := tx.Query(ctx, `SELECT `+storyCols+storyFrom+` WHERE s.author_id = $2 AND (
			(a.id = $1 AND s.deleted_at IS NULL AND s.expires_at > now()) OR (a.id <> $1 AND `+storyVisible+`))
		ORDER BY s.created_at, s.id`, viewerID, authorID)
	if err != nil {
		return nil, err
	}
	return scanStories(ctx, tx, rows, viewerID)
}

// GetStoryFor reads one story as its viewer sees it, or ErrNotFound.
func GetStoryFor(ctx context.Context, tx pgx.Tx, viewerID, id string) (*StoryRow, error) {
	rows, err := tx.Query(ctx, `SELECT `+storyCols+storyFrom+` WHERE s.id::text = $2 AND (
			(a.id = $1 AND s.deleted_at IS NULL AND s.expires_at > now()) OR (a.id <> $1 AND `+storyVisible+`))`, viewerID, id)
	if err != nil {
		return nil, err
	}
	list, err := scanStories(ctx, tx, rows, viewerID)
	if err != nil {
		return nil, err
	}
	if len(list) == 0 {
		return nil, ErrNotFound
	}
	return &list[0], nil
}

// StoryHead is the bare story a reply, a delete or a view check starts from.
type StoryHead struct {
	ID         string
	AuthorID   string
	DesignerID *string
	Audience   string
	Expired    bool
	Deleted    bool
	Hidden     bool
	Suspended  bool
}

func GetStoryHead(ctx context.Context, tx pgx.Tx, id string) (*StoryHead, error) {
	var h StoryHead
	err := tx.QueryRow(ctx, `SELECT s.id, s.author_id, d.id, s.audience, s.expires_at <= now(), s.deleted_at IS NOT NULL,
			s.hidden_by_moderation, (a.suspended_at IS NOT NULL OR a.parent_held IS TRUE)
		FROM story_item s JOIN account a ON a.id = s.author_id LEFT JOIN designer_profile d ON d.account_id = a.id
		WHERE s.id::text = $1`, id).Scan(&h.ID, &h.AuthorID, &h.DesignerID, &h.Audience, &h.Expired, &h.Deleted, &h.Hidden, &h.Suspended)
	return &h, translate(err)
}

// StoryTray lists the accounts a viewer follows that have a visible story
// (own entry first, then unseen, then newest). The caller has no stories of
// an account it does not follow here: an `everyone` story of a stranger
// shows on that profile only.
func StoryTray(ctx context.Context, tx pgx.Tx, viewerID string, offset, limit int) ([]model.StoryTrayItem, error) {
	rows, err := tx.Query(ctx, `SELECT `+accountRefCols+`, g.latest_at, g.unseen AND a.id <> $1, a.id = $1,
			EXISTS (SELECT 1 FROM live_stream ls WHERE ls.host_id = d.id AND ls.status = 'live')
		FROM (
			SELECT s.author_id, max(s.created_at) AS latest_at,
				bool_or(NOT EXISTS (SELECT 1 FROM story_view v WHERE v.story_id = s.id AND v.viewer_id = $1)) AS unseen
			FROM story_item s JOIN account a ON a.id = s.author_id LEFT JOIN designer_profile d ON d.account_id = a.id
			WHERE s.deleted_at IS NULL AND s.expires_at > now() AND (
				(a.id = $1) OR (`+storyVisible+` AND EXISTS (SELECT 1 FROM follow f WHERE f.follower_id = $1 AND f.designer_id = d.id)))
			GROUP BY s.author_id) g
		JOIN account a ON a.id = g.author_id LEFT JOIN designer_profile d ON d.account_id = a.id
		ORDER BY (a.id = $1) DESC, (g.unseen AND a.id <> $1) DESC, g.latest_at DESC, a.id OFFSET $2 LIMIT $3`, viewerID, offset, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.StoryTrayItem, error) {
		var t model.StoryTrayItem
		a := &t.Account
		err := r.Scan(&a.ID, &a.Username, &a.DisplayName, &a.AvatarURL, &a.IsDesigner, &a.Verified, &t.LatestAt, &t.Unseen, &t.Own, &t.HasLive)
		return &t, err
	})
}

// NewStory is a story ready to insert; the media already sits under media/stories/.
type NewStory struct {
	ID         string
	AuthorID   string
	MediaID    string
	Key        string
	PosterKey  *string
	Kind       string
	Width      int
	Height     int
	DurationMS *int
	Audience   string
	Text       *string
	LookID     *string
}

// LockStoryCap serializes an author's story posts for the cap check.
func LockStoryCap(ctx context.Context, tx pgx.Tx, authorID string) error {
	_, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended('story_cap:' || $1, 0))`, authorID)
	return err
}

// StoriesInWindow counts the author's stories posted in the last 24 hours
// (deleted ones included, so removing one does not make room) and returns
// when the oldest of them leaves the window.
func StoriesInWindow(ctx context.Context, tx pgx.Tx, authorID string) (n int, oldest *time.Time, err error) {
	err = tx.QueryRow(ctx, `SELECT count(*), min(created_at) FROM story_item
		WHERE author_id = $1 AND created_at > now() - interval '24 hours'`, authorID).Scan(&n, &oldest)
	return n, oldest, err
}

func InsertStory(ctx context.Context, tx pgx.Tx, s NewStory) error {
	_, err := tx.Exec(ctx, `INSERT INTO story_item (id, author_id, media_id, object_key, poster_object_key, kind, width, height,
			duration_ms, audience, text_overlay, look_post_id, expires_at)
		VALUES ($1, $2, nullif($3, '')::uuid, $4, $5, $6, $7, $8, $9, $10, $11, $12, now() + interval '24 hours')`,
		s.ID, s.AuthorID, s.MediaID, s.Key, s.PosterKey, s.Kind, s.Width, s.Height, s.DurationMS, s.Audience, s.Text, s.LookID)
	return err
}

// ConfirmStoryMedia marks the media row used and points it at its final
// key; false when it was already used.
func ConfirmStoryMedia(ctx context.Context, tx pgx.Tx, id, key string) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE media SET object_key = $2, stage = 'confirmed' WHERE id = $1 AND stage = 'tmp'`, id, key)
	return tag.RowsAffected() > 0, err
}

// DeleteStory removes a story at once; its object goes with the purge.
func DeleteStory(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `UPDATE story_item SET deleted_at = now() WHERE id = $1 AND deleted_at IS NULL`, id)
	return err
}

// MarkStoriesSeen records views of stories the viewer may see and counts a
// first view for the author. Own stories, unknown ids and stories the viewer
// cannot see change nothing.
func MarkStoriesSeen(ctx context.Context, tx pgx.Tx, viewerID string, ids []string) error {
	rows, err := tx.Query(ctx, `SELECT s.id::text FROM story_item s JOIN account a ON a.id = s.author_id
		LEFT JOIN designer_profile d ON d.account_id = a.id
		WHERE s.id::text = ANY($2) AND a.id <> $1 AND `+storyVisible, viewerID, ids)
	if err != nil {
		return err
	}
	visible, err := collect(rows, func(r pgx.Row) (*string, error) {
		var s string
		return &s, r.Scan(&s)
	})
	if err != nil {
		return err
	}
	for _, id := range visible {
		tag, err := tx.Exec(ctx, `INSERT INTO story_view (story_id, viewer_id) VALUES ($1, $2) ON CONFLICT DO NOTHING`, id, viewerID)
		if err != nil {
			return err
		}
		if tag.RowsAffected() == 0 {
			continue
		}
		if _, err := tx.Exec(ctx, `UPDATE story_item SET view_count = view_count + 1 WHERE id = $1`, id); err != nil {
			return err
		}
	}
	return nil
}

// StoryViewers lists who saw a story, newest first, with the quick reaction
// and whether they replied (read from the story-reply messages the author
// received). Viewers blocked either way or suspended are left out.
func StoryViewers(ctx context.Context, tx pgx.Tx, authorID, storyID string, offset, limit int) ([]model.StoryViewer, error) {
	rows, err := tx.Query(ctx, `SELECT `+accountRefCols+`, v.viewed_at,
			(SELECT m.reaction FROM message m WHERE m.kind = 'story_reply' AND m.sender_id = v.viewer_id
				AND m.shared_ref->>'id' = v.story_id::text AND m.reaction IS NOT NULL AND m.deleted_at IS NULL
				ORDER BY m.created_at DESC LIMIT 1),
			EXISTS (SELECT 1 FROM message m WHERE m.kind = 'story_reply' AND m.sender_id = v.viewer_id
				AND m.shared_ref->>'id' = v.story_id::text AND m.body IS NOT NULL AND m.deleted_at IS NULL)
		FROM story_view v JOIN account a ON a.id = v.viewer_id LEFT JOIN designer_profile d ON d.account_id = a.id
		WHERE v.story_id = $2 AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND NOT app_blocked($1, a.id)
		ORDER BY v.viewed_at DESC, a.id OFFSET $3 LIMIT $4`, authorID, storyID, offset, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.StoryViewer, error) {
		var v model.StoryViewer
		a := &v.Account
		err := r.Scan(&a.ID, &a.Username, &a.DisplayName, &a.AvatarURL, &a.IsDesigner, &a.Verified, &v.ViewedAt, &v.Reaction, &v.Replied)
		return &v, err
	})
}

// PurgeStories deletes stories removed by their author and those past their
// expiry by an hour; it returns the object keys to delete from storage.
func PurgeStories(ctx context.Context, tx pgx.Tx, limit int) ([]string, error) {
	rows, err := tx.Query(ctx, `DELETE FROM story_item WHERE id IN (
			SELECT id FROM story_item WHERE deleted_at IS NOT NULL OR expires_at < now() - interval '1 hour'
			ORDER BY expires_at LIMIT $1)
		RETURNING object_key, poster_object_key`, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var keys []string
	for rows.Next() {
		var key string
		var poster *string
		if err := rows.Scan(&key, &poster); err != nil {
			return nil, err
		}
		keys = append(keys, key)
		if poster != nil {
			keys = append(keys, *poster)
		}
	}
	return keys, rows.Err()
}
