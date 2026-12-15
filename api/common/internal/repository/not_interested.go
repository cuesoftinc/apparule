package repository

import (
	"context"

	"github.com/jackc/pgx/v5"
)

// notInterestedHides is true for a post the viewer ($1) said Not interested in; p is the post.
const notInterestedHides = `EXISTS (SELECT 1 FROM post_not_interested ni WHERE ni.account_id = $1 AND ni.post_id = p.id)`

// notInterestedWeight is how strongly the viewer's recent Not interested taps
// speak against post p: each tap counts 1 for the same designer plus 0.75 for the
// share of its style tags p carries, halving every 14 days and gone after 60,
// so a tap lowers a designer and a style for a while and never for good.
const notInterestedWeight = `(SELECT coalesce(sum(
		power(0.5, extract(epoch FROM now() - ni.created_at) / 86400.0 / 14.0)
		* (CASE WHEN ni.designer_id = p.designer_id THEN 1.0 ELSE 0.0 END
			+ 0.75 * (SELECT count(*) FROM unnest(ni.style_tags) t WHERE t = ANY(p.style_tags))::float8 / greatest(cardinality(ni.style_tags), 1))
	), 0) FROM post_not_interested ni WHERE ni.account_id = $1 AND ni.created_at > now() - interval '60 days')`

// SetNotInterested records, or on false takes back, the viewer's Not interested
// in a post. Repeating either is a no-op, and a repeat keeps the first tap's time.
func SetNotInterested(ctx context.Context, tx pgx.Tx, accountID, postID string, on bool) error {
	if on {
		_, err := tx.Exec(ctx, `INSERT INTO post_not_interested (account_id, post_id, designer_id, style_tags)
			SELECT $1, p.id, p.designer_id, p.style_tags FROM post p WHERE p.id = $2 ON CONFLICT DO NOTHING`, accountID, postID)
		return err
	}
	_, err := tx.Exec(ctx, `DELETE FROM post_not_interested WHERE account_id = $1 AND post_id = $2`, accountID, postID)
	return err
}

// WithoutNotInterested keeps the ids the viewer has not said Not interested in, in order.
func WithoutNotInterested(ctx context.Context, tx pgx.Tx, viewerID string, list []string) ([]string, error) {
	if len(list) == 0 {
		return list, nil
	}
	hidden, err := ids(ctx, tx, notInterestedInSQL, viewerID, list)
	if err != nil || len(hidden) == 0 {
		return list, err
	}
	return without(list, hidden), nil
}

// notInterestedInSQL is which of the posts in $2 viewer $1 said Not interested in.
const notInterestedInSQL = `SELECT post_id::text FROM post_not_interested WHERE account_id = $1 AND post_id::text = ANY($2)`

// without keeps list's ids not in hidden, in order.
func without(list, hidden []string) []string {
	if len(hidden) == 0 {
		return list
	}
	gone := make(map[string]bool, len(hidden))
	for _, id := range hidden {
		gone[id] = true
	}
	out := make([]string, 0, len(list))
	for _, id := range list {
		if !gone[id] {
			out = append(out, id)
		}
	}
	return out
}
