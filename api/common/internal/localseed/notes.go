package localseed

import (
	"errors"
	"fmt"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// noteOnce writes one activity row unless the account already has it, then
// sets its age and read state, so a rerun keeps the sheet as it was.
func (r *run) noteOnce(tx pgx.Tx, account, kind, payload, text string, actor *model.Actor, thumb *string, ageHours float64, unread bool) error {
	var id string
	err := tx.QueryRow(r.ctx, `SELECT id::text FROM notification WHERE account_id = $1 AND kind = $2 AND payload_ref = $3 AND text = $4`,
		account, kind, payload, text).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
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
	return &model.Actor{Username: username, AvatarURL: r.avatar[username]}
}

// orderNotes is the activity row a customer sees for where an order stands.
func (r *run) orderNotes(tx pgx.Tx, w walkerAccount, spec orderSpec, st *postState, o *repository.OrderRow) error {
	designer := st.spec.Designer
	last := spec.Events[len(spec.Events)-1]
	kind, text, unread := "status_change", "", false
	switch spec.Status {
	case "quoted":
		kind, text, unread = "quote", fmt.Sprintf("%s quoted your request #%s — %s", designer, o.OrderNumber, fmtMoney(*spec.Quote, st.spec.Currency)), true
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
	default:
		return nil
	}
	thumb := st.thumb
	return r.noteOnce(tx, w.id, kind, o.ID, text, r.actor(designer), &thumb, last.AgeHours, unread)
}

// designerNotes is what each designer's activity sheet shows: new followers and comments.
func (r *run) designerNotes(tx pgx.Tx) error {
	for _, d := range designers {
		account := r.account[d.Username]
		n := 0
		for _, e := range castFollows {
			if e[1] != d.Username || e[0] == d.Username {
				continue
			}
			err := r.noteOnce(tx, account, "follow", e[0], e[0]+" started following you", r.actor(e[0]), nil, float64(6+n*30), n < 2)
			if err != nil {
				return err
			}
			n++
		}
		for _, p := range posts {
			if p.Designer != d.Username {
				continue
			}
			thumb := r.posts[p.Key].thumb
			for i, c := range p.Comments {
				if c.Author == d.Username {
					continue
				}
				err := r.noteOnce(tx, account, "comment", r.posts[p.Key].id, c.Author+" commented on your post", r.actor(c.Author), &thumb, c.AgeHours, i == 0 && c.AgeHours < 48)
				if err != nil {
					return err
				}
			}
		}
	}
	return nil
}

// totals reads back what the seed holds, so a rerun can be compared with the first run.
func (r *run) totals(tx pgx.Tx) error {
	t := &r.res.Totals
	ids := make([]string, 0, len(posts))
	for _, st := range r.posts {
		ids = append(ids, st.id)
	}
	owners := []string{}
	for _, u := range r.res.Walkers {
		owners = append(owners, r.account[u])
	}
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
		{&t.Sessions, `SELECT count(*) FROM measurement_session WHERE idempotency_key = 'seed-local-v1'`, nil},
	} {
		if err := q(step.dst, step.sql, step.args...); err != nil {
			return err
		}
	}
	return nil
}
