package service

import (
	"context"
	"net/http"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// UnderReview is GET /me/under-review: the caller's own items held back for a person to check.
func (s *Services) UnderReview(ctx context.Context, p *Principal) (model.Page[model.UnderReviewItem], error) {
	var items []model.UnderReviewItem
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		items, err = repository.UnderReviewOf(ctx, tx, p.AccountID)
		return err
	})
	if err != nil {
		return model.Page[model.UnderReviewItem]{Items: []model.UnderReviewItem{}}, err
	}
	for i := range items {
		if items[i].ThumbKey == nil || *items[i].ThumbKey == "" {
			continue
		}
		url, err := s.Store.SignedURL(ctx, *items[i].ThumbKey, mediaTTL)
		if err != nil {
			return model.Page[model.UnderReviewItem]{Items: []model.UnderReviewItem{}}, err
		}
		items[i].ThumbURL = &url
	}
	return model.Page[model.UnderReviewItem]{Items: items}, nil
}

// UnderReviewItem is GET /me/under-review/{id}: one of the caller's items, or
// not_found for anyone else's (a stranger learns nothing about an item).
func (s *Services) UnderReviewItem(ctx context.Context, p *Principal, id string) (*model.UnderReviewItem, error) {
	page, err := s.UnderReview(ctx, p)
	if err != nil {
		return nil, err
	}
	id = strings.ToLower(strings.TrimSpace(id))
	for i := range page.Items {
		if page.Items[i].ID == id {
			return &page.Items[i], nil
		}
	}
	return nil, repository.ErrNotFound
}

// AskRestrictionReview is POST /me/restriction/review: a restricted account asks
// staff to look at the restriction again. Asking twice is the same ask.
func (s *Services) AskRestrictionReview(ctx context.Context, p *Principal) (*model.RestrictionReview, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	var out *model.RestrictionReview
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		acc, err := repository.GetAccount(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		if acc.MessagingRestrictedUntil == nil {
			return newErr(http.StatusConflict, "not_restricted", "Messaging is not restricted on this account")
		}
		if at, err := repository.OpenRestrictionAppeal(ctx, tx, p.AccountID); err != nil || at != nil {
			if err == nil {
				out = &model.RestrictionReview{Status: "in_review", AskedAt: *at}
			}
			return err
		}
		detail := "Asked for a review of the messaging restriction until " + acc.MessagingRestrictedUntil.UTC().Format("2 Jan 2006")
		err = repository.Bypass(ctx, tx, func() error {
			_, err := repository.InsertReportAt(ctx, tx, repository.NewReport{Kind: "account", SubjectID: p.AccountID, Reason: "appeal",
				Detail: &detail, Preview: model.ReportPreview{Text: acc.DisplayName, AuthorUsername: &acc.Username},
				DueAt: repository.DueAt("appeal", s.Now())})
			return err
		})
		out = &model.RestrictionReview{Status: "in_review", AskedAt: time.Now().UTC()}
		return err
	})
	return out, err
}
