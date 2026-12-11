package service

import (
	"context"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// RolesOut is the answer of PUT and DELETE /me/roles/{role}.
type RolesOut struct {
	Roles []string `json:"roles"`
}

// SetRole is PUT and DELETE /me/roles/{role}: the organiser (18 and over) and model roles.
func (s *Services) SetRole(ctx context.Context, p *Principal, role string, on bool) (*RolesOut, error) {
	if role != repository.RoleOrganiser && role != repository.RoleModel {
		return nil, invalid("role must be organiser or model")
	}
	if err := active(p); err != nil {
		return nil, err
	}
	var out RolesOut
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		if on && role == repository.RoleOrganiser {
			band, err := repository.AgeBand(ctx, tx, p.AccountID)
			if err != nil {
				return err
			}
			if band != repository.AgeBand18Plus {
				return forbiddenReason("age_band", "Organiser accounts are for people aged 18 and over", nil)
			}
		}
		if err := repository.SetRole(ctx, tx, p.AccountID, role, on); err != nil {
			return err
		}
		var err error
		out.Roles, err = repository.RolesOf(ctx, tx, p.AccountID)
		return err
	})
	if err != nil {
		return nil, err
	}
	if out.Roles == nil {
		out.Roles = []string{}
	}
	return &out, nil
}
