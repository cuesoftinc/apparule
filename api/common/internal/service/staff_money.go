package service

import (
	"context"
	"errors"
	"net/http"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// Money outcomes that need a human (deploy-runbook §10):
// staff read the list and close each one with a note.

// MoneyOutcomes is GET /moderation/money (staff only): the outcomes nobody has resolved, longest waiting first.
func (s *Services) MoneyOutcomes(ctx context.Context, p *Principal, pg Paging) (any, error) {
	if err := requireStaff(p); err != nil {
		return nil, err
	}
	var list []model.StaffMoneyOutcome
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		list, err = repository.UnresolvedMoney(ctx, tx, pg.Offset, pg.Limit+1)
		return err
	})
	return page(list, pg), err
}

// ResolveMoneyInput is POST /moderation/money/{id}/resolve: what was done about it, 1 to 500 characters.
type ResolveMoneyInput struct {
	Note string `json:"note"`
}

// ResolveMoney is POST /moderation/money/{id}/resolve (staff only): it records who closed the outcome and why.
func (s *Services) ResolveMoney(ctx context.Context, p *Principal, id string, in ResolveMoneyInput) (*model.StaffMoneyOutcome, error) {
	if err := requireStaff(p); err != nil {
		return nil, err
	}
	note := strings.TrimSpace(in.Note)
	if n := len([]rune(note)); n < 1 || n > 500 {
		return nil, invalid("note must be 1-500 characters")
	}
	if !validID(id) {
		return nil, repository.ErrNotFound
	}
	var out *model.StaffMoneyOutcome
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		out, err = repository.ResolveMoney(ctx, tx, id, p.AccountID, note)
		return err
	})
	if errors.Is(err, repository.ErrMoneyResolved) {
		return nil, newErr(http.StatusConflict, "already_resolved", "This money outcome was already resolved")
	}
	return out, err
}
