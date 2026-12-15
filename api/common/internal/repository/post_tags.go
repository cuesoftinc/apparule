package repository

import (
	"context"
	"slices"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/tagging"
)

// category is one Discover chip: the tags that put a post under it, and for
// the audience chips the older tags a poster typed before posts were tagged
// for them (R120). The older tags count only for a post with no audience tag.
// A city chip also names its city: a post whose designer's profile city is
// that city is under it too, whatever its tags say.
type category struct {
	tags   []string
	legacy []string
	city   string // lower case; the designer's profile city, an adult's only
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
	"lagos":   {tags: []string{"lagos", "lagosbride"}, city: "lagos"},
}

// ValidCategory reports whether name is a Discover category.
func ValidCategory(name string) bool {
	_, ok := categories[name]
	return ok
}

// categoryCondition is the SQL a category adds to Explore; arg binds a value
// and answers its placeholder. It reads p.style_tags, which the GIN index
// serves, and for a city chip the designers in that city, which
// account_profile_city serves; "" means the category is unknown.
func categoryCondition(name string, arg func(v any) string) string {
	c, ok := categories[name]
	if !ok {
		return ""
	}
	if c.city != "" {
		// Only an account aged 18 and over has a city to match (the publicCity rule).
		return `(p.style_tags && ` + arg(c.tags) + `::text[] OR p.designer_id IN (SELECT dc.id FROM designer_profile dc JOIN account ac ON ac.id = dc.account_id
			WHERE ac.age_band = '18_plus' AND lower(ac.profile_location->>'city') = ` + arg(c.city) + `::text))`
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

// untaggedPost is a published post with no audience tag whose tagging was
// never queued: one with no tags at all and one whose poster typed only other
// words (Discover's Women and Men chips read the audience tag).
const untaggedPost = `p.kind IN ('image', 'reel') AND p.hidden_at IS NULL AND p.playback_state = 'ready'
			AND NOT p.style_tags && $1::text[] AND p.tag_requested_at IS NULL`

// PostsToTag lists up to limit published posts that have no audience tag and
// have not been queued, oldest first: photo posts with a picture, and Reels
// that are ready and have a poster.
func PostsToTag(ctx context.Context, tx pgx.Tx, limit int) ([]PostTagRow, error) {
	rows, err := tx.Query(ctx, `SELECT p.id::text, p.caption,
			CASE WHEN p.kind = 'image'
				THEN (SELECT coalesce(array_agg(object_key ORDER BY position), '{}') FROM (SELECT object_key, position FROM post_media WHERE post_id = p.id AND kind = 'image' ORDER BY position LIMIT 3) m)
				ELSE (SELECT coalesce(array_agg(poster_object_key), '{}') FROM post_media WHERE post_id = p.id AND kind = 'video' AND poster_object_key IS NOT NULL) END
		FROM post p
		WHERE `+untaggedPost+`
		ORDER BY p.created_at, p.id LIMIT $2`, tagging.Words.Audience, limit)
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
	err := tx.QueryRow(ctx, `SELECT count(*) FROM post p WHERE `+untaggedPost, tagging.Words.Audience).Scan(&n)
	return n, err
}

// RequeuePostTags clears the queued mark of every published post that still
// has no audience tag although its tagging was queued before olderThan ago
// (the model could not say, its pictures could not be read, or it kept
// failing), so PostsToTag lists it again; it answers how many.
func RequeuePostTags(ctx context.Context, tx pgx.Tx, olderThan time.Duration) (int64, error) {
	tag, err := tx.Exec(ctx, `UPDATE post p SET tag_requested_at = NULL
		WHERE p.kind IN ('image', 'reel') AND p.hidden_at IS NULL AND p.playback_state = 'ready'
			AND NOT p.style_tags && $1::text[] AND p.tag_requested_at < now() - make_interval(secs => $2)`,
		tagging.Words.Audience, olderThan.Seconds())
	return tag.RowsAffected(), err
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
