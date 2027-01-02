package repository

import (
	"context"
	"encoding/json"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// VisibleKinds are the activity-sheet rows (design.md §8.2b). Other kinds
// (capture results) exist only to drive a push.
// The social set adds message, message_request, story_reply, event_reminder,
// live_started, ad_review, ad_budget_used and ad_ended (D82); report_update
// tells a reporter what staff decided (flows/trust-safety.md §2); instance_request
// tells a requester their cloud instance request changed status; and a 13 to
// 17 account gets its parent approval notices (ParentConsentKinds); try_on_ready
// tells a shopper who left Try On that their 3D fit is ready; and terms_update
// tells everyone that the terms change.
var VisibleKinds = append([]string{"like", "follow", "comment", "quote", "status_change", "payout", "payout_ready",
	"message", "message_request", "story_reply", "event_reminder", "live_started", "ad_review", "ad_budget_used", "ad_ended",
	"report_update", "measurement_share_request", "measurement_share_revoked", "instance_request", "client_consent", "try_on_ready", TermsUpdateKind},
	ParentConsentKinds...)

// ParentConsentKinds are the notices a parent's answer or an expired link
// sends the child: the only rows a held account lists (its Parent Approval
// screen reads them).
var ParentConsentKinds = []string{"parent_consent_approved", "parent_consent_declined", "parent_consent_expired"}

type NewNotification struct {
	AccountID  string
	Kind       string
	PayloadRef string
	Text       string
	Params     map[string]string
	Actor      *model.Actor
	ThumbKey   *string
}

func InsertNotification(ctx context.Context, tx pgx.Tx, n NewNotification) (string, time.Time, error) {
	var id string
	var at time.Time
	params := n.Params
	if params == nil {
		params = map[string]string{}
	}
	err := tx.QueryRow(ctx, `INSERT INTO notification (account_id, kind, payload_ref, text, actor, thumb_key, actor_account_id, params)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8) RETURNING id, created_at`,
		n.AccountID, n.Kind, n.PayloadRef, n.Text, jsonOrNil(n.Actor), n.ThumbKey, actorAccount(n.Actor), mustJSON(params)).Scan(&id, &at)
	return id, at, err
}

// actorAccount is the actor's account id for its column, nil without an actor.
func actorAccount(a *model.Actor) any {
	if a == nil || a.AccountID == "" {
		return nil
	}
	return a.AccountID
}

// ListNotifications lists the account's rows of kinds, newest first; clean is applied to every
// display name before it is shown (links are stripped from a name).
func ListNotifications(ctx context.Context, tx pgx.Tx, accountID string, kinds []string, offset, limit int, upTo time.Time, clean func(string) string) ([]model.Notification, error) {
	rows, err := tx.Query(ctx, `SELECT n.id, n.account_id, n.kind, n.payload_ref, n.text, n.params, n.actor, n.thumb_key, n.read_at, n.created_at,
			coalesce(aa.display_name, ''), coalesce(ad.display_name, '')
		FROM notification n
		LEFT JOIN account aa ON aa.id = n.actor_account_id
		LEFT JOIN designer_profile ad ON ad.account_id = n.actor_account_id
		WHERE n.account_id = $1 AND n.kind = ANY($2)
			AND (n.actor_account_id IS NULL OR NOT app_blocked($1::uuid, n.actor_account_id))
			AND ($5::timestamptz IS NULL OR n.created_at <= $5)
		ORDER BY n.created_at DESC, n.id OFFSET $3 LIMIT $4`, accountID, kinds, offset, limit, nullTime(upTo))
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.Notification, error) {
		var n model.Notification
		var actor, params []byte
		var accountName, designerName string
		if err := r.Scan(&n.ID, &n.AccountID, &n.Kind, &n.PayloadRef, &n.Text, &params, &actor, &n.ThumbKey, &n.ReadAt, &n.CreatedAt, &accountName, &designerName); err != nil {
			return nil, err
		}
		_ = json.Unmarshal(params, &n.Params)
		if n.Params == nil {
			n.Params = map[string]string{}
		}
		if len(actor) > 0 {
			n.Actor = &model.Actor{}
			_ = json.Unmarshal(actor, n.Actor)
			n.Actor.ShowName(&n.Text, clean(accountName), clean(designerName))
		}
		return &n, nil
	})
}

// MarkRead marks the caller's notifications read: all of them, or ids.
func MarkRead(ctx context.Context, tx pgx.Tx, accountID string, ids []string) error {
	if len(ids) == 0 {
		_, err := tx.Exec(ctx, `UPDATE notification SET read_at = now() WHERE account_id = $1 AND read_at IS NULL`, accountID)
		return err
	}
	_, err := tx.Exec(ctx, `UPDATE notification SET read_at = now() WHERE account_id = $1 AND read_at IS NULL AND id::text = ANY($2)`, accountID, ids)
	return err
}

// DeleteNotification removes one of the caller's own notifications; a row that
// is gone or belongs to someone else is a no-op, so a repeat call is safe.
func DeleteNotification(ctx context.Context, tx pgx.Tx, accountID, id string) error {
	_, err := tx.Exec(ctx, `DELETE FROM notification WHERE account_id = $1 AND id::text = $2`, accountID, id)
	return err
}

func PruneNotifications(ctx context.Context, tx pgx.Tx, olderThan time.Duration) (int64, error) {
	tag, err := tx.Exec(ctx, `DELETE FROM notification WHERE created_at < now() - make_interval(secs => $1)`, olderThan.Seconds())
	return tag.RowsAffected(), err
}

// nullTime is a bound for a query: the zero time means no bound.
func nullTime(t time.Time) *time.Time {
	if t.IsZero() {
		return nil
	}
	return &t
}
