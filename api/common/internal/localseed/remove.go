package localseed

import (
	"context"
	"fmt"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

// Removed counts what a removal deleted, and what it found of real accounts
// on the seed's content (their likes, follows, saves, reposts and RSVPs go with
// the content they were on).
type Removed struct {
	Accounts, Designers, Posts, Orders, Events, FashionWeeks, Conversations int
	Objects                                                                 int
	RealLikes, RealFollows, RealSaves, RealReposts, RealRsvps               int
}

// RemoveOptions: DryRun counts and checks without deleting anything.
// ReviewEmail is REVIEW_SIGNIN_EMAIL, normalized: the store review account goes
// only when it is marked and holds that address (or the seed's own domain).
type RemoveOptions struct {
	DryRun      bool
	ReviewEmail string
	Logf        func(format string, args ...any)
}

// Remove deletes exactly the accounts marked seed_set (and, for the seed's own
// domain, only those) and the store review account (marked, and at
// ReviewEmail or on the seed's domain), with their content, orders, events,
// fashion weeks and media. It is idempotent: a second run finds nothing. It
// refuses, deleting nothing, when a real account has an order, a conversation
// or a comment that involves the seed, because those cannot go without taking
// real data with them.
func Remove(ctx context.Context, db *repository.DB, store storage.Store, o RemoveOptions) (*Removed, error) {
	if o.Logf == nil {
		o.Logf = func(string, ...any) {}
	}
	r := &run{ctx: ctx, prefix: store.Prefix(), o: Options{Sandbox: true}}
	out := &Removed{}
	var keys []string
	err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		// The store review account is the seed's too (review.go): it goes with it,
		// but only at the address it was made for, never on the mark alone.
		accounts, err := textColumn(r, tx, `SELECT id::text FROM account WHERE (seed_set = $1 AND lower(email) LIKE '%@' || $2)
			OR (review_account AND (lower(email) = $3 OR lower(email) LIKE '%@' || $2))`, SeedSet, EmailDomain, o.ReviewEmail)
		if err != nil {
			return err
		}
		// The review account's objects go with it, or once no review account is left.
		var withReview bool
		if err := tx.QueryRow(ctx, `SELECT NOT EXISTS (SELECT 1 FROM account WHERE review_account AND NOT (id::text = ANY($1)))`, accounts).Scan(&withReview); err != nil {
			return err
		}
		if len(accounts) > 0 {
			if keys, err = r.removeAccounts(tx, accounts, out, o.DryRun); err != nil {
				return err
			}
		}
		keys = append(keys, r.seedObjectKeys(withReview)...)
		return nil
	})
	if err != nil {
		return nil, err
	}
	// A Reel's ladder has as many segments as its clip, so its objects are listed.
	if spec, err := Load(); err == nil {
		for _, v := range spec.Reels {
			objects, err := store.List(ctx, fmt.Sprintf("%s/media/video/%s/", r.prefix, reelPostID(v.Key)))
			if err != nil {
				return nil, fmt.Errorf("list the %s ladder: %w", v.Key, err)
			}
			for _, obj := range objects {
				keys = append(keys, obj.Key)
			}
		}
	}
	// A seeded garment's key carries its glb's hash (garmentKey), so its post's folder is listed.
	garments, err := r.seedGarmentObjects(store)
	if err != nil {
		return nil, err
	}
	keys = append(keys, garments...)
	if o.DryRun {
		out.Objects = len(dedupe(keys))
		return out, nil
	}
	for _, k := range dedupe(keys) {
		if !strings.HasPrefix(k, store.Prefix()+"/media/") {
			continue
		}
		if err := store.Delete(ctx, k); err != nil {
			return nil, fmt.Errorf("delete %s: %w", k, err)
		}
		out.Objects++
	}
	return out, nil
}

// seedGarmentObjects are the objects in the garment folder of every seedable post, whichever glb a load
// put there.
func (r *run) seedGarmentObjects(store storage.Store) ([]string, error) {
	spec, err := Load()
	if err != nil {
		return nil, nil
	}
	var keys []string
	for _, p := range spec.Posts {
		if !p.Seedable() {
			continue
		}
		objects, err := store.List(r.ctx, r.garmentDir(seedID("post", p.Key)))
		if err != nil {
			return nil, fmt.Errorf("list seed garments of %s: %w", p.Key, err)
		}
		for _, o := range objects {
			keys = append(keys, o.Key)
		}
	}
	return keys, nil
}

func dedupe(in []string) []string {
	seen := map[string]bool{}
	out := make([]string, 0, len(in))
	for _, k := range in {
		if !seen[k] {
			seen[k] = true
			out = append(out, k)
		}
	}
	return out
}

func (r *run) removeAccounts(tx pgx.Tx, accounts []string, out *Removed, dry bool) ([]string, error) {
	designers, err := textColumn(r, tx, `SELECT id::text FROM designer_profile WHERE account_id::text = ANY($1)`, accounts)
	if err != nil {
		return nil, err
	}
	posts, err := textColumn(r, tx, `SELECT id::text FROM post WHERE designer_id::text = ANY($1)`, designers)
	if err != nil {
		return nil, err
	}
	// What a real account has on the seed stops the removal.
	for _, c := range []struct {
		what, sql string
		args      []any
	}{
		{"orders", `SELECT count(*) FROM request WHERE (customer_account_id::text = ANY($1)) <> (designer_account_id::text = ANY($1))`, []any{accounts}},
		{"conversations", `SELECT count(DISTINCT m.conversation_id) FROM conversation_member m WHERE m.account_id::text = ANY($1)
			AND EXISTS (SELECT 1 FROM conversation_member o WHERE o.conversation_id = m.conversation_id AND NOT (o.account_id::text = ANY($1)))`, []any{accounts}},
		{"comments", `SELECT count(*) FROM comment c WHERE c.post_id::text = ANY($2) AND NOT (c.author_id::text = ANY($1))`, []any{accounts, posts}},
		{"reports", `SELECT count(*) FROM report WHERE NOT (reporter_id::text = ANY($1))
			AND ((subject_kind = 'account' AND subject_id = ANY($1)) OR (subject_kind = 'post' AND subject_id = ANY($2)))`, []any{accounts, posts}},
	} {
		var n int
		if err := tx.QueryRow(r.ctx, c.sql, c.args...).Scan(&n); err != nil {
			return nil, fmt.Errorf("check %s: %w", c.what, err)
		}
		if n > 0 {
			return nil, fmt.Errorf("%d %s of real accounts involve the seed: they cannot be removed with it, so nothing was deleted", n, c.what)
		}
	}
	for _, c := range []struct {
		sql  string
		args []any
		dst  *int
	}{
		{`SELECT count(*) FROM post_like WHERE post_id::text = ANY($2) AND NOT (account_id::text = ANY($1))`, []any{accounts, posts}, &out.RealLikes},
		{`SELECT count(*) FROM follow WHERE designer_id::text = ANY($2) AND NOT (follower_id::text = ANY($1))`, []any{accounts, designers}, &out.RealFollows},
		{`SELECT count(*) FROM post_save WHERE post_id::text = ANY($2) AND NOT (account_id::text = ANY($1))`, []any{accounts, posts}, &out.RealSaves},
		{`SELECT count(*) FROM repost WHERE post_id::text = ANY($2) AND NOT (account_id::text = ANY($1))`, []any{accounts, posts}, &out.RealReposts},
		{`SELECT count(*) FROM event_rsvp s WHERE NOT (s.account_id::text = ANY($1)) AND s.event_id IN
			(SELECT id FROM event WHERE created_by::text = ANY($1) OR host_id::text = ANY($2))`, []any{accounts, designers}, &out.RealRsvps},
	} {
		if err := tx.QueryRow(r.ctx, c.sql, c.args...).Scan(c.dst); err != nil {
			return nil, err
		}
	}
	orders, err := textColumn(r, tx, `SELECT id::text FROM request WHERE customer_account_id::text = ANY($1) OR designer_account_id::text = ANY($1)`, accounts)
	if err != nil {
		return nil, err
	}
	var ledger int
	if err := tx.QueryRow(r.ctx, `SELECT (SELECT count(*) FROM ledger_entry WHERE request_id::text = ANY($1))
		+ (SELECT count(*) FROM payment_outcome WHERE request_id::text = ANY($1))`, orders).Scan(&ledger); err != nil {
		return nil, err
	}
	if ledger > 0 {
		return nil, fmt.Errorf("%d ledger or outcome rows belong to seed orders: the ledger is append-only, so they cannot be removed", ledger)
	}
	events, err := textColumn(r, tx, `SELECT id::text FROM event WHERE created_by::text = ANY($1) OR host_id::text = ANY($2)`, accounts, designers)
	if err != nil {
		return nil, err
	}
	weeks, err := textColumn(r, tx, `SELECT id::text FROM fashion_week WHERE created_by::text = ANY($1)`, accounts)
	if err != nil {
		return nil, err
	}
	conversations, err := textColumn(r, tx, `SELECT DISTINCT conversation_id::text FROM conversation_member WHERE account_id::text = ANY($1)`, accounts)
	if err != nil {
		return nil, err
	}
	var keys []string
	for _, q := range []string{
		`SELECT object_key FROM post_media WHERE post_id::text = ANY($1)`,
		`SELECT object_key FROM media WHERE account_id::text = ANY($1)`,
		`SELECT object_key FROM story_item WHERE author_id::text = ANY($1)`,
		`SELECT poster_object_key FROM story_item WHERE author_id::text = ANY($1) AND poster_object_key IS NOT NULL`,
		`SELECT cover_object_key FROM fashion_week WHERE created_by::text = ANY($1) AND cover_object_key IS NOT NULL`,
	} {
		arg := accounts
		if strings.Contains(q, "post_media") {
			arg = posts
		}
		got, err := textColumn(r, tx, q, arg)
		if err != nil {
			return nil, err
		}
		keys = append(keys, got...)
	}
	workspaces, err := textColumn(r, tx, `SELECT workspace_id::text FROM workspace_member WHERE account_id::text = ANY($1)`, accounts)
	if err != nil {
		return nil, err
	}
	out.Accounts, out.Designers, out.Posts, out.Orders = len(accounts), len(designers), len(posts), len(orders)
	out.Events, out.FashionWeeks, out.Conversations = len(events), len(weeks), len(conversations)
	if dry {
		return keys, nil
	}
	for _, step := range []struct {
		sql string
		arg []string
	}{
		{`DELETE FROM notification WHERE payload_ref = ANY($1)`, orders},
		{`DELETE FROM payment_attempt WHERE request_id::text = ANY($1)`, orders},
		{`DELETE FROM payment WHERE request_id::text = ANY($1)`, orders},
		{`DELETE FROM payout WHERE request_id::text = ANY($1)`, orders},
		{`DELETE FROM request WHERE id::text = ANY($1)`, orders},
		{`DELETE FROM conversation WHERE id::text = ANY($1)`, conversations},
		{`DELETE FROM event WHERE id::text = ANY($1)`, events},
		{`DELETE FROM fashion_week WHERE id::text = ANY($1)`, weeks},
		{`DELETE FROM account WHERE id::text = ANY($1)`, accounts},
		{`DELETE FROM workspace w WHERE w.id::text = ANY($1) AND NOT EXISTS (SELECT 1 FROM workspace_member m WHERE m.workspace_id = w.id)`, workspaces},
	} {
		if _, err := tx.Exec(r.ctx, step.sql, step.arg); err != nil {
			return nil, fmt.Errorf("remove: %w", err)
		}
	}
	return keys, nil
}

// seedObjectKeys are the objects a load writes whatever the database says: so
// a removal that stopped after the commit still finds them. Every key is under
// <prefix>/media/. The review account's are left while it stays.
func (r *run) seedObjectKeys(withReview bool) []string {
	spec, err := Load()
	if err != nil {
		return nil
	}
	var keys []string
	for _, p := range spec.Posts {
		if p.Seedable() {
			keys = append(keys, fmt.Sprintf("%s/media/%s/0.jpg", r.prefix, seedID("post", p.Key)))
		}
	}
	if withReview {
		for _, l := range reviewLooks {
			keys = append(keys, fmt.Sprintf("%s/media/%s/0.jpg", r.prefix, seedID("post", l.Key)))
		}
		for pose := range reviewCapturePhotos {
			keys = append(keys, r.reviewCaptureObject(pose))
		}
	}
	keys = append(keys, r.avatarKey(walker.Username))
	for _, a := range spec.Accounts {
		keys = append(keys, r.avatarKey(a.Username))
	}
	for _, plan := range storyPlan {
		for i := 0; i < plan.items; i++ {
			id := storyID(plan.author, i)
			keys = append(keys, fmt.Sprintf("%s/media/stories/%s.jpg", r.prefix, id))
		}
	}
	for i := 0; i < 8; i++ {
		keys = append(keys, fmt.Sprintf("%s/media/stories/%s.jpg", r.prefix, storyID(walker.Username, i)))
	}
	for _, s := range coverSlots {
		keys = append(keys, r.coverKey(s.name))
	}
	return append(keys, r.prefix+"/media/seed/README.txt")
}
