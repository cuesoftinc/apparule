package repository

import (
	"context"
	"slices"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/tagging"
)

// category is one Discover chip: the tags that put a post under it, and for
// the audience chips the older tags a poster typed before posts were tagged
// for them (R120). The older tags count only for a post with no audience tag.
type category struct {
	tags   []string
	legacy []string
}

var categories = map[string]category{
	"women": {
		tags:   []string{"women", "unisex"},
		legacy: []string{"bridal", "bridesmaids", "weddingdress", "eveningwear", "evening", "ballgown", "mermaid", "asoebi", "silkslip", "redgown", "dress"},
	},
	"men": {
		tags:   []string{"men", "unisex"},
		legacy: []string{"menswear", "groom", "groomsmen", "weddingmenswear"},
	},
	"ankara":  {tags: []string{"ankara"}},
	"aso_oke": {tags: []string{"aso-oke", "asooke"}},
	"lagos":   {tags: []string{"lagos", "lagosbride"}},
}

// ValidCategory reports whether name is a Discover category.
func ValidCategory(name string) bool {
	_, ok := categories[name]
	return ok
}

// categoryCondition is the SQL a category adds to Explore; arg binds a value
// and answers its placeholder. It reads p.style_tags, which the GIN index
// serves; "" means the category is unknown.
func categoryCondition(name string, arg func(v any) string) string {
	c, ok := categories[name]
	if !ok {
		return ""
	}
	if len(c.legacy) == 0 {
		return `p.style_tags && ` + arg(c.tags) + `::text[]`
	}
	return `(p.style_tags && ` + arg(c.tags) + `::text[] OR (NOT p.style_tags && ` + arg(tagging.Words.Audience) + `::text[] AND p.style_tags && ` + arg(c.legacy) + `::text[]))`
}

// PostTagRow is a post the tagger still has to read.
type PostTagRow struct {
	ID      string
	Caption string
	Keys    []string
}

// MarkTagsRequested records that a post's tagging is queued, once: it is true
// only for the call that set it, for a post that has no audience tag yet.
func MarkTagsRequested(ctx context.Context, tx pgx.Tx, postID string) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE post SET tag_requested_at = now()
		WHERE id = $1 AND tag_requested_at IS NULL AND NOT style_tags && $2::text[]`, postID, tagging.Words.Audience)
	return tag.RowsAffected() == 1, err
}

// PostsToTag lists up to limit published posts that carry no tag at all and
// have not been queued, oldest first: photo posts with a picture, and Reels
// that are ready and have a poster.
func PostsToTag(ctx context.Context, tx pgx.Tx, limit int) ([]PostTagRow, error) {
	rows, err := tx.Query(ctx, `SELECT p.id::text, p.caption,
			CASE WHEN p.kind = 'image'
				THEN (SELECT coalesce(array_agg(object_key ORDER BY position), '{}') FROM (SELECT object_key, position FROM post_media WHERE post_id = p.id AND kind = 'image' ORDER BY position LIMIT 3) m)
				ELSE (SELECT coalesce(array_agg(poster_object_key), '{}') FROM post_media WHERE post_id = p.id AND kind = 'video' AND poster_object_key IS NOT NULL) END
		FROM post p
		WHERE p.kind IN ('image', 'reel') AND p.hidden_at IS NULL AND p.playback_state = 'ready'
			AND p.style_tags = '{}' AND p.tag_requested_at IS NULL
		ORDER BY p.created_at, p.id LIMIT $1`, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*PostTagRow, error) {
		var p PostTagRow
		return &p, r.Scan(&p.ID, &p.Caption, &p.Keys)
	})
}

// CountPostsToTag is how many posts PostsToTag would list in all.
func CountPostsToTag(ctx context.Context, tx pgx.Tx) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM post p
		WHERE p.kind IN ('image', 'reel') AND p.hidden_at IS NULL AND p.playback_state = 'ready'
			AND p.style_tags = '{}' AND p.tag_requested_at IS NULL`).Scan(&n)
	return n, err
}

// MergePostTags adds words to a post's style_tags, after the ones it has, and
// answers the tags it now holds; a post that is gone answers nil.
func MergePostTags(ctx context.Context, tx pgx.Tx, postID string, merge func(existing []string) []string) ([]string, error) {
	var existing []string
	if err := tx.QueryRow(ctx, `SELECT style_tags FROM post WHERE id = $1 FOR UPDATE`, postID).Scan(&existing); err != nil {
		if translate(err) == ErrNotFound {
			return nil, nil
		}
		return nil, err
	}
	merged := merge(slices.Clone(existing))
	if slices.Equal(merged, existing) {
		return merged, nil
	}
	_, err := tx.Exec(ctx, `UPDATE post SET style_tags = $2 WHERE id = $1`, postID, merged)
	return merged, err
}

// PostCaption is a post's caption.
func PostCaption(ctx context.Context, tx pgx.Tx, postID string) (string, error) {
	var caption string
	err := tx.QueryRow(ctx, `SELECT caption FROM post WHERE id = $1`, postID).Scan(&caption)
	return caption, translate(err)
}
