package repository

import (
	"context"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
)

// AnonymousViewer is the viewer id of a reader who is not signed in. It names
// no account, so every viewer-specific read (liked, saved, reposted, blocks)
// comes back empty.
const AnonymousViewer = "00000000-0000-0000-0000-000000000000"

// publicAuthor is what a designer's account must be for anyone to read its
// posts without signing in: active, not on its way out, not private. a is the
// account of the post's designer.
const publicAuthor = `a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND a.deletion_state = 'active' AND NOT a.is_private`

// PublicPostKind is the kind of a post anyone may read without signing in
// (the one rule: ready, not hidden by moderation, a public author), or
// ErrNotFound; a deleted post is gone.
func PublicPostKind(ctx context.Context, tx pgx.Tx, id string) (string, error) {
	var kind string
	err := tx.QueryRow(ctx, `SELECT p.kind FROM post p
		JOIN designer_profile d ON d.id = p.designer_id JOIN account a ON a.id = d.account_id
		WHERE p.id::text = $1 AND `+readableFor("NULL::uuid")+` AND `+publicAuthor+publicReplayGate, id).Scan(&kind)
	return kind, translate(err)
}

// PublicAccountOpen reports whether the account is one anyone may read
// without signing in: active, not on its way out, not private.
func PublicAccountOpen(ctx context.Context, tx pgx.Tx, accountID string) (bool, error) {
	var open bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM account a WHERE a.id = $1 AND `+publicAuthor+`)`, accountID).Scan(&open)
	return open, err
}

// indexable is publicAuthor for the sitemap, for the account aliased as the given name: also an adult, since a
// minor's pages are never offered to a crawler. One predicate for every list of PublicIndex.
func indexable(alias string) string {
	return strings.ReplaceAll(publicAuthor, "a.", alias+".") + ` AND ` + alias + `.age_band = '18_plus'`
}

// IndexEntry is one public address in the sitemap index: an id (a post's or an event's) or a username, and when it last changed.
type IndexEntry struct {
	Key  string    `json:"key"`
	Kind string    `json:"kind,omitempty"`
	At   time.Time `json:"at"`
}

// PublicIndexLimit caps each list of the sitemap index; a sitemap file holds 50,000 addresses.
const PublicIndexLimit = 5000

// PublicIndex lists what anyone may read without signing in, newest first: the profiles of designers whose account is
// open, the looks and Reels on the same terms as PublicPostKind, and the published events a visitor can open. It
// names addresses only, so a crawler's sitemap is one read, not one per item.
func PublicIndex(ctx context.Context, tx pgx.Tx) (profiles, posts, events []IndexEntry, err error) {
	read := func(query string, kinds bool) ([]IndexEntry, error) {
		rows, err := tx.Query(ctx, query, PublicIndexLimit)
		if err != nil {
			return nil, err
		}
		defer rows.Close()
		out := []IndexEntry{}
		for rows.Next() {
			var e IndexEntry
			if kinds {
				err = rows.Scan(&e.Key, &e.Kind, &e.At)
			} else {
				err = rows.Scan(&e.Key, &e.At)
			}
			if err != nil {
				return nil, err
			}
			out = append(out, e)
		}
		return out, rows.Err()
	}
	if profiles, err = read(`SELECT a.username, COALESCE(max(p.created_at), d.created_at) AS at
		FROM designer_profile d JOIN account a ON a.id = d.account_id
		LEFT JOIN post p ON p.designer_id = d.id AND p.hidden_at IS NULL
		WHERE d.kind = 'designer' AND `+indexable("a")+`
		GROUP BY a.username, d.created_at ORDER BY at DESC LIMIT $1`, false); err != nil {
		return nil, nil, nil, err
	}
	if posts, err = read(`SELECT p.id::text, p.kind, p.created_at FROM post p
		JOIN designer_profile d ON d.id = p.designer_id JOIN account a ON a.id = d.account_id
		WHERE `+readableFor("NULL::uuid")+` AND `+indexable("a")+publicReplayGate+`
		ORDER BY p.created_at DESC LIMIT $1`, true); err != nil {
		return nil, nil, nil, err
	}
	// The host is the designer's account or, for an organiser's event, the organiser's (eventHostJoin).
	if events, err = read(`SELECT e.id::text, e.updated_at FROM event e`+eventHostJoin+`
		WHERE e.status = 'published' AND NOT e.hidden_by_moderation AND e.ends_at > now() - interval '30 days'
		AND (ha.id IS NULL OR (`+indexable("ha")+`))
		ORDER BY e.starts_at DESC LIMIT $1`, false); err != nil {
		return nil, nil, nil, err
	}
	return profiles, posts, events, nil
}
