package repository

import (
	"context"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

type InviteRow struct {
	model.EventInvite
	InviteeAccountID string
	DesignerID       string
}

const inviteCols = `i.id, i.event_id, i.state, i.message, i.invited_by, i.created_at, i.responded_at, i.invitee_account_id, i.designer_id,
	a.id, a.username, coalesce(d.display_name, a.display_name), a.avatar_url, (d.id IS NOT NULL AND d.kind = 'designer'), coalesce(d.verified, false)`

const inviteFrom = ` FROM event_invite i JOIN account a ON a.id = i.invitee_account_id JOIN designer_profile d ON d.id = i.designer_id`

func scanInvite(r pgx.Row) (*InviteRow, error) {
	var i InviteRow
	p := &i.Invitee
	if err := r.Scan(&i.ID, &i.EventID, &i.State, &i.Message, &i.InvitedBy, &i.CreatedAt, &i.RespondedAt, &i.InviteeAccountID, &i.DesignerID,
		&p.ID, &p.Username, &p.DisplayName, &p.AvatarURL, &p.IsDesigner, &p.Verified); err != nil {
		return nil, translate(err)
	}
	return &i, nil
}

func InviteByID(ctx context.Context, tx pgx.Tx, id string, forUpdate bool) (*InviteRow, error) {
	q := `SELECT ` + inviteCols + inviteFrom + ` WHERE i.id = $1`
	if forUpdate {
		q += ` FOR UPDATE OF i`
	}
	return scanInvite(tx.QueryRow(ctx, q, id))
}

func InviteFor(ctx context.Context, tx pgx.Tx, eventID, inviteeAccountID string) (*InviteRow, error) {
	return scanInvite(tx.QueryRow(ctx, `SELECT `+inviteCols+inviteFrom+` WHERE i.event_id = $1 AND i.invitee_account_id = $2 FOR UPDATE OF i`, eventID, inviteeAccountID))
}

func InsertInvite(ctx context.Context, tx pgx.Tx, eventID, inviteeAccountID, designerID, invitedBy, message string) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `INSERT INTO event_invite (event_id, invitee_account_id, designer_id, invited_by, message) VALUES ($1, $2, $3, $4, $5) RETURNING id`,
		eventID, inviteeAccountID, designerID, invitedBy, message).Scan(&id)
	return id, translate(err)
}

// ReopenInvite makes a declined or withdrawn invite pending again.
func ReopenInvite(ctx context.Context, tx pgx.Tx, id, invitedBy, message string) error {
	_, err := tx.Exec(ctx, `UPDATE event_invite SET state = 'pending', invited_by = $2, message = $3, created_at = now(), responded_at = NULL WHERE id = $1`, id, invitedBy, message)
	return err
}

func SetInviteState(ctx context.Context, tx pgx.Tx, id, state string) error {
	_, err := tx.Exec(ctx, `UPDATE event_invite SET state = $2, responded_at = now() WHERE id = $1`, id, state)
	return err
}

// InvitesOfEvent lists the event's invites, newest first.
func InvitesOfEvent(ctx context.Context, tx pgx.Tx, eventID string, offset, limit int) ([]model.EventInvite, error) {
	rows, err := tx.Query(ctx, `SELECT `+inviteCols+inviteFrom+` WHERE i.event_id = $1 ORDER BY i.created_at DESC, i.id OFFSET $2 LIMIT $3`, eventID, offset, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.EventInvite, error) {
		i, err := scanInvite(r)
		if err != nil {
			return nil, err
		}
		return &i.EventInvite, nil
	})
}

// MyInvites lists the caller's invites, newest first; state "" lists every state but withdrawn.
func MyInvites(ctx context.Context, tx pgx.Tx, accountID, state string, offset, limit int) ([]model.MyEventInvite, error) {
	rows, err := tx.Query(ctx, `SELECT i.id, i.state, i.message, i.created_at, e.id, e.title, e.starts_at, e.ends_at, cm.object_key,
			ha.id, ha.username, coalesce(hd.display_name, ha.display_name), ha.avatar_url, (hd.id IS NOT NULL AND hd.kind = 'designer'), coalesce(hd.verified, false)
		FROM event_invite i JOIN event e ON e.id = i.event_id LEFT JOIN media cm ON cm.id = e.cover_media_id
		LEFT JOIN designer_profile hd ON hd.id = e.host_id LEFT JOIN account ha ON ha.id = coalesce(hd.account_id, e.organiser_id)
		WHERE i.invitee_account_id = $1 AND (($2 <> '' AND i.state = $2) OR ($2 = '' AND i.state <> 'withdrawn'))
			AND e.status <> 'draft' AND NOT e.hidden_by_moderation AND (ha.id IS NULL OR NOT app_blocked(ha.id, $1))
		ORDER BY i.created_at DESC, i.id OFFSET $3 LIMIT $4`, accountID, state, offset, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.MyEventInvite, error) {
		var m model.MyEventInvite
		var hID, hUser, hName, hAvatar *string
		var hDesigner, hVerified bool
		if err := r.Scan(&m.ID, &m.State, &m.Message, &m.CreatedAt, &m.Event.ID, &m.Event.Title, &m.Event.StartsAt, &m.Event.EndsAt, &m.Event.CoverKey,
			&hID, &hUser, &hName, &hAvatar, &hDesigner, &hVerified); err != nil {
			return nil, err
		}
		if hID != nil {
			m.Event.Host = &model.PersonRef{ID: *hID, Username: *hUser, DisplayName: *hName, AvatarURL: hAvatar, IsDesigner: hDesigner, Verified: hVerified}
		}
		return &m, nil
	})
}

// EventExtra is what GET /events adds to each event: ticketing, lineup and the reader's invite.
type EventExtra struct {
	Ticketing *model.EventTicketing
	Lineup    []model.PersonRef
	MyInvite  *model.EventMyInvite
}

// EventExtras reads the ticket summary, the accepted lineup and the viewer's invite for events. It reads
// other accounts' invite rows, so it runs with row-level security lifted for these statements.
func EventExtras(ctx context.Context, tx pgx.Tx, viewerID string, ids []string) (map[string]*EventExtra, error) {
	out := make(map[string]*EventExtra, len(ids))
	for _, id := range ids {
		out[id] = &EventExtra{Lineup: []model.PersonRef{}}
	}
	if len(ids) == 0 {
		return out, nil
	}
	err := Bypass(ctx, tx, func() error {
		rows, err := tx.Query(ctx, `SELECT DISTINCT ON (event_id) event_id::text, price_minor, currency,
				NOT EXISTS (SELECT 1 FROM event_ticket_tier x WHERE x.event_id = t.event_id AND x.sold < x.quantity)
			FROM event_ticket_tier t WHERE event_id::text = ANY($1)
			ORDER BY event_id, (sold >= quantity), price_minor, created_at`, ids)
		if err != nil {
			return err
		}
		for rows.Next() {
			var id string
			t := &model.EventTicketing{HasTiers: true}
			if err := rows.Scan(&id, &t.FromMinor, &t.Currency, &t.SoldOut); err != nil {
				rows.Close()
				return err
			}
			out[id].Ticketing = t
		}
		rows.Close()
		if err := rows.Err(); err != nil {
			return err
		}
		lrows, err := tx.Query(ctx, `SELECT i.event_id::text, `+personCols+`
			FROM event_invite i JOIN`+personFrom+` ON a.id = i.invitee_account_id
			WHERE i.event_id::text = ANY($1) AND i.state = 'accepted' AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE
				AND ($2::uuid IS NULL OR NOT app_blocked(a.id, $2))
			ORDER BY i.responded_at, i.id`, ids, nullIfEmpty(viewerID))
		if err != nil {
			return err
		}
		for lrows.Next() {
			var id string
			var p model.PersonRef
			if err := lrows.Scan(&id, &p.ID, &p.Username, &p.DisplayName, &p.AvatarURL, &p.IsDesigner, &p.Verified); err != nil {
				lrows.Close()
				return err
			}
			out[id].Lineup = append(out[id].Lineup, p)
		}
		lrows.Close()
		if err := lrows.Err(); err != nil {
			return err
		}
		if viewerID == "" {
			return nil
		}
		mrows, err := tx.Query(ctx, `SELECT event_id::text, id, state FROM event_invite
			WHERE event_id::text = ANY($1) AND invitee_account_id = $2 AND state <> 'withdrawn'`, ids, viewerID)
		if err != nil {
			return err
		}
		for mrows.Next() {
			var id string
			var m model.EventMyInvite
			if err := mrows.Scan(&id, &m.ID, &m.State); err != nil {
				mrows.Close()
				return err
			}
			out[id].MyInvite = &m
		}
		mrows.Close()
		return mrows.Err()
	})
	if err != nil {
		return nil, err
	}
	return out, nil
}

// DiscoverableBy is whether viewer may find account under the D72 discovery rule.
func DiscoverableBy(ctx context.Context, tx pgx.Tx, viewerID, accountID string) (bool, error) {
	var ok bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM account a WHERE a.id = $2 AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND`+discoverableFor("$1", "a")+`)`,
		viewerID, accountID).Scan(&ok)
	return ok, err
}
