package service

import (
	"context"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

const maxModelTags = 5

// SetModelTags is PUT /posts/{id}/model-tags: the look's designer replaces the models tagged on it.
func (s *Services) SetModelTags(ctx context.Context, p *Principal, postID string, usernames []string) (*model.Post, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if !validUUID(postID) {
		return nil, repository.ErrNotFound
	}
	seen := map[string]bool{}
	var names []string
	for _, n := range usernames {
		n = strings.ToLower(strings.TrimPrefix(strings.TrimSpace(n), "@"))
		if n != "" && !seen[n] {
			seen[n] = true
			names = append(names, n)
		}
	}
	if len(names) > maxModelTags {
		return nil, invalid("A look tags at most 5 models")
	}
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		designerID, _, err := repository.PostOwner(ctx, tx, postID)
		if err != nil {
			return err
		}
		if p.DesignerID == nil || *p.DesignerID != designerID {
			return forbiddenReason("author_only", "Only the designer who posted a look can tag models in it", nil)
		}
		accounts := []string{}
		for _, name := range names {
			person, band, held, err := repository.PersonByUsername(ctx, tx, name)
			if err == repository.ErrNotFound {
				return invalid("@" + name + " isn't a model")
			}
			if err != nil {
				return err
			}
			if isModel, err := repository.HoldsRole(ctx, tx, person.ID, repository.RoleModel); err != nil {
				return err
			} else if !isModel {
				return invalid("@" + name + " isn't a model")
			}
			switch {
			case person.ID == p.AccountID:
				return invalid("You can't tag yourself")
			case band != repository.AgeBand18Plus || held:
				return invalid("@" + name + " can't be tagged")
			}
			if blocked, err := repository.Blocked(ctx, tx, p.AccountID, person.ID); err != nil {
				return err
			} else if blocked {
				return invalid("@" + name + " can't be tagged")
			}
			accounts = append(accounts, person.ID)
		}
		return repository.SetModelTags(ctx, tx, postID, p.AccountID, accounts)
	})
	if err != nil {
		return nil, err
	}
	return s.Post(ctx, p, postID)
}

// UntagModelSelf is DELETE /posts/{id}/model-tags/me: a tagged model takes its own tag off.
func (s *Services) UntagModelSelf(ctx context.Context, p *Principal, postID string) error {
	if !validUUID(postID) {
		return repository.ErrNotFound
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		ok, err := repository.UntagModelSelf(ctx, tx, postID, p.AccountID)
		if err == nil && !ok {
			return repository.ErrNotFound
		}
		return err
	})
}
