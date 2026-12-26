package service

import (
	"context"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// Staff read a disputed order, its snapshot and its thread, and write into the
// thread (flows/trust-safety.md). Only orders with a dispute open to them, and
// every read and write is kept in staff_read_audit by the transaction that did it.

// StaffOrder is GET /moderation/requests/{id}: the order with its measurement snapshot, delivery and timeline.
func (s *Services) StaffOrder(ctx context.Context, p *Principal, id string) (*model.Order, error) {
	if err := requireStaff(p); err != nil {
		return nil, err
	}
	if !validID(id) {
		return nil, repository.ErrNotFound
	}
	var row *repository.OrderRow
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		if err = repository.StaffCanRead(ctx, tx, id); err != nil {
			return err
		}
		if row, err = repository.GetOrder(ctx, tx, id); err != nil {
			return err
		}
		return repository.RecordStaffRead(ctx, tx, p.AccountID, id, "read_order")
	})
	if err != nil {
		return nil, err
	}
	return s.orderOut(ctx, row), nil
}

// StaffMessages is GET /moderation/requests/{id}/messages: the order's thread, oldest first.
func (s *Services) StaffMessages(ctx context.Context, p *Principal, id string, pg Paging) (any, error) {
	if err := requireStaff(p); err != nil {
		return nil, err
	}
	if !validID(id) {
		return nil, repository.ErrNotFound
	}
	var rows []repository.MessageRow
	var quotes map[string]*model.ReplyQuote
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		if err = repository.StaffCanRead(ctx, tx, id); err != nil {
			return err
		}
		if rows, err = repository.ListMessages(ctx, tx, id, pg.Offset, pg.Limit+1, false); err != nil {
			return err
		}
		var replies []string
		for _, m := range rows {
			if m.ReplyToID != nil {
				replies = append(replies, *m.ReplyToID)
			}
		}
		if quotes, err = s.threadQuotes(ctx, tx, id, replies); err != nil {
			return err
		}
		return repository.RecordStaffRead(ctx, tx, p.AccountID, id, "read_thread")
	})
	if err != nil {
		return page([]model.ThreadMessage(nil), pg), err
	}
	return s.messagesOut(ctx, rows, quotes, pg)
}

// StaffThreadInput is POST /moderation/requests/{id}/messages: support's text, 1 to 1000 characters.
type StaffThreadInput struct {
	Body string `json:"body"`
}

// StaffPostMessage is POST /moderation/requests/{id}/messages: support writes into the thread of an order under
// dispute; both parties are told, and the message reaches them marked as support's.
func (s *Services) StaffPostMessage(ctx context.Context, p *Principal, id string, in StaffThreadInput) (*model.ThreadMessage, error) {
	if err := requireStaff(p); err != nil {
		return nil, err
	}
	body := strings.TrimSpace(in.Body)
	if n := len([]rune(body)); n < 1 || n > 1000 {
		return nil, invalid("Message body must be 1-1000 characters")
	}
	if !validID(id) {
		return nil, repository.ErrNotFound
	}
	var out *model.ThreadMessage
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		if err := repository.StaffCanRead(ctx, tx, id); err != nil {
			return err
		}
		open, err := repository.StaffCanWrite(ctx, tx, id)
		if err != nil {
			return err
		}
		if !open {
			return conflict("dispute_closed", "Support writes only into the thread of an order under dispute")
		}
		o, err := repository.GetOrder(ctx, tx, id)
		if err != nil {
			return err
		}
		if err := refuseOwnCase(p, o.CustomerAccountID, o.DesignerAccountID); err != nil {
			return err
		}
		msgID, at, err := repository.InsertStaffMessage(ctx, tx, id, p.AccountID, body)
		if err != nil {
			return err
		}
		out = &model.ThreadMessage{ID: msgID, RequestID: id, AuthorID: "support", Body: body, Staff: true, Attachments: []model.MessageAttachment{}, CreatedAt: at}
		for _, to := range []string{o.CustomerAccountID, o.DesignerAccountID} {
			if err := s.partyNote(ctx, tx, o, to, "status_change", say("n.support_wrote", "order", o.OrderNumber), nil); err != nil {
				return err
			}
		}
		return repository.RecordStaffRead(ctx, tx, p.AccountID, id, "post_thread")
	})
	return out, err
}
