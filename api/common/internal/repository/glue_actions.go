package repository

import (
	"context"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
)

// HidePendingReview hides a subject that five distinct reporters flagged until
// staff look at it (D81): a story, a live chat message or an ad. The owner
// reads the held item as "Under review". Other subjects wait for staff.
func HidePendingReview(ctx context.Context, tx pgx.Tx, kind, subjectID string) error {
	switch {
	case kind == "story":
		return HideStory(ctx, tx, subjectID)
	case kind == "live" && strings.HasPrefix(subjectID, "live_comment:"):
		return HideLiveComment(ctx, tx, strings.TrimPrefix(subjectID, "live_comment:"))
	case kind == "ad":
		return PauseAd(ctx, tx, subjectID, "reports")
	}
	return nil
}

func HideStory(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `UPDATE story_item SET hidden_by_moderation = true WHERE id::text = $1`, id)
	return err
}

func HideLiveComment(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `UPDATE live_comment SET hidden_by_moderation = true, pinned = false WHERE id::text = $1`, id)
	return err
}

func HideEvent(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `UPDATE event SET hidden_by_moderation = true, updated_at = now() WHERE id::text = $1`, id)
	return err
}

// PauseAd stops delivery of a serving campaign at once; reason is reports or
// staff. A campaign that is not serving is left as it is.
func PauseAd(ctx context.Context, tx pgx.Tx, campaignID, reason string) error {
	return Bypass(ctx, tx, func() error {
		_, err := tx.Exec(ctx, `UPDATE ad_campaign SET status = 'paused', paused_reason = $2, updated_at = now()
			WHERE id::text = $1 AND status IN ('scheduled', 'active')`, campaignID, reason)
		return err
	})
}

// RestrictMessaging bars the account from new conversations and from sending
// to non-followers for days, extending a running restriction, never shortening it.
func RestrictMessaging(ctx context.Context, tx pgx.Tx, accountID string, days int) error {
	TouchAuth(tx, accountID)
	_, err := tx.Exec(ctx, `UPDATE account SET messaging_restricted_until =
		greatest(coalesce(messaging_restricted_until, now()), now() + make_interval(days => $2)) WHERE id::text = $1`, accountID, days)
	return err
}

// SubjectOwner is the account a report's subject belongs to, "" when it has no
// single owner (a conversation). It reads as the system, with no visibility rule.
func SubjectOwner(ctx context.Context, tx pgx.Tx, kind, subjectID string) (string, error) {
	var sql string
	arg := subjectID
	switch kind {
	case "post", "reel":
		sql = `SELECT d.account_id::text FROM post p JOIN designer_profile d ON d.id = p.designer_id WHERE p.id::text = $1`
	case "comment":
		sql = `SELECT author_id::text FROM comment WHERE id::text = $1`
	case "account":
		sql = `SELECT id::text FROM account WHERE id::text = $1`
	case "story":
		sql = `SELECT author_id::text FROM story_item WHERE id::text = $1`
	case "live":
		sql = `SELECT coalesce(d.account_id, l.organiser_id)::text FROM live_stream l LEFT JOIN designer_profile d ON d.id = l.host_id WHERE l.id::text = $1`
	case "live_comment":
		sql = `SELECT author_id::text FROM live_comment WHERE id::text = $1`
		arg = strings.TrimPrefix(subjectID, "live_comment:")
	case "event":
		sql = `SELECT created_by::text FROM event WHERE id::text = $1`
	case "message":
		sql = `SELECT sender_id::text FROM message WHERE id::text = $1`
	case "ad":
		sql = `SELECT account_id::text FROM ad_campaign WHERE id::text = $1`
	case "review":
		sql = `SELECT reviewer_account_id::text FROM review WHERE id::text = $1`
	default:
		return "", nil
	}
	var owner *string
	if err := tx.QueryRow(ctx, sql, arg).Scan(&owner); err != nil {
		if translate(err) == ErrNotFound {
			return "", nil
		}
		return "", err
	}
	if owner == nil {
		return "", nil
	}
	return *owner, nil
}

// CutLive ends a stream that is still open as cut for safety and returns the
// host's account id; cut is false when the stream had already ended.
func CutLive(ctx context.Context, tx pgx.Tx, streamID, reason string) (hostAccount string, cut bool, err error) {
	err = tx.QueryRow(ctx, `UPDATE live_stream l SET status = 'cut', ended_at = now(), ended_reason = 'cut', cut_reason = $2
		WHERE l.id::text = $1 AND l.status IN ('scheduled', 'preparing', 'live')
		RETURNING coalesce((SELECT d.account_id FROM designer_profile d WHERE d.id = l.host_id), l.organiser_id)::text`, streamID, reason).Scan(&hostAccount)
	if translate(err) == ErrNotFound {
		return "", false, nil
	}
	return hostAccount, err == nil, err
}

// RecordStrike stores a strike, suspends hosting for the given time and returns
// the strikes of the last 90 days (D85).
func RecordStrike(ctx context.Context, tx pgx.Tx, accountID, kind, reason, subjectID string, suspend time.Duration) (int, error) {
	TouchAuth(tx, accountID)
	if _, err := tx.Exec(ctx, `INSERT INTO account_strike (account_id, kind, reason, subject_id) VALUES ($1, $2, $3, $4)`,
		accountID, kind, reason, subjectID); err != nil {
		return 0, err
	}
	if _, err := tx.Exec(ctx, `UPDATE account SET live_suspended_until = greatest(coalesce(live_suspended_until, now()), now() + make_interval(secs => $2))
		WHERE id = $1`, accountID, suspend.Seconds()); err != nil {
		return 0, err
	}
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM account_strike WHERE account_id = $1 AND kind = $2 AND created_at > now() - interval '90 days'`,
		accountID, kind).Scan(&n)
	return n, err
}
