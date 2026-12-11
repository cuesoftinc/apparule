package service

import (
	"context"
	"errors"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// PressLiveAccess is GET /live/{id}/press-access: where a journalist stands on a ticketed show.
type PressLiveAccess struct {
	EventID         string  `json:"event_id"`
	Verified        bool    `json:"verified"`
	State           string  `json:"state"`
	CanRequest      bool    `json:"can_request"`
	AccreditationID *string `json:"accreditation_id"`
	PassCode        *string `json:"pass_code"`
	DecisionNote    string  `json:"decision_note"`
}

// PressLiveAccess reads the caller's press access to a ticketed live stream: a verified journalist with an approved pass is admitted.
func (s *Services) PressLiveAccess(ctx context.Context, p *Principal, liveID string) (*PressLiveAccess, error) {
	var out *PressLiveAccess
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		if err := requirePress(ctx, tx, p); err != nil {
			return err
		}
		row, _, err := s.liveFor(ctx, tx, p, liveID)
		if err != nil {
			return err
		}
		facts, err := repository.LiveScaleOf(ctx, tx, []string{row.ID})
		if err != nil {
			return err
		}
		if facts[row.ID].Access != "ticketed" || row.EventID == nil {
			return repository.ErrNotFound
		}
		e, err := s.loadEvent(ctx, tx, p, *row.EventID, false)
		if err != nil {
			return err
		}
		press, err := repository.PressByAccount(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		out = &PressLiveAccess{EventID: e.ID, Verified: press.Verification.Badge, State: "none"}
		acc, err := repository.AccreditationFor(ctx, tx, e.ID, p.AccountID)
		switch {
		case err == nil:
			out.State, out.AccreditationID, out.DecisionNote = acc.State, &acc.ID, acc.DecisionNote
			if acc.State == "approved" {
				out.PassCode = acc.PassCode
			}
		case !errors.Is(err, repository.ErrNotFound):
			return err
		}
		open := s.openForPress(e) == nil && !ownsEvent(e, p)
		out.CanRequest = out.Verified && open && (out.State == "none" || out.State == "declined" || out.State == "withdrawn")
		return nil
	})
	return out, err
}
