package service

import (
	"context"
	"errors"
	"strings"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// InviteInput is the body of POST /events/{id}/invites.
type InviteInput struct {
	Username   string `json:"username"`
	DesignerID string `json:"designer_id"`
	Message    string `json:"message"`
}

func actorOf(ctx context.Context, tx pgx.Tx, accountID string) (*model.Actor, error) {
	a, err := repository.LoadAccountNotify(ctx, tx, accountID)
	if err != nil {
		return nil, err
	}
	return &model.Actor{Username: a.Username, AvatarURL: a.AvatarURL, AccountID: accountID}, nil
}

// openEvent refuses an event that was cancelled or has ended.
func (s *Services) openEvent(e *model.Event) error {
	switch {
	case e.Status == "cancelled":
		return conflict("event_cancelled", "This event was cancelled")
	case !e.EndsAt.After(s.Now()):
		return conflict("event_ended", "This event has ended")
	}
	return nil
}

func (s *Services) InviteDesigner(ctx context.Context, p *Principal, eventID, key string, in InviteInput) (*model.EventInvite, error) {
	return Idempotent(ctx, s, p, "events.invite:"+eventID, key, in, func() (*model.EventInvite, error) { return s.inviteDesigner(ctx, p, eventID, in) })
}

func (s *Services) inviteDesigner(ctx context.Context, p *Principal, eventID string, in InviteInput) (*model.EventInvite, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	in.Message = strings.TrimSpace(in.Message)
	if utf8.RuneCountInString(in.Message) > 500 || hasControl(in.Message, true) {
		return nil, invalid("Message is at most 500 characters")
	}
	name := strings.TrimPrefix(strings.TrimSpace(in.Username), "@")
	if name == "" && !validUUID(in.DesignerID) {
		return nil, invalid("username or designer_id is required")
	}
	var out *model.EventInvite
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		e, err := s.loadEvent(ctx, tx, p, eventID, true)
		if err != nil {
			return err
		}
		if !ownsEvent(e, p) {
			return repository.ErrNotFound
		}
		if e.Status != "published" {
			return conflict("event_not_published", "Publish the event before inviting designers")
		}
		if err := s.openEvent(e); err != nil {
			return err
		}
		var d *repository.DesignerRow
		if name != "" {
			d, err = repository.DesignerByUsername(ctx, tx, name)
		} else {
			d, err = repository.DesignerByID(ctx, tx, in.DesignerID)
		}
		if errors.Is(err, repository.ErrNotFound) {
			return invalid("Only designers can be invited")
		}
		if err != nil {
			return err
		}
		if d.AccountID == p.AccountID {
			return invalid("You can't invite yourself")
		}
		if err := hidden(repository.Blocked(ctx, tx, p.AccountID, d.AccountID)); err != nil {
			return invalid("Only designers can be invited")
		}
		if ok, err := repository.DiscoverableBy(ctx, tx, p.AccountID, d.AccountID); err != nil {
			return err
		} else if !ok {
			return invalid("Only designers can be invited")
		}
		var id string
		cur, err := repository.InviteFor(ctx, tx, e.ID, d.AccountID)
		switch {
		case err == nil && (cur.State == "pending" || cur.State == "accepted"):
			return conflict("already_invited", "This designer was already invited")
		case err == nil:
			id = cur.ID
			err = repository.ReopenInvite(ctx, tx, id, p.AccountID, in.Message)
		case errors.Is(err, repository.ErrNotFound):
			id, err = repository.InsertInvite(ctx, tx, e.ID, d.AccountID, d.ID, p.AccountID, in.Message)
		}
		if err != nil {
			return err
		}
		actor, err := actorOf(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		if err := notify(ctx, tx, note{To: d.AccountID, Kind: "event_invite", PayloadRef: e.ID, RefKind: "event", Msg: say("n.event_invite", "user", actor.Username, "event", e.Title), Actor: actor}); err != nil {
			return err
		}
		row, err := repository.InviteByID(ctx, tx, id, false)
		if err != nil {
			return err
		}
		out = &row.EventInvite
		return nil
	})
	return out, err
}

// EventInvites is GET /events/{id}/invites: the host's list.
func (s *Services) EventInvites(ctx context.Context, p *Principal, eventID string, pg Paging) (any, error) {
	var list []model.EventInvite
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		e, err := s.loadEvent(ctx, tx, p, eventID, false)
		if err != nil {
			return err
		}
		if !ownsEvent(e, p) {
			return repository.ErrNotFound
		}
		list, err = repository.InvitesOfEvent(ctx, tx, e.ID, pg.Offset, pg.Limit+1)
		return err
	})
	return page(list, pg), err
}

// WithdrawInvite is DELETE /event-invites/{id}: the host takes back a pending invite.
func (s *Services) WithdrawInvite(ctx context.Context, p *Principal, id string) error {
	if !validUUID(id) {
		return repository.ErrNotFound
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		inv, err := repository.InviteByID(ctx, tx, id, true)
		if err != nil {
			return err
		}
		e, err := s.loadEvent(ctx, tx, p, inv.EventID, false)
		if err != nil {
			return err
		}
		if !ownsEvent(e, p) {
			return repository.ErrNotFound
		}
		if inv.State != "pending" {
			return conflict("invite_not_pending", "This invite is not pending")
		}
		return repository.SetInviteState(ctx, tx, inv.ID, "withdrawn")
	})
}

// MyEventInvites is GET /me/event-invites?state=.
func (s *Services) MyEventInvites(ctx context.Context, p *Principal, state string, pg Paging) (any, error) {
	switch state {
	case "", "pending", "accepted", "declined":
	default:
		return nil, invalid("state must be pending, accepted or declined")
	}
	var list []model.MyEventInvite
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		list, err = repository.MyInvites(ctx, tx, p.AccountID, state, pg.Offset, pg.Limit+1)
		return err
	})
	for i := range list {
		list[i].Event.CoverURL = s.thumb(ctx, list[i].Event.CoverKey)
	}
	return page(list, pg), err
}

// RespondInvite is POST /event-invites/{id}/accept and /decline: the invitee answers a pending invite once.
func (s *Services) RespondInvite(ctx context.Context, p *Principal, id string, accept bool) (*model.EventInvite, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if !validUUID(id) {
		return nil, repository.ErrNotFound
	}
	var out *model.EventInvite
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		inv, err := repository.InviteByID(ctx, tx, id, true)
		if err != nil {
			return err
		}
		if inv.InviteeAccountID != p.AccountID {
			return repository.ErrNotFound
		}
		e, err := s.loadEvent(ctx, tx, p, inv.EventID, false)
		if err != nil {
			return err
		}
		if inv.State != "pending" {
			return conflict("invite_not_pending", "This invite is not pending")
		}
		state, verb := "declined", "declined"
		if accept {
			if err := s.openEvent(e); err != nil {
				return err
			}
			state, verb = "accepted", "accepted"
		}
		if err := repository.SetInviteState(ctx, tx, inv.ID, state); err != nil {
			return err
		}
		if e.HostAccountID != nil {
			actor, err := actorOf(ctx, tx, p.AccountID)
			if err != nil {
				return err
			}
			if err := notify(ctx, tx, note{To: *e.HostAccountID, Kind: "event_invite_reply", PayloadRef: e.ID, RefKind: "event", Msg: say("n.event_invite_"+verb, "user", actor.Username, "event", e.Title), Actor: actor}); err != nil {
				return err
			}
		}
		row, err := repository.InviteByID(ctx, tx, inv.ID, false)
		if err != nil {
			return err
		}
		out = &row.EventInvite
		return nil
	})
	return out, err
}
