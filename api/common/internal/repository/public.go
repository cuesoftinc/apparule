package repository

import (
	"context"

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
