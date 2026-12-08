package localseed

import (
	"errors"
	"fmt"
	"sort"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/currency"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// keyedByRef are the activity kinds whose text carries an amount: a rerun finds
// the row by what it is about and rewrites its text, so a change in how an
// amount is written never adds a second row.
var keyedByRef = map[string]bool{"quote": true, "event_reminder": true, "live_started": true}

// noteOnce writes one activity row unless the account already has it, then
// sets its age and read state, so a rerun keeps the sheet as it was.
func (r *run) noteOnce(tx pgx.Tx, account, kind, payload, text string, actor *model.Actor, thumb *string, ageHours float64, unread bool) error {
	var id string
	var err error
	if keyedByRef[kind] {
		err = tx.QueryRow(r.ctx, `SELECT id::text FROM notification WHERE account_id = $1 AND kind = $2 AND payload_ref = $3 ORDER BY created_at LIMIT 1`,
			account, kind, payload).Scan(&id)
		if err == nil {
			if _, err = tx.Exec(r.ctx, `UPDATE notification SET text = $2 WHERE id = $1 AND text <> $2`, id, text); err != nil {
				return err
			}
		}
	} else {
		err = tx.QueryRow(r.ctx, `SELECT id::text FROM notification WHERE account_id = $1 AND kind = $2 AND payload_ref = $3 AND text = $4`,
			account, kind, payload, text).Scan(&id)
	}
	if errors.Is(err, pgx.ErrNoRows) {
		if actor != nil && actor.AccountID == "" {
			if err := tx.QueryRow(r.ctx, `SELECT id::text FROM account WHERE lower(username) = lower($1)`, actor.Username).Scan(&actor.AccountID); err != nil {
				return fmt.Errorf("actor %s: %w", actor.Username, err)
			}
		}
		id, _, err = repository.InsertNotification(r.ctx, tx, repository.NewNotification{AccountID: account, Kind: kind, PayloadRef: payload,
			Text: text, Actor: actor, ThumbKey: thumb})
		if err != nil {
			return err
		}
		r.res.Created.Notifications++
	} else if err != nil {
		return err
	}
	var readAt any
	if !unread {
		readAt = r.ago(ageHours - 1)
	}
	_, err = tx.Exec(r.ctx, `UPDATE notification SET created_at = $2, read_at = $3 WHERE id = $1 AND (read_at IS NULL OR $3::timestamptz IS NOT NULL)`,
		id, r.ago(ageHours), readAt)
	return err
}

func (r *run) actor(username string) *model.Actor {
	return &model.Actor{Username: username, AvatarURL: r.avatar[username], AccountID: r.account[username]}
}

// quoteText is the quote note: the amount in its currency's symbol, written
// US$ or CA$ when the customer's sheet carries two currencies that share one.
func quoteText(designer, orderNumber string, minor int64, code string, qualified bool) string {
	var opts []currency.Option
	if qualified {
		opts = append(opts, currency.Disambiguated())
	}
	return fmt.Sprintf("%s quoted your request #%s — %s", designer, orderNumber, currency.Format(minor, code, opts...))
}

// orderNotes is the activity row a customer sees for where an order stands.
func (r *run) orderNotes(tx pgx.Tx, customer string, plan orderPlan, st *postState, o *repository.OrderRow) error {
	designer := *st.spec.Designer
	last := plan.Events[len(plan.Events)-1]
	kind, text, unread := "status_change", "", false
	switch plan.Status {
	case "quoted":
		kind, unread = "quote", true
		text = quoteText(designer, o.OrderNumber, *plan.QuoteMinor, *st.spec.Currency, plan.Qualified)
	case "in_progress":
		text, unread = fmt.Sprintf("%s started work on your order #%s", designer, o.OrderNumber), true
	case "shipped":
		text, unread = fmt.Sprintf("%s shipped your order #%s", designer, o.OrderNumber), true
	case "delivered":
		text = fmt.Sprintf("Order #%s was delivered — payout released to %s", o.OrderNumber, designer)
	case "declined":
		text = fmt.Sprintf("%s declined request #%s", designer, o.OrderNumber)
	case "disputed":
		text = fmt.Sprintf("Order #%s is under dispute review", o.OrderNumber)
	case "refunded":
		text = fmt.Sprintf("Order #%s was refunded in full", o.OrderNumber)
	default:
		return nil
	}
	thumb := st.thumb
	return r.noteOnce(tx, customer, kind, o.ID, text, r.actor(designer), &thumb, last.AgeHours, unread)
}

// Each designer's activity sheet shows their newest followers and comments, not every one.
const (
	followNotesPerDesigner  = 4
	commentNotesPerDesigner = 6
)

// designerNotes is what each designer's activity sheet shows: new followers and comments.
func (r *run) designerNotes(tx pgx.Tx) error {
	for _, a := range r.spec.Accounts {
		if a.Kind != "designer" {
			continue
		}
		account := r.account[a.Username]
		n := 0
		for _, f := range r.spec.Follows {
			if f.Designer != a.Username || n == followNotesPerDesigner {
				continue
			}
			err := r.noteOnce(tx, account, "follow", f.Follower, f.Follower+" started following you", r.actor(f.Follower), nil, float64(6+n*30), n < 2)
			if err != nil {
				return err
			}
			n++
		}
		comments := []commentNote{}
		for i := range r.spec.Posts {
			st := r.posts[r.spec.Posts[i].Key]
			if st == nil || *st.spec.Designer != a.Username {
				continue
			}
			for _, c := range st.spec.Comments {
				if c.Author != a.Username {
					comments = append(comments, commentNote{c, st})
				}
			}
		}
		sort.SliceStable(comments, func(i, j int) bool { return comments[i].AgeHours < comments[j].AgeHours })
		if len(comments) > commentNotesPerDesigner {
			comments = comments[:commentNotesPerDesigner]
		}
		for i, c := range comments {
			thumb := c.post.thumb
			err := r.noteOnce(tx, account, "comment", c.post.id, c.Author+" commented on your post", r.actor(c.Author), &thumb, c.AgeHours, i == 0 && c.AgeHours < 48)
			if err != nil {
				return err
			}
		}
	}
	return nil
}

type commentNote struct {
	SpecComment
	post *postState
}

// totals reads back what the seed holds, so a rerun can be compared with the first run.
func (r *run) totals(tx pgx.Tx) error {
	t := &r.res.Totals
	ids := make([]string, 0, len(r.posts))
	for _, st := range r.posts {
		ids = append(ids, st.id)
	}
	owners := []string{}
	for _, id := range r.account {
		owners = append(owners, id)
	}
	designerIDs := []string{}
	for _, id := range r.design {
		designerIDs = append(designerIDs, id)
	}
	q := func(dst *int, sql string, args ...any) error { return tx.QueryRow(r.ctx, sql, args...).Scan(dst) }
	for _, step := range []struct {
		dst  *int
		sql  string
		args []any
	}{
		{&t.Accounts, `SELECT count(*) FROM account WHERE email LIKE '%@'||$1`, []any{EmailDomain}},
		{&t.Designers, `SELECT count(*) FROM designer_profile WHERE id::text = ANY($1)`, []any{designerIDs}},
		{&t.Posts, `SELECT count(*) FROM post WHERE id::text = ANY($1)`, []any{ids}},
		{&t.PostImages, `SELECT count(*) FROM post_media WHERE post_id::text = ANY($1)`, []any{ids}},
		{&t.Comments, `SELECT count(*) FROM comment WHERE post_id::text = ANY($1)`, []any{ids}},
		{&t.Likes, `SELECT count(*) FROM post_like WHERE post_id::text = ANY($1)`, []any{ids}},
		{&t.Saves, `SELECT count(*) FROM post_save WHERE post_id::text = ANY($1)`, []any{ids}},
		{&t.Follows, `SELECT count(*) FROM follow WHERE designer_id::text = ANY($1)`, []any{designerIDs}},
		{&t.Orders, `SELECT count(*) FROM request WHERE post_id::text = ANY($1)`, []any{ids}},
		{&t.Messages, `SELECT count(*) FROM thread_message m JOIN request r ON r.id = m.request_id WHERE r.post_id::text = ANY($1)`, []any{ids}},
		{&t.Notifications, `SELECT count(*) FROM notification WHERE account_id::text = ANY($1)`, []any{owners}},
		{&t.Conversations, `SELECT count(*) FROM conversation WHERE id::text = ANY($1)`, []any{r.chatIDs}},
		{&t.ChatMessages, `SELECT count(*) FROM message WHERE conversation_id::text = ANY($1)`, []any{r.chatIDs}},
		{&t.Sessions, `SELECT count(*) FROM measurement_session WHERE idempotency_key = $1`, []any{sessionKey}},
		{&t.Measurements, `SELECT count(*) FROM measurement m JOIN measurement_session s ON s.id = m.session_id WHERE s.idempotency_key = $1`, []any{sessionKey}},
		{&t.AgeBands, `SELECT count(*) FROM account WHERE age_band IS NOT NULL AND id::text = ANY($1)`, []any{owners}},
		{&t.Blocks, `SELECT count(*) FROM block WHERE blocker_id::text = ANY($1)`, []any{owners}},
		{&t.Reposts, `SELECT count(*) FROM repost WHERE post_id::text = ANY($1)`, []any{ids}},
		{&t.Reports, `SELECT count(*) FROM report WHERE id::text = ANY($1)`, []any{r.glueReportIDs()}},
	} {
		if err := q(step.dst, step.sql, step.args...); err != nil {
			return err
		}
	}
	return nil
}
