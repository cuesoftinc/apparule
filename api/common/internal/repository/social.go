package repository

import (
	"context"
	"encoding/json"
	"errors"
	"strconv"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// MediaURL turns a stored object key into a URL clients can load. A nil
// MediaURL leaves the key in PostMedia.URL for the caller to sign once the
// transaction has closed.
type MediaURL func(key string) string

// ── Designers ───────────────────────────────────────────────────────────

type DesignerRow struct {
	model.DesignerProfile
	PayoutAttemptID *string
	// The Stripe Connect account, once one is opened.
	StripeAccountID *string
	StripeState     string
	StripeDue       []string
}

// designerCols reads a designer profile with its account, and derives the
// social counts from the graph at read time (pages.md B6).
const designerCols = `d.id, d.account_id, a.username, d.display_name, d.bio, a.avatar_url, d.verified,
	d.kyc_state, d.kyc_reason, d.recipient_code, d.bank_code, d.bank_name, d.account_last4, d.account_name,
	d.payout_attempt_id, d.payout_attempt_bank_code, d.payout_attempt_bank_name, d.payout_attempt_last4, d.payout_attempt_reason,
	d.stripe_account_id, d.stripe_state, d.stripe_due, a.profile_location,
	(SELECT count(*) FROM follow f WHERE f.designer_id = d.id),
	(SELECT count(*) FROM follow f WHERE f.follower_id = d.account_id),
	(SELECT count(*) FROM post p WHERE p.designer_id = d.id AND p.hidden_at IS NULL AND p.playback_state = 'ready' AND p.kind = 'image')`

func scanDesigner(r pgx.Row) (*DesignerRow, error) {
	var d DesignerRow
	var location []byte
	pa := &d.PayoutAccount
	var attempt model.PayoutAttempt
	err := r.Scan(&d.ID, &d.AccountID, &d.Username, &d.DisplayName, &d.Bio, &d.AvatarURL, &d.Verified,
		&pa.KYCState, &pa.Reason, &pa.ProviderRef, &pa.BankCode, &pa.BankName, &pa.AccountLast4, &pa.AccountName,
		&d.PayoutAttemptID, &attempt.BankCode, &attempt.BankName, &attempt.AccountLast4, &attempt.Reason,
		&d.StripeAccountID, &d.StripeState, &d.StripeDue, &location, &d.FollowersCount, &d.FollowingCount, &d.PostsCount)
	if err != nil {
		return nil, translate(err)
	}
	// Attempt columns count only beside a verified (or since lapsed) account; on any other row they are stale.
	switch beside := pa.KYCState == "verified" || pa.KYCState == "lapsed"; {
	case !beside:
	case attempt.BankCode != nil:
		attempt.State, attempt.Reason = "checking", nil
		pa.Attempt = &attempt
	case attempt.Reason != nil:
		attempt.State = "refused"
		pa.Attempt = &attempt
	}
	if len(location) > 0 {
		d.Location = &model.Location{}
		_ = json.Unmarshal(location, d.Location)
	}
	return &d, nil
}

// DesignerByAccount reads the account's designer profile; an organiser's
// creator profile is not one (CreatorByUsername reads that).
func DesignerByAccount(ctx context.Context, tx pgx.Tx, accountID string) (*DesignerRow, error) {
	return scanDesigner(tx.QueryRow(ctx, `SELECT `+designerCols+` FROM designer_profile d JOIN account a ON a.id = d.account_id
		WHERE d.account_id = $1 AND d.kind = 'designer'`, accountID))
}

func DesignerByID(ctx context.Context, tx pgx.Tx, id string) (*DesignerRow, error) {
	return scanDesigner(tx.QueryRow(ctx, `SELECT `+designerCols+` FROM designer_profile d JOIN account a ON a.id = d.account_id
		WHERE d.id = $1 AND d.kind = 'designer'`, id))
}

func DesignerByUsername(ctx context.Context, tx pgx.Tx, username string) (*DesignerRow, error) {
	return scanDesigner(tx.QueryRow(ctx, `SELECT `+designerCols+` FROM designer_profile d JOIN account a ON a.id = d.account_id
		WHERE lower(a.username) = lower($1) AND d.kind = 'designer' AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND a.deletion_state = 'active'`, username))
}

// CreatorByUsername reads a designer's or an organiser's creator profile, for
// the profile page and the reels grid that show an organiser's reels under them.
func CreatorByUsername(ctx context.Context, tx pgx.Tx, username string) (*DesignerRow, error) {
	return scanDesigner(tx.QueryRow(ctx, `SELECT `+designerCols+` FROM designer_profile d JOIN account a ON a.id = d.account_id
		WHERE lower(a.username) = lower($1) AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND a.deletion_state = 'active'`, username))
}

// EnableDesigner creates the profile if missing and returns its id.
func EnableDesigner(ctx context.Context, tx pgx.Tx, accountID, displayName, bio string) (string, error) {
	TouchAuth(tx, accountID)
	var id string
	err := tx.QueryRow(ctx, `INSERT INTO designer_profile (account_id, display_name, bio) VALUES ($1, $2, $3)
		ON CONFLICT (account_id) DO UPDATE SET kind = 'designer', display_name = EXCLUDED.display_name,
			bio = CASE WHEN EXCLUDED.bio = '' THEN designer_profile.bio ELSE EXCLUDED.bio END
		RETURNING id`, accountID, displayName, bio).Scan(&id)
	return id, err
}

// StartPayoutAttempt records a bank account submission awaiting commerce's
// verification (pages.md B8). A designer with no verified account reads
// pending with the new details; a verified account is left as it is and keeps
// taking requests and payouts, and the new one waits beside it in the
// payout_attempt_* columns (every right-hand side reads the row as it was).
// For anyone else the attempt columns are cleared, so stale ones never count.
func StartPayoutAttempt(ctx context.Context, tx pgx.Tx, designerID, attemptID, bankCode, bankName, last4 string) error {
	TouchAuthAll(tx)
	_, err := tx.Exec(ctx, `UPDATE designer_profile SET payout_attempt_id = $2,
		kyc_state = CASE WHEN kyc_state = 'verified' THEN kyc_state ELSE 'pending' END,
		kyc_reason = CASE WHEN kyc_state = 'verified' THEN kyc_reason END,
		bank_code = CASE WHEN kyc_state = 'verified' THEN bank_code ELSE $3 END,
		bank_name = CASE WHEN kyc_state = 'verified' THEN bank_name ELSE $4 END,
		account_last4 = CASE WHEN kyc_state = 'verified' THEN account_last4 ELSE $5 END,
		account_name = CASE WHEN kyc_state = 'verified' THEN account_name END,
		recipient_code = CASE WHEN kyc_state = 'verified' THEN recipient_code END,
		payout_attempt_bank_code = CASE WHEN kyc_state = 'verified' THEN $3 END,
		payout_attempt_bank_name = CASE WHEN kyc_state = 'verified' THEN $4 END,
		payout_attempt_last4 = CASE WHEN kyc_state = 'verified' THEN $5 END,
		payout_attempt_reason = NULL
		WHERE id = $1`,
		designerID, attemptID, bankCode, bankName, last4)
	return err
}

// besideVerified says the current attempt waits beside a verified account. Attempt columns on any other row are stale
// (a revision before 0146 started that attempt in the main columns, or a rollback left them), and are ignored.
const besideVerified = `(kyc_state = 'verified' AND payout_attempt_bank_code IS NOT NULL)`

// swapsIn says a verified answer takes its bank code from the attempt columns: an attempt started beside a verified
// account, which the provider may have lapsed meanwhile (only this revision starts one beside a lapsed account).
const swapsIn = `($3 AND payout_attempt_bank_code IS NOT NULL AND kyc_state IN ('verified', 'lapsed'))`

// FinishPayoutAttempt stores commerce's verdict for the current attempt; an
// outcome for an older attempt changes nothing. An attempt that waited beside
// a verified account swaps its details and recipient in when verified;
// refused, it leaves the account as it was and keeps only the reason. Any
// other attempt sets the account verified or none from the main columns, as
// before. The attempt columns are cleared either way.
func FinishPayoutAttempt(ctx context.Context, tx pgx.Tx, designerID, attemptID string, verified bool, recipientCode, accountName, bankName, last4, reason *string) (bool, error) {
	TouchAuthAll(tx)
	keep := besideVerified + ` AND NOT $3`
	tag, err := tx.Exec(ctx, `UPDATE designer_profile SET
			kyc_state = CASE WHEN $3 THEN 'verified' WHEN `+besideVerified+` THEN kyc_state ELSE 'none' END,
			recipient_code = CASE WHEN `+keep+` THEN recipient_code ELSE $4 END,
			account_name = CASE WHEN `+keep+` THEN account_name WHEN `+besideVerified+` THEN $5 ELSE coalesce($5, account_name) END,
			bank_code = CASE WHEN `+swapsIn+` THEN payout_attempt_bank_code ELSE bank_code END,
			bank_name = CASE WHEN `+keep+` THEN bank_name WHEN `+swapsIn+` THEN coalesce($6, payout_attempt_bank_name) ELSE coalesce($6, bank_name) END,
			account_last4 = CASE WHEN `+keep+` THEN account_last4 WHEN `+swapsIn+` THEN coalesce($7, payout_attempt_last4) ELSE coalesce($7, account_last4) END,
			kyc_reason = CASE WHEN `+keep+` THEN kyc_reason ELSE $8 END,
			payout_attempt_reason = CASE WHEN `+keep+` THEN coalesce($8, 'provider_error') END,
			payout_attempt_bank_code = NULL, payout_attempt_bank_name = NULL, payout_attempt_last4 = NULL
		WHERE id = $1 AND payout_attempt_id = $2`, designerID, attemptID, verified, recipientCode, accountName, bankName, last4, reason)
	return tag.RowsAffected() > 0, err
}

// LapseKYC marks a verified payout account the provider no longer accepts as
// lapsed; false when it was not verified, so only the first rejection counts.
func LapseKYC(ctx context.Context, tx pgx.Tx, designerID, reason string) (bool, error) {
	TouchAuthAll(tx)
	tag, err := tx.Exec(ctx, `UPDATE designer_profile SET kyc_state = 'lapsed', kyc_reason = $2
		WHERE id = $1 AND kyc_state = 'verified'`, designerID, reason)
	return tag.RowsAffected() > 0, err
}

// SetStripeAccount records the Connect account opened for a designer; false
// when the designer already has one.
func SetStripeAccount(ctx context.Context, tx pgx.Tx, designerID, accountID string) (bool, error) {
	TouchAuthAll(tx)
	tag, err := tx.Exec(ctx, `UPDATE designer_profile SET stripe_account_id = $2, stripe_state = 'pending',
			kyc_state = CASE WHEN kyc_state = 'verified' THEN kyc_state ELSE 'pending' END
		WHERE id = $1 AND stripe_account_id IS NULL`, designerID, accountID)
	return tag.RowsAffected() > 0, err
}

// ApplyStripeState stores what Stripe says of a designer's account and keeps
// kyc_state, the one flag orders read, in step: active is verified, an
// account that was verified and is not any more is lapsed, any other is
// pending. A designer on the Paystack route is never touched (no account).
func ApplyStripeState(ctx context.Context, tx pgx.Tx, accountID, state string, due []string) (bool, error) {
	TouchAuthAll(tx)
	if due == nil {
		due = []string{}
	}
	tag, err := tx.Exec(ctx, `UPDATE designer_profile SET stripe_state = $2, stripe_due = $3,
			kyc_state = CASE WHEN $2 = 'active' THEN 'verified' WHEN kyc_state = 'verified' THEN 'lapsed' ELSE 'pending' END
		WHERE stripe_account_id = $1`, accountID, state, due)
	return tag.RowsAffected() > 0, err
}

// TransitionStripeState is ApplyStripeState that also says what the state was
// and whose account it is, read under the row's lock, so the one caller that
// sees the move to active is the one that tells the designer. found is false
// when no designer holds the account.
func TransitionStripeState(ctx context.Context, tx pgx.Tx, stripeAccountID, state string, due []string) (was, designerAccount string, found bool, err error) {
	TouchAuthAll(tx)
	if due == nil {
		due = []string{}
	}
	err = tx.QueryRow(ctx, `WITH old AS (SELECT id, stripe_state FROM designer_profile WHERE stripe_account_id = $1 FOR UPDATE)
		UPDATE designer_profile d SET stripe_state = $2, stripe_due = $3,
			kyc_state = CASE WHEN $2 = 'active' THEN 'verified' WHEN d.kyc_state = 'verified' THEN 'lapsed' ELSE 'pending' END
		FROM old WHERE d.id = old.id RETURNING old.stripe_state, d.account_id::text`, stripeAccountID, state, due).Scan(&was, &designerAccount)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", "", false, nil
	}
	return was, designerAccount, err == nil, err
}

// ClearStripeAccount forgets a designer's Connect account once it is closed or
// let go, so the profile points at nothing Stripe no longer holds.
func ClearStripeAccount(ctx context.Context, tx pgx.Tx, stripeAccountID string) error {
	TouchAuthAll(tx)
	_, err := tx.Exec(ctx, `UPDATE designer_profile SET stripe_account_id = NULL, stripe_state = 'none', stripe_due = '{}', kyc_state = 'none'
		WHERE stripe_account_id = $1`, stripeAccountID)
	return err
}

// ── Posts ───────────────────────────────────────────────────────────────

// BackViewReason opens the reason the garment worker gives a post whose pictures show only the back of the garment (api/tryon/worker/design.py
// BACK_VIEW): such a post has no Try On, and its seller is asked for a photo of the front (`front_photo_wanted`).
const BackViewReason = "Only the back of the garment is shown"

const postCols = `p.id, d.id, a.username, d.display_name, a.avatar_url, d.verified, p.caption, p.style_tags,
	p.base_price_cents, coalesce(p.currency, ''), p.turnaround_days, p.like_count, p.comment_count, p.save_count, p.share_count,
	EXISTS (SELECT 1 FROM post_like l WHERE l.post_id = p.id AND l.account_id = $1),
	EXISTS (SELECT 1 FROM post_save s WHERE s.post_id = p.id AND s.account_id = $1),
	p.created_at, ` + tryOnReadyCol + `, p.garment_length_cm,
	p.garment_length_cm IS NULL AND EXISTS (SELECT 1 FROM post_garment3d h WHERE h.post_id = p.id AND h.source = 'post' AND h.hem_cut),
	EXISTS (SELECT 1 FROM post_garment3d b WHERE b.post_id = p.id AND b.source = 'post' AND b.status = 'failed' AND b.reason LIKE '` + BackViewReason + `%')`

const postFrom = ` FROM post p JOIN designer_profile d ON d.id = p.designer_id JOIN account a ON a.id = d.account_id`

// notBlocked hides posts by designers the viewer blocked or who blocked the
// viewer (data-model.md §6.2), and posts by suspended accounts.
const notBlocked = ` AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND a.deletion_state = 'active' AND NOT EXISTS (SELECT 1 FROM block b
	WHERE (b.blocker_id = $1 AND b.blocked_id = a.id) OR (b.blocker_id = a.id AND b.blocked_id = $1))` + pressHeld

// discoverableFor is D72's discovery rule for the account aliased acct as seen
// by viewer (a placeholder): an account aged 13 to 17, or with no band, comes up
// in search, Explore, For You, Reels, events, reposts, tags, story looks and
// other people's follow lists only for a viewer who answered 13 to 17, follows
// them or shares an order with them; a viewer who has not answered and a
// signed-out viewer find adults only. Lookups by name or id and the account's
// own lists do not use it.
func discoverableFor(viewer, acct string) string {
	v := viewer + `::uuid`
	return ` (` + acct + `.age_band = '18_plus' OR ` + acct + `.id = ` + v + `
		OR EXISTS (SELECT 1 FROM account dv WHERE dv.id = ` + v + ` AND dv.age_band = '13_17')
		OR EXISTS (SELECT 1 FROM follow df JOIN designer_profile dd ON dd.id = df.designer_id WHERE df.follower_id = ` + v + ` AND dd.account_id = ` + acct + `.id)
		OR EXISTS (SELECT 1 FROM request dr WHERE (dr.customer_account_id = ` + v + ` AND dr.designer_account_id = ` + acct + `.id)
			OR (dr.designer_account_id = ` + v + ` AND dr.customer_account_id = ` + acct + `.id)))`
}

// discoverable is discoverableFor account a with the viewer in $1.
var discoverable = discoverableFor("$1", "a")

func scanPosts(ctx context.Context, tx pgx.Tx, rows pgx.Rows, url MediaURL) ([]model.Post, error) {
	posts, err := scanPostRows(rows)
	if err != nil || len(posts) == 0 {
		return posts, err
	}
	ids := make([]string, len(posts))
	for i := range posts {
		ids[i] = posts[i].ID
	}
	mrows, err := tx.Query(ctx, postMediaSQL, ids)
	if err != nil {
		return nil, err
	}
	media, err := scanPostMedia(mrows, url)
	if err != nil {
		return nil, err
	}
	tags, err := ModelTagsOf(ctx, tx, ids)
	if err != nil {
		return nil, err
	}
	attachPostParts(posts, media, tags)
	return posts, nil
}

// scanPostRows reads postCols rows, with empty lists where the post's parts go.
func scanPostRows(rows pgx.Rows) ([]model.Post, error) {
	posts, err := collect(rows, func(r pgx.Row) (*model.Post, error) {
		var p model.Post
		d := &p.Designer
		return &p, r.Scan(&p.ID, &d.ID, &d.Username, &d.DisplayName, &d.AvatarURL, &d.Verified, &p.Caption, &p.StyleTags,
			&p.BasePriceCents, &p.Currency, &p.TurnaroundDays, &p.LikeCount, &p.CommentCount, &p.SaveCount, &p.ShareCount, &p.Liked, &p.Saved, &p.CreatedAt, &p.TryOnReady, &p.GarmentLengthCM, &p.GarmentLengthWanted, &p.FrontPhotoWanted)
	})
	for i := range posts {
		posts[i].Media = []model.PostMedia{}
		posts[i].ModelTags = []model.PersonRef{}
		if posts[i].StyleTags == nil {
			posts[i].StyleTags = []string{}
		}
	}
	return posts, err
}

// postMediaSQL reads the pictures of the posts in $1, in order.
const postMediaSQL = `SELECT id, post_id, position, object_key, alt_text, width, height FROM post_media
		WHERE post_id::text = ANY($1) ORDER BY post_id, position`

func scanPostMedia(rows pgx.Rows, url MediaURL) ([]model.PostMedia, error) {
	return collect(rows, func(r pgx.Row) (*model.PostMedia, error) {
		var m model.PostMedia
		var key string
		if err := r.Scan(&m.ID, &m.PostID, &m.Position, &key, &m.AltText, &m.Width, &m.Height); err != nil {
			return nil, err
		}
		m.URL = key
		if url != nil {
			m.URL = url(key)
		}
		return &m, nil
	})
}

// attachPostParts hangs each picture and model tag on its post; parts of posts not in the list are dropped.
func attachPostParts(posts []model.Post, media []model.PostMedia, tags map[string][]model.PersonRef) {
	index := make(map[string]int, len(posts))
	for i := range posts {
		index[posts[i].ID] = i
	}
	for _, m := range media {
		if i, ok := index[m.PostID]; ok {
			posts[i].Media = append(posts[i].Media, m)
		}
	}
	for id, list := range tags {
		if i, ok := index[id]; ok {
			posts[i].ModelTags = list
		}
	}
}

// GetPost reads a visible post with the viewer's engagement state.
func GetPost(ctx context.Context, tx pgx.Tx, viewerID, postID string, url MediaURL) (*model.Post, error) {
	rows, err := tx.Query(ctx, getPostSQL, viewerID, postID)
	if err != nil {
		return nil, err
	}
	posts, err := scanPosts(ctx, tx, rows, url)
	if err != nil {
		return nil, err
	}
	if len(posts) == 0 {
		return nil, ErrNotFound
	}
	return &posts[0], nil
}

// PostsByIDs reads visible posts in the given order (ranked pages).
func PostsByIDs(ctx context.Context, tx pgx.Tx, viewerID string, ids []string, url MediaURL) ([]model.Post, error) {
	rows, err := tx.Query(ctx, postsByIDsSQL, viewerID, ids)
	if err != nil {
		return nil, err
	}
	posts, err := scanPosts(ctx, tx, rows, url)
	if err != nil {
		return nil, err
	}
	return inOrder(posts, ids), nil
}

// getPostSQL reads post $2 for viewer $1: not held, ready unless it is the viewer's own, its author visible.
var getPostSQL = `SELECT ` + postCols + postFrom + ` WHERE p.id = $2 AND p.hidden_at IS NULL AND (p.playback_state = 'ready' OR a.id = $1) AND ` + replayAccess("$1") + notBlocked

// postsByIDsSQL reads the visible, ready posts in $2 for viewer $1.
var postsByIDsSQL = `SELECT ` + postCols + postFrom + ` WHERE p.id::text = ANY($2) AND p.hidden_at IS NULL AND p.playback_state = 'ready' AND ` + replayAccess("$1") + notBlocked

// inOrder lists posts in the order of ids, leaving out ids with no post.
func inOrder(posts []model.Post, ids []string) []model.Post {
	byID := make(map[string]model.Post, len(posts))
	for _, p := range posts {
		byID[p.ID] = p
	}
	out := make([]model.Post, 0, len(ids))
	for _, id := range ids {
		if p, ok := byID[id]; ok {
			out = append(out, p)
		}
	}
	return out
}

// FeedIDs ranks the viewer's feed: posts by followed designers, newest
// first (api.md §5 v1 ranking).
func FeedIDs(ctx context.Context, tx pgx.Tx, viewerID string, max int) ([]string, error) {
	return ids(ctx, tx, `SELECT p.id::text`+postFrom+`
		WHERE p.hidden_at IS NULL AND p.kind = 'image' AND EXISTS (SELECT 1 FROM follow f WHERE f.follower_id = $1 AND f.designer_id = d.id)`+notBlocked+`
		ORDER BY p.created_at DESC, p.id LIMIT $2`, viewerID, max)
}

// ExploreFilter is GET /explore's query (api.md §5).
type ExploreFilter struct {
	Q                 string
	Tags              []string
	Category          string // women, men, ankara, aso_oke or lagos; empty is All (R120)
	PriceBand         string
	MaxTurnaroundDays int
	NearMe            bool
}

// priceBandCondition filters a band within its own currency: the bands are
// NGN amounts (budget <25k, mid 25-100k, premium >100k, api.md §5), a post
// in another currency is never compared against them, and no exchange rate
// applies until C37's daily rate lands.
func priceBandCondition(band string) string {
	const ngn = `p.currency = 'NGN' AND `
	switch band {
	case "budget":
		return ngn + `p.base_price_cents < 2500000`
	case "mid":
		return ngn + `p.base_price_cents BETWEEN 2500000 AND 10000000`
	case "premium":
		return ngn + `p.base_price_cents > 10000000`
	}
	return ""
}

// ExploreIDs ranks explore: filtered, newest first; near_me orders by
// proximity tier (same city > state > country > none, X-10), recency within.
func ExploreIDs(ctx context.Context, tx pgx.Tx, viewerID string, f ExploreFilter, home *model.Location, max int) ([]string, error) {
	sql, args := exploreIDsSQL(viewerID, f, home, max)
	return ids(ctx, tx, sql, args...)
}

// QueueExploreIDs queues ExploreIDs.
func QueueExploreIDs(b *pgx.Batch, out *[]string, viewerID string, f ExploreFilter, home *model.Location, max int) {
	sql, args := exploreIDsSQL(viewerID, f, home, max)
	QueueIDs(b, out, sql, args...)
}

func exploreIDsSQL(viewerID string, f ExploreFilter, home *model.Location, max int) (string, []any) {
	where := []string{"p.hidden_at IS NULL", "p.kind = 'image'", "p.playback_state = 'ready'", discoverable, "NOT " + notInterestedHides}
	args := []any{viewerID, max}
	add := func(cond string, v any) {
		args = append(args, v)
		where = append(where, strings.ReplaceAll(cond, "?", "$"+itoa(len(args))))
	}
	if f.Q != "" {
		add(`(p.caption ILIKE ? OR a.username ILIKE ? OR d.display_name ILIKE ? OR EXISTS (SELECT 1 FROM unnest(p.style_tags) t WHERE t ILIKE ?))`,
			"%"+escapeLike(strings.ToLower(f.Q))+"%")
	}
	if len(f.Tags) > 0 {
		add(`p.style_tags && ?`, f.Tags)
	}
	if cond := categoryCondition(f.Category, func(v any) string {
		args = append(args, v)
		return "$" + itoa(len(args))
	}); cond != "" {
		where = append(where, cond)
	}
	if cond := priceBandCondition(f.PriceBand); cond != "" {
		where = append(where, cond)
	}
	if f.MaxTurnaroundDays > 0 {
		add(`p.turnaround_days <= ?`, f.MaxTurnaroundDays)
	}
	order := `p.created_at DESC, p.id`
	if f.NearMe && home != nil {
		args = append(args, home.Country, home.State, home.City)
		c, s, ci := "$"+itoa(len(args)-2), "$"+itoa(len(args)-1), "$"+itoa(len(args))
		// Only a designer aged 18 and over has a location to rank by: a 13 to 17 or unbanded
		// account's place never shows in an order a viewer can steer with their own home.
		order = `CASE WHEN a.age_band IS DISTINCT FROM '18_plus' OR a.profile_location IS NULL OR a.profile_location->>'country' <> ` + c + ` THEN 3
			WHEN a.profile_location->>'state' = ` + s + ` AND a.profile_location->>'city' = ` + ci + ` THEN 0
			WHEN a.profile_location->>'state' = ` + s + ` THEN 1 ELSE 2 END, ` + order
	}
	return `SELECT p.id::text` + postFrom + ` WHERE ` + strings.Join(where, " AND ") + notBlocked +
		` ORDER BY ` + order + ` LIMIT $2`, args
}

func PostsByDesigner(ctx context.Context, tx pgx.Tx, viewerID, designerID string, offset, limit int, upTo time.Time, url MediaURL) ([]model.Post, error) {
	rows, err := tx.Query(ctx, `SELECT `+postCols+postFrom+` WHERE d.id = $2 AND p.hidden_at IS NULL AND p.kind = 'image'`+notBlocked+`
		AND ($5::timestamptz IS NULL OR p.created_at <= $5)
		ORDER BY p.created_at DESC, p.id OFFSET $3 LIMIT $4`, viewerID, designerID, offset, limit, nullTime(upTo))
	if err != nil {
		return nil, err
	}
	return scanPosts(ctx, tx, rows, url)
}

func SavedPosts(ctx context.Context, tx pgx.Tx, viewerID string, offset, limit int, upTo time.Time, url MediaURL) ([]model.Post, error) {
	rows, err := tx.Query(ctx, `SELECT `+postCols+postFrom+` JOIN post_save sv ON sv.post_id = p.id AND sv.account_id = $1
		WHERE p.hidden_at IS NULL AND p.kind = 'image'`+notBlocked+` AND ($4::timestamptz IS NULL OR sv.created_at <= $4)
		ORDER BY sv.created_at DESC, p.id OFFSET $2 LIMIT $3`, viewerID, offset, limit, nullTime(upTo))
	if err != nil {
		return nil, err
	}
	return scanPosts(ctx, tx, rows, url)
}

type NewPost struct {
	ID             string // empty: the database picks one
	DesignerID     string
	Caption        string
	StyleTags      []string
	BasePriceCents *int64
	Currency       string // empty: none (the post has no price)
	TurnaroundDays int
	// GarmentLengthCM is the seller's garment length, nil when not given.
	GarmentLengthCM *float64
	// TagRequested is set when the post's tagging is queued in the same transaction.
	TagRequested bool
}

type NewPostMedia struct {
	Key     string
	AltText string
	Width   int
	Height  int
}

func InsertPost(ctx context.Context, tx pgx.Tx, p NewPost, media []NewPostMedia) (string, error) {
	if p.BasePriceCents != nil && p.Currency == "" {
		return "", ErrPriceWithoutCurrency
	}
	var id string
	if p.StyleTags == nil {
		p.StyleTags = []string{}
	}
	err := tx.QueryRow(ctx, `INSERT INTO post (id, designer_id, caption, style_tags, base_price_cents, turnaround_days, currency, tag_requested_at, garment_length_cm)
		VALUES (coalesce(nullif($6, '')::uuid, gen_random_uuid()), $1, $2, $3, $4, $5, nullif($7, ''), CASE WHEN $8 THEN now() END, $9) RETURNING id`,
		p.DesignerID, p.Caption, p.StyleTags, p.BasePriceCents, p.TurnaroundDays, p.ID, p.Currency, p.TagRequested, p.GarmentLengthCM).Scan(&id)
	if err != nil {
		return "", err
	}
	for i, m := range media {
		if _, err := tx.Exec(ctx, `INSERT INTO post_media (post_id, position, object_key, alt_text, width, height)
			VALUES ($1, $2, $3, $4, $5, $6)`, id, i, m.Key, m.AltText, m.Width, m.Height); err != nil {
			return "", err
		}
	}
	return id, nil
}

// PostEdit holds the fields a designer can change after publishing; nil leaves
// a field as it is.
type PostEdit struct {
	Caption        *string
	BasePriceCents *int64
	Currency       string
	ClearPrice     bool
	TurnaroundDays *int
	// GarmentLengthCM sets the garment length; ClearGarmentLength removes it.
	GarmentLengthCM    *float64
	ClearGarmentLength bool
}

// UpdatePost changes the editable fields of a post.
func UpdatePost(ctx context.Context, tx pgx.Tx, postID string, e PostEdit) error {
	if e.BasePriceCents != nil && e.Currency == "" {
		return ErrPriceWithoutCurrency
	}
	_, err := tx.Exec(ctx, `UPDATE post SET
		caption = coalesce($2, caption),
		turnaround_days = coalesce($3, turnaround_days),
		base_price_cents = CASE WHEN $6 THEN NULL WHEN $4::bigint IS NOT NULL THEN $4 ELSE base_price_cents END,
		currency = CASE WHEN $6 THEN NULL WHEN $4::bigint IS NOT NULL THEN $5 ELSE currency END,
		garment_length_cm = CASE WHEN $8 THEN NULL WHEN $7::numeric IS NOT NULL THEN $7 ELSE garment_length_cm END
		WHERE id = $1`, postID, e.Caption, e.TurnaroundDays, e.BasePriceCents, e.Currency, e.ClearPrice, e.GarmentLengthCM, e.ClearGarmentLength)
	return translate(err)
}

// PostOwner returns a post's designer and its media keys.
func PostOwner(ctx context.Context, tx pgx.Tx, postID string) (designerID string, keys []string, err error) {
	if err = tx.QueryRow(ctx, `SELECT designer_id FROM post WHERE id = $1`, postID).Scan(&designerID); err != nil {
		return "", nil, translate(err)
	}
	keys, err = ids(ctx, tx, `SELECT object_key FROM post_media WHERE post_id = $1`, postID)
	return designerID, keys, err
}

// DeletePost removes a post; its comments, likes, saves and reposts go with it
// by cascade, and the author's like and comment notifications about it go here.
// A request keeps its frozen caption and picture and loses only its link.
func DeletePost(ctx context.Context, tx pgx.Tx, postID string) error {
	if _, err := tx.Exec(ctx, `DELETE FROM notification WHERE kind IN ('like', 'comment') AND payload_ref = $1`, postID); err != nil {
		return err
	}
	_, err := tx.Exec(ctx, `DELETE FROM post WHERE id = $1`, postID)
	return err
}

// PostPicturesStillShown returns those of keys that a request or a notification
// still shows as its frozen picture: a deleted post's first image lives on for them.
func PostPicturesStillShown(ctx context.Context, tx pgx.Tx, keys []string) (map[string]bool, error) {
	held, err := ids(ctx, tx, `SELECT post_thumb_key FROM request WHERE post_thumb_key = ANY($1)
		UNION SELECT thumb_key FROM notification WHERE thumb_key = ANY($1)`, keys)
	out := make(map[string]bool, len(held))
	for _, k := range held {
		out[k] = true
	}
	return out, err
}

func HidePost(ctx context.Context, tx pgx.Tx, postID string) error {
	_, err := tx.Exec(ctx, `UPDATE post SET hidden_at = now() WHERE id = $1 AND hidden_at IS NULL`, postID)
	return err
}

func CountPostsToday(ctx context.Context, tx pgx.Tx, designerID string) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM post WHERE designer_id = $1 AND created_at > now() - interval '1 day'`, designerID).Scan(&n)
	return n, err
}

// PostAuthor is the account behind a post, for notifications and blocks.
type PostAuthor struct {
	DesignerID string
	AccountID  string
	Username   string
	Caption    string
	ThumbKey   *string
}

// postReadable is the one rule for reading a post, its comments or reporting
// them: not hidden, ready to play, and its author's account not suspended. p is
// the post and a the account of its designer.
const postReadable = `p.hidden_at IS NULL AND p.playback_state = 'ready' AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE`

// readableFor is postReadable for a viewer, given as the SQL of their account id: a replay
// in its press-only window reads only for its author and verified press.
func readableFor(viewer string) string {
	return postReadable + ` AND (p.press_until IS NULL OR p.press_until <= now() OR a.id = ` + viewer + ` OR app_press_verified(` + viewer + `)) AND ` + replayAccess(viewer)
}

// GetVisiblePostAuthor is GetPostAuthor, and ErrNotFound when the viewer and the author have blocked each other, in one
// statement.
func GetVisiblePostAuthor(ctx context.Context, tx pgx.Tx, viewerID, postID string) (*PostAuthor, error) {
	var p PostAuthor
	var blocked bool
	err := tx.QueryRow(ctx, `SELECT d.id, d.account_id, a.username, p.caption,
			(SELECT object_key FROM post_media m WHERE m.post_id = p.id ORDER BY position LIMIT 1),
			EXISTS (SELECT 1 FROM block WHERE (blocker_id = $3 AND blocked_id = a.id) OR (blocker_id = a.id AND blocked_id = $3))
		FROM post p JOIN designer_profile d ON d.id = p.designer_id JOIN account a ON a.id = d.account_id
		WHERE p.id = $1 AND `+readableFor("$2"), postID, liveViewerArg(viewerID), viewerID).Scan(&p.DesignerID, &p.AccountID, &p.Username, &p.Caption, &p.ThumbKey, &blocked)
	if err = translate(err); err != nil {
		return nil, err
	}
	if blocked {
		return nil, ErrNotFound
	}
	return &p, nil
}

func GetPostAuthor(ctx context.Context, tx pgx.Tx, viewerID, postID string) (*PostAuthor, error) {
	var p PostAuthor
	err := tx.QueryRow(ctx, `SELECT d.id, d.account_id, a.username, p.caption,
			(SELECT object_key FROM post_media m WHERE m.post_id = p.id ORDER BY position LIMIT 1)
		FROM post p JOIN designer_profile d ON d.id = p.designer_id JOIN account a ON a.id = d.account_id
		WHERE p.id = $1 AND `+readableFor("$2"), postID, liveViewerArg(viewerID)).Scan(&p.DesignerID, &p.AccountID, &p.Username, &p.Caption, &p.ThumbKey)
	return &p, translate(err)
}

// SetLike toggles a like idempotently, keeping like_count in the same
// transaction (§5.2). It reports whether anything changed.
func SetLike(ctx context.Context, tx pgx.Tx, postID, accountID string, on bool) (bool, error) {
	var tag interface{ RowsAffected() int64 }
	var err error
	if on {
		tag, err = tx.Exec(ctx, `INSERT INTO post_like (post_id, account_id) VALUES ($1, $2) ON CONFLICT DO NOTHING`, postID, accountID)
	} else {
		tag, err = tx.Exec(ctx, `DELETE FROM post_like WHERE post_id = $1 AND account_id = $2`, postID, accountID)
	}
	if err != nil || tag.RowsAffected() == 0 {
		return false, err
	}
	delta := 1
	if !on {
		delta = -1
	}
	_, err = tx.Exec(ctx, `UPDATE post SET like_count = like_count + $2 WHERE id = $1`, postID, delta)
	return true, err
}

// SetSave toggles a save idempotently, keeping save_count in the same
// transaction (S-10): the count moves only when the row does.
func SetSave(ctx context.Context, tx pgx.Tx, postID, accountID string, on bool) error {
	var tag interface{ RowsAffected() int64 }
	var err error
	if on {
		tag, err = tx.Exec(ctx, `INSERT INTO post_save (post_id, account_id) VALUES ($1, $2) ON CONFLICT DO NOTHING`, postID, accountID)
	} else {
		tag, err = tx.Exec(ctx, `DELETE FROM post_save WHERE post_id = $1 AND account_id = $2`, postID, accountID)
	}
	if err != nil || tag.RowsAffected() == 0 {
		return err
	}
	delta := 1
	if !on {
		delta = -1
	}
	_, err = tx.Exec(ctx, `UPDATE post SET save_count = save_count + $2 WHERE id = $1`, postID, delta)
	return err
}

// ── Comments ────────────────────────────────────────────────────────────

const commentCols = `c.id, c.post_id, c.parent_id, a.id, a.username, a.avatar_url, c.body, c.like_count,
	EXISTS (SELECT 1 FROM comment_like l WHERE l.comment_id = c.id AND l.account_id = $1), c.created_at, app_press_verified(a.id), app_buyer_verified(a.id)`

func scanComment(r pgx.Row) (*model.Comment, error) {
	var c model.Comment
	return &c, r.Scan(&c.ID, &c.PostID, &c.ParentID, &c.Author.ID, &c.Author.Username, &c.Author.AvatarURL, &c.Body, &c.LikeCount, &c.Liked, &c.CreatedAt, &c.Author.PressVerified, &c.Author.BuyerVerified)
}

// commentFrom joins a comment c to its author a and, for a reply, to the
// top-level comment t it sits under and that comment's author ta.
const commentFrom = `comment c JOIN account a ON a.id = c.author_id
	LEFT JOIN comment t ON t.id = c.parent_id LEFT JOIN account ta ON ta.id = t.author_id`

// commentVisible is the one rule for reading, replying to or liking another
// account's comment: not hidden by moderation, its author active and not
// blocked either way, and the same for the top-level comment a reply sits
// under. $1 is the viewer; c is the comment, a its author, t and ta the thread top.
const commentVisible = `NOT c.hidden_by_moderation AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND NOT app_blocked($1, a.id)
	AND (t.id IS NULL OR (NOT t.hidden_by_moderation AND ta.suspended_at IS NULL AND ta.parent_held IS NOT TRUE AND NOT app_blocked($1, ta.id)))`

func ListComments(ctx context.Context, tx pgx.Tx, viewerID, postID string, offset, limit int) ([]model.Comment, error) {
	rows, err := tx.Query(ctx, `SELECT `+commentCols+`
		FROM `+commentFrom+`
		WHERE c.post_id = $2 AND `+commentVisible+`
		ORDER BY c.created_at, c.id OFFSET $3 LIMIT $4`, viewerID, postID, offset, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, scanComment)
}

// publicCommentAuthors keeps a signed-out reader to comments whose author, and
// whose thread top's author, anyone may read.
const publicCommentAuthors = `a.deletion_state = 'active' AND NOT a.is_private
	AND (t.id IS NULL OR (ta.deletion_state = 'active' AND NOT ta.is_private))`

// PublicListComments is ListComments for a reader who is not signed in.
func PublicListComments(ctx context.Context, tx pgx.Tx, postID string, offset, limit int) ([]model.Comment, error) {
	rows, err := tx.Query(ctx, `SELECT `+commentCols+`
		FROM `+commentFrom+`
		WHERE c.post_id = $2 AND `+commentVisible+` AND `+publicCommentAuthors+`
		ORDER BY c.created_at, c.id OFFSET $3 LIMIT $4`, AnonymousViewer, postID, offset, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, scanComment)
}

// InsertComment adds a comment; a reply names a top-level comment of the same
// post as parentID, and a reply to a reply is stored under its top-level parent.
func InsertComment(ctx context.Context, tx pgx.Tx, postID, authorID, body string, parentID *string) (*model.Comment, error) {
	c, _, err := InsertCommentKeyed(ctx, tx, postID, authorID, body, parentID, "")
	return c, err
}

// InsertCommentKeyed is InsertComment for a send that may repeat: a non-empty
// clientKey stores the comment once per author, and a repeat returns the
// stored comment with created false and moves no count.
func InsertCommentKeyed(ctx context.Context, tx pgx.Tx, postID, authorID, body string, parentID *string, clientKey string) (*model.Comment, bool, error) {
	if clientKey != "" {
		c, err := scanComment(tx.QueryRow(ctx, `SELECT `+commentCols+` FROM comment c JOIN account a ON a.id = c.author_id
			WHERE c.author_id = $2 AND c.client_key = $3`, authorID, authorID, clientKey))
		if err == nil {
			return c, false, nil
		}
		if !errors.Is(err, pgx.ErrNoRows) {
			return nil, false, translate(err)
		}
	}
	if parentID != nil {
		var top *string
		err := tx.QueryRow(ctx, `SELECT coalesce(c.parent_id, c.id)::text FROM `+commentFrom+`
			WHERE c.id = $2 AND c.post_id = $3 AND `+commentVisible,
			authorID, *parentID, postID).Scan(&top)
		if err != nil {
			return nil, false, translate(err)
		}
		parentID = top
	}
	var key *string
	if clientKey != "" {
		key = &clientKey
	}
	c, err := scanComment(tx.QueryRow(ctx, `WITH c AS (INSERT INTO comment (post_id, author_id, body, parent_id, client_key) VALUES ($1, $2, $3, $4, $5)
			ON CONFLICT (author_id, client_key) WHERE client_key IS NOT NULL DO NOTHING
			RETURNING id, post_id, parent_id, author_id, body, like_count, created_at)
		SELECT c.id, c.post_id, c.parent_id, a.id, a.username, a.avatar_url, c.body, c.like_count, false, c.created_at, app_press_verified(a.id), app_buyer_verified(a.id) FROM c JOIN account a ON a.id = c.author_id`,
		postID, authorID, body, parentID, key))
	if errors.Is(err, pgx.ErrNoRows) && key != nil {
		c, err = scanComment(tx.QueryRow(ctx, `SELECT `+commentCols+` FROM comment c JOIN account a ON a.id = c.author_id
			WHERE c.author_id = $2 AND c.client_key = $3`, authorID, authorID, clientKey))
		return c, false, translate(err)
	}
	if err != nil {
		return nil, false, err
	}
	_, err = tx.Exec(ctx, `UPDATE post SET comment_count = comment_count + 1 WHERE id = $1`, postID)
	return c, true, err
}

// CommentPost returns the post a comment the viewer may see belongs to.
func CommentPost(ctx context.Context, tx pgx.Tx, viewerID, commentID string) (string, error) {
	var postID string
	err := tx.QueryRow(ctx, `SELECT c.post_id::text FROM `+commentFrom+`
		WHERE c.id = $2 AND `+commentVisible, viewerID, commentID).Scan(&postID)
	return postID, translate(err)
}

// SetCommentLike toggles a comment like idempotently, keeping like_count in
// the same transaction, and returns the comment as the caller now sees it.
func SetCommentLike(ctx context.Context, tx pgx.Tx, commentID, accountID string, on bool) (*model.Comment, error) {
	var tag interface{ RowsAffected() int64 }
	var err error
	if on {
		tag, err = tx.Exec(ctx, `INSERT INTO comment_like (comment_id, account_id) VALUES ($1, $2) ON CONFLICT DO NOTHING`, commentID, accountID)
	} else {
		tag, err = tx.Exec(ctx, `DELETE FROM comment_like WHERE comment_id = $1 AND account_id = $2`, commentID, accountID)
	}
	if err != nil {
		return nil, err
	}
	if tag.RowsAffected() > 0 {
		delta := 1
		if !on {
			delta = -1
		}
		if _, err = tx.Exec(ctx, `UPDATE comment SET like_count = like_count + $2 WHERE id = $1`, commentID, delta); err != nil {
			return nil, err
		}
	}
	c, err := scanComment(tx.QueryRow(ctx, `SELECT `+commentCols+` FROM comment c JOIN account a ON a.id = c.author_id WHERE c.id = $2`, accountID, commentID))
	return c, translate(err)
}

// CommentAuthors returns who wrote a comment and who owns its post.
func CommentAuthors(ctx context.Context, tx pgx.Tx, commentID string) (postID, authorID, postOwnerAccountID string, err error) {
	err = tx.QueryRow(ctx, `SELECT c.post_id::text, c.author_id::text, d.account_id::text
		FROM comment c JOIN post p ON p.id = c.post_id JOIN designer_profile d ON d.id = p.designer_id
		WHERE c.id = $1`, commentID).Scan(&postID, &authorID, &postOwnerAccountID)
	return postID, authorID, postOwnerAccountID, translate(err)
}

// DeleteComment removes a comment with its replies and takes them off the
// post's comment count.
func DeleteComment(ctx context.Context, tx pgx.Tx, postID, commentID string) error {
	tag, err := tx.Exec(ctx, `DELETE FROM comment WHERE id = $1 OR parent_id = $1`, commentID)
	if err != nil {
		return translate(err)
	}
	_, err = tx.Exec(ctx, `UPDATE post SET comment_count = greatest(comment_count - $2, 0) WHERE id = $1`, postID, tag.RowsAffected())
	return err
}

// AddShare records the account's share of a post once and returns the new
// total: the count moves only when the row is new.
func AddShare(ctx context.Context, tx pgx.Tx, postID, accountID string) (int, error) {
	tag, err := tx.Exec(ctx, `INSERT INTO post_share (post_id, account_id) VALUES ($1, $2) ON CONFLICT DO NOTHING`, postID, accountID)
	if err != nil {
		return 0, translate(err)
	}
	delta := 0
	if tag.RowsAffected() > 0 {
		delta = 1
	}
	var n int
	err = tx.QueryRow(ctx, `UPDATE post SET share_count = share_count + $2 WHERE id = $1 RETURNING share_count`, postID, delta).Scan(&n)
	return n, translate(err)
}

// ── Follows, profiles, lists ────────────────────────────────────────────

// SetFollow toggles a follow idempotently; it reports whether it changed.
func SetFollow(ctx context.Context, tx pgx.Tx, followerID, designerID string, on bool) (bool, error) {
	var err error
	var tag interface{ RowsAffected() int64 }
	if on {
		tag, err = tx.Exec(ctx, `INSERT INTO follow (follower_id, designer_id) VALUES ($1, $2) ON CONFLICT DO NOTHING`, followerID, designerID)
	} else {
		tag, err = tx.Exec(ctx, `DELETE FROM follow WHERE follower_id = $1 AND designer_id = $2`, followerID, designerID)
	}
	if err != nil {
		return false, err
	}
	return tag.RowsAffected() > 0, nil
}

func Follows(ctx context.Context, tx pgx.Tx, followerID, designerID string) (bool, error) {
	var on bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM follow WHERE follower_id = $1 AND designer_id = $2)`, followerID, designerID).Scan(&on)
	return on, err
}

// summaryCols builds a UserSummary row for account a, as seen by viewer $1.
const summaryCols = `a.username, a.display_name, a.avatar_url, coalesce(d.verified, false), (d.id IS NOT NULL AND d.kind = 'designer'),
	nullif(trim(split_part(regexp_replace(coalesce(d.bio, ''), '·', '.', 'g'), '.', 1)), ''),
	(d.id IS NOT NULL AND d.kind = 'designer') AND EXISTS (SELECT 1 FROM follow f WHERE f.follower_id = $1 AND f.designer_id = d.id)`

func scanSummaries(rows pgx.Rows) ([]model.UserSummary, error) {
	return collect(rows, func(r pgx.Row) (*model.UserSummary, error) {
		var u model.UserSummary
		return &u, r.Scan(&u.Username, &u.DisplayName, &u.AvatarURL, &u.Verified, &u.IsDesigner, &u.Meta, &u.ViewerFollows)
	})
}

func FollowersOf(ctx context.Context, tx pgx.Tx, viewerID, designerID string, offset, limit int) ([]model.UserSummary, error) {
	rows, err := tx.Query(ctx, `SELECT `+summaryCols+` FROM follow fo JOIN account a ON a.id = fo.follower_id
		LEFT JOIN designer_profile d ON d.account_id = a.id
		WHERE fo.designer_id = $2 AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND NOT app_blocked($1::uuid, a.id)
			AND (EXISTS (SELECT 1 FROM designer_profile od WHERE od.id = $2 AND od.account_id = $1::uuid) OR`+discoverable+`)
		ORDER BY fo.created_at DESC OFFSET $3 LIMIT $4`, viewerID, designerID, offset, limit)
	if err != nil {
		return nil, err
	}
	return scanSummaries(rows)
}

func FollowingOf(ctx context.Context, tx pgx.Tx, viewerID, accountID string, offset, limit int) ([]model.UserSummary, error) {
	rows, err := tx.Query(ctx, `SELECT `+summaryCols+` FROM follow fo JOIN designer_profile d ON d.id = fo.designer_id
		JOIN account a ON a.id = d.account_id
		WHERE fo.follower_id = $2 AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND NOT app_blocked($1::uuid, a.id) AND ($2::uuid = $1::uuid OR`+discoverable+`)
		ORDER BY fo.created_at DESC OFFSET $3 LIMIT $4`, viewerID, accountID, offset, limit)
	if err != nil {
		return nil, err
	}
	return scanSummaries(rows)
}

// SuggestedDesigners are designers the viewer doesn't follow yet, those with a photo and posts first.
func SuggestedDesigners(ctx context.Context, tx pgx.Tx, viewerID, homeCity string, offset, limit int) ([]model.UserSummary, error) {
	rows, err := tx.Query(ctx, `SELECT `+summaryCols+` FROM designer_profile d JOIN account a ON a.id = d.account_id
		WHERE d.kind = 'designer' AND a.id <> $1 AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND a.deletion_state = 'active' AND a.age_band = '18_plus'
			AND NOT EXISTS (SELECT 1 FROM follow f WHERE f.follower_id = $1 AND f.designer_id = d.id)
			AND NOT EXISTS (SELECT 1 FROM block b WHERE (b.blocker_id = $1 AND b.blocked_id = a.id) OR (b.blocker_id = a.id AND b.blocked_id = $1))
		ORDER BY (coalesce(a.avatar_url, '') <> '' AND EXISTS (SELECT 1 FROM post p WHERE p.designer_id = d.id AND p.hidden_at IS NULL AND p.kind <> 'replay')) DESC,
			($4 <> '' AND lower(a.profile_location->>'city') = lower($4)) DESC,
			(SELECT count(*) FROM follow f WHERE f.designer_id = d.id) DESC, d.created_at DESC OFFSET $2 LIMIT $3`, viewerID, offset, limit, homeCity)
	if err != nil {
		return nil, err
	}
	return scanSummaries(rows)
}

func SearchDesigners(ctx context.Context, tx pgx.Tx, viewerID, q string, offset, limit int) ([]model.UserSummary, error) {
	rows, err := tx.Query(ctx, `SELECT `+summaryCols+` FROM designer_profile d JOIN account a ON a.id = d.account_id
		WHERE d.kind = 'designer' AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND a.deletion_state = 'active'
			AND (a.username ILIKE $2 OR d.display_name ILIKE $2 OR d.bio ILIKE $2)
			AND`+discoverable+`
			AND NOT EXISTS (SELECT 1 FROM block b WHERE (b.blocker_id = $1 AND b.blocked_id = a.id) OR (b.blocker_id = a.id AND b.blocked_id = $1))
		ORDER BY a.username OFFSET $3 LIMIT $4`, viewerID, "%"+escapeLike(strings.ToLower(q))+"%", offset, limit)
	if err != nil {
		return nil, err
	}
	return scanSummaries(rows)
}

// PublicAccount is a non-designer's public face (pages.md B6).
func PublicAccount(ctx context.Context, tx pgx.Tx, username string) (id string, acc model.ProfileAccount, err error) {
	var location []byte
	err = tx.QueryRow(ctx, `SELECT a.id, a.username, a.display_name, a.avatar_url, a.bio, a.profile_location,
			(SELECT count(*) FROM follow f WHERE f.follower_id = a.id), app_press_verified(a.id), app_buyer_verified(a.id)
		FROM account a WHERE lower(a.username) = lower($1) AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND a.deletion_state = 'active'`, username).
		Scan(&id, &acc.Username, &acc.DisplayName, &acc.AvatarURL, &acc.Bio, &location, &acc.FollowingCount, &acc.PressVerified, &acc.BuyerVerified)
	if len(location) > 0 {
		acc.Location = &model.Location{}
		_ = json.Unmarshal(location, acc.Location)
	}
	return id, acc, translate(err)
}

// ── Ranked-cursor snapshots ─────────────────────────────────────────────

const (
	saveSnapshotSQL = `INSERT INTO feed_snapshot (account_id, fingerprint, post_ids) VALUES ($1, $2, $3::uuid[]) RETURNING id`
	loadSnapshotSQL = `SELECT post_ids::text[] FROM feed_snapshot WHERE id::text = $1 AND account_id = $2 AND fingerprint = $3
		AND created_at > now() - interval '24 hours'`
)

func SaveSnapshot(ctx context.Context, tx pgx.Tx, accountID, fingerprint string, postIDs []string) (string, error) {
	var id string
	err := tx.QueryRow(ctx, saveSnapshotSQL, accountID, fingerprint, postIDs).Scan(&id)
	return id, err
}

// LoadSnapshot returns a live (< 24 h) snapshot bound to this caller and
// query, or ErrNotFound.
func LoadSnapshot(ctx context.Context, tx pgx.Tx, id, accountID, fingerprint string) ([]string, error) {
	var out []string
	err := tx.QueryRow(ctx, loadSnapshotSQL, id, accountID, fingerprint).Scan(&out)
	return out, translate(err)
}

func PruneSnapshots(ctx context.Context, tx pgx.Tx) (int64, error) {
	tag, err := tx.Exec(ctx, `DELETE FROM feed_snapshot WHERE created_at < now() - interval '24 hours'`)
	return tag.RowsAffected(), err
}

// ── Blocks ──────────────────────────────────────────────────────────────

// SetBlock writes or removes a block and reports whether a row changed.
func SetBlock(ctx context.Context, tx pgx.Tx, blockerID, blockedID string, on bool) (bool, error) {
	var tag pgconn.CommandTag
	var err error
	if on {
		tag, err = tx.Exec(ctx, `INSERT INTO block (blocker_id, blocked_id) VALUES ($1, $2) ON CONFLICT DO NOTHING`, blockerID, blockedID)
	} else {
		tag, err = tx.Exec(ctx, `DELETE FROM block WHERE blocker_id = $1 AND blocked_id = $2`, blockerID, blockedID)
	}
	return err == nil && tag.RowsAffected() > 0, err
}

// Blocked reports a block in either direction.
func Blocked(ctx context.Context, tx pgx.Tx, a, b string) (bool, error) {
	var blocked bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM block WHERE (blocker_id = $1 AND blocked_id = $2) OR (blocker_id = $2 AND blocked_id = $1))`,
		a, b).Scan(&blocked)
	return blocked, err
}

// ── helpers ─────────────────────────────────────────────────────────────

func ids(ctx context.Context, tx pgx.Tx, sql string, args ...any) ([]string, error) {
	rows, err := tx.Query(ctx, sql, args...)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*string, error) {
		var s string
		return &s, r.Scan(&s)
	})
}

func escapeLike(s string) string {
	return strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`).Replace(s)
}

func itoa(n int) string { return strconv.Itoa(n) }
