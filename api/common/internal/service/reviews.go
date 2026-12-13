package service

import (
	"context"
	"fmt"
	"strconv"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// Reviews (R48): after delivery the shopper who paid rates the order from 1
// to 5 with words and up to three photos, once; the designer answers once.
const (
	maxReviewPhotos = 3
	maxReviewText   = 1000
	reviewsPerHour  = 10
)

// reviewPhotoPath is where a review's photo lives once it is confirmed: with
// the order's other attachments, which the same orphan sweep keeps while a
// media row points at them.
func (s *Services) reviewPhotoPath(orderID, mediaID string) string {
	return fmt.Sprintf("%s/attachments/%s/%s.jpg", s.Store.Prefix(), orderID, mediaID)
}

// StartReviewPhoto reserves an upload for a review photo through the existing
// upload path (the same gate and moderation as a thread attachment); only the
// shopper of a delivered order may.
func (s *Services) StartReviewPhoto(ctx context.Context, p *Principal, id string, count int) (*model.MediaBatch, error) {
	if count == 0 {
		count = 1
	}
	if count < 1 || count > maxReviewPhotos {
		return nil, invalid("A review takes up to 3 photos")
	}
	if err := s.as(ctx, p, func(tx pgx.Tx) error {
		o, err := repository.GetOrder(ctx, tx, id)
		if err != nil {
			return err
		}
		return reviewable(o, p)
	}); err != nil {
		return nil, err
	}
	return s.startBatch(ctx, p, "attachment", &id, count)
}

// reviewable says who may review an order: its shopper, once it is delivered,
// with a payment that was taken and never refunded in full, and not twice.
func reviewable(o *repository.OrderRow, p *Principal) error {
	if o.CustomerAccountID != p.AccountID {
		return repository.ErrNotFound
	}
	if o.Status != "delivered" {
		return conflict("not_delivered", "You can review an order once it is delivered")
	}
	if o.Payment == nil || (o.Payment.State != "held" && o.Payment.State != "released") {
		return conflict("not_a_buyer", "Only a shopper who paid for the order can review it")
	}
	if o.Reviewed {
		return conflict("already_reviewed", "You already reviewed this order")
	}
	return nil
}

// CreateReview stores the shopper's review of a delivered order.
func (s *Services) CreateReview(ctx context.Context, p *Principal, orderID string, rating int, body string, photoIDs []string) (*model.Review, error) {
	body = strings.TrimSpace(body)
	if rating < 1 || rating > 5 {
		return nil, invalid("rating must be from 1 to 5")
	}
	if n := len([]rune(body)); n < 1 || n > maxReviewText {
		return nil, invalid("Write 1 to 1000 characters about the order")
	}
	if len(photoIDs) > maxReviewPhotos {
		return nil, invalid("A review takes up to 3 photos")
	}
	seen := map[string]bool{}
	for i, id := range photoIDs {
		id = strings.ToLower(strings.TrimSpace(id))
		if !validID(id) || seen[id] {
			return nil, invalid("photo_ids must be distinct photos you uploaded for this order")
		}
		seen[id], photoIDs[i] = true, id
	}
	if err := active(p); err != nil {
		return nil, err
	}
	if err := s.take(ctx, p, ratelimit.Rule{Name: "reviews", Max: reviewsPerHour, Window: time.Hour}); err != nil {
		return nil, err
	}
	var staged []repository.MediaRow // tmp uploads to move into the order's folder
	copied := map[string]bool{}
	var reviewID string
	write := func(tx pgx.Tx) error {
		staged = nil
		o, err := repository.LockOrder(ctx, tx, orderID)
		if err != nil {
			return err
		}
		if err := reviewable(o, p); err != nil {
			return err
		}
		if len(photoIDs) > 0 {
			rows, err := repository.GetMedia(ctx, tx, photoIDs)
			if err != nil {
				return err
			}
			if len(rows) != len(photoIDs) {
				return invalid("photo_ids must be distinct photos you uploaded for this order")
			}
			byID := map[string]repository.MediaRow{}
			for _, m := range rows {
				if m.AccountID != p.AccountID || m.Kind != "attachment" || m.RequestID == nil || *m.RequestID != orderID {
					return invalid("photo_ids must be distinct photos you uploaded for this order")
				}
				byID[m.ID] = m
			}
			for _, id := range photoIDs {
				m := byID[id]
				if m.Stage != "tmp" {
					return invalid("photo_ids must be distinct photos you uploaded for this order")
				}
				if !copied[id] {
					staged = append(staged, m)
					continue
				}
				if err := repository.ConfirmMedia(ctx, tx, id, s.reviewPhotoPath(orderID, id)); err != nil {
					return err
				}
			}
			if len(staged) > 0 {
				return nil // validated only; the copies run outside the transaction
			}
		}
		reviewID, err = repository.InsertReview(ctx, tx, o, rating, body, photoIDs)
		if err != nil {
			if err == repository.ErrConflict {
				return conflict("already_reviewed", "You already reviewed this order")
			}
			return err
		}
		return notify(ctx, tx, note{To: o.DesignerAccountID, Kind: "status_change", PayloadRef: o.ID, RefKind: "request",
			Msg:   say("n.order_rated", "user", o.Customer.Username, "order", o.OrderNumber, "rating", strconv.Itoa(rating)),
			Actor: &model.Actor{Username: o.Customer.Username, AccountID: o.CustomerAccountID}})
	}
	if err := s.as(ctx, p, write); err != nil {
		return nil, err
	}
	if len(staged) > 0 {
		var dsts []string
		pending := staged // the second pass resets staged
		for _, m := range pending {
			dst := s.reviewPhotoPath(orderID, m.ID)
			if err := s.Store.Copy(ctx, m.Key, dst); err != nil {
				s.dropUnreferenced(ctx, dsts...)
				return nil, err
			}
			dsts = append(dsts, dst)
			copied[m.ID] = true
		}
		if err := s.as(ctx, p, write); err != nil {
			s.dropUnreferenced(ctx, dsts...)
			return nil, err
		}
		for _, m := range pending {
			_ = s.Store.Delete(ctx, m.Key)
		}
	}
	return s.reviewByID(ctx, p, reviewID)
}

func (s *Services) reviewByID(ctx context.Context, p *Principal, id string) (*model.Review, error) {
	var row *repository.ReviewRow
	if err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		row, err = repository.GetReview(ctx, tx, id)
		return err
	}); err != nil {
		return nil, err
	}
	return s.reviewOut(ctx, p, row), nil
}

// reviewOut signs the photos and tells the viewer which review is theirs.
func (s *Services) reviewOut(ctx context.Context, p *Principal, r *repository.ReviewRow) *model.Review {
	url := s.mediaURL(ctx)
	for i := range r.Photos {
		r.Photos[i].URL = url(r.PhotoObj[i])
	}
	r.Mine = r.ReviewerAccountID == p.AccountID
	r.CanReply = r.DesignerAccountID == p.AccountID && r.Reply == nil
	return &r.Review
}

// ReplyToReview is the designer's one answer to a review of their order.
func (s *Services) ReplyToReview(ctx context.Context, p *Principal, id, body string) (*model.Review, error) {
	body = strings.TrimSpace(body)
	if n := len([]rune(body)); n < 1 || n > maxReviewText {
		return nil, invalid("Write 1 to 1000 characters in reply")
	}
	if err := active(p); err != nil {
		return nil, err
	}
	if err := s.take(ctx, p, ratelimit.Rule{Name: "review_replies", Max: reviewsPerHour, Window: time.Hour}); err != nil {
		return nil, err
	}
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		r, err := repository.GetReview(ctx, tx, id)
		if err != nil {
			return err
		}
		if r.DesignerAccountID != p.AccountID {
			return repository.ErrNotFound
		}
		if r.Reply != nil {
			return conflict("already_replied", "You already replied to this review")
		}
		done, err := repository.ReplyToReview(ctx, tx, id, p.AccountID, body)
		if err != nil {
			return err
		}
		if !done {
			return conflict("already_replied", "This review can't take a reply")
		}
		return notify(ctx, tx, note{To: r.ReviewerAccountID, Kind: "status_change", PayloadRef: *r.OrderID, RefKind: "request",
			Msg: say("n.review_replied"), Actor: &model.Actor{Username: p.Username, AccountID: p.AccountID}})
	})
	if err != nil {
		return nil, err
	}
	return s.reviewByID(ctx, p, id)
}

// DesignerReviews lists the reviews on a designer's profile, with their average and count.
func (s *Services) DesignerReviews(ctx context.Context, p *Principal, username string, pg Paging) (*model.ReviewPage, error) {
	var scope repository.ReviewScope
	return s.reviewPage(ctx, p, pg, func(tx pgx.Tx) error {
		d, err := repository.DesignerByUsername(ctx, tx, username)
		if err != nil {
			return err
		}
		if err := hidden(repository.Blocked(ctx, tx, p.AccountID, d.AccountID)); err != nil {
			return err
		}
		scope.DesignerID = d.ID
		return nil
	}, &scope)
}

// PostReviews lists the reviews of orders placed from one look.
func (s *Services) PostReviews(ctx context.Context, p *Principal, postID string, pg Paging) (*model.ReviewPage, error) {
	var scope repository.ReviewScope
	return s.reviewPage(ctx, p, pg, func(tx pgx.Tx) error {
		ok, err := repository.PostVisible(ctx, tx, p.AccountID, postID)
		if err != nil {
			return err
		}
		if !ok {
			return repository.ErrNotFound
		}
		scope.PostID = strings.ToLower(postID)
		return nil
	}, &scope)
}

func (s *Services) reviewPage(ctx context.Context, p *Principal, pg Paging, resolve func(pgx.Tx) error, scope *repository.ReviewScope) (*model.ReviewPage, error) {
	var rows []repository.ReviewRow
	out := &model.ReviewPage{}
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		if err = resolve(tx); err != nil {
			return err
		}
		if out.Summary, err = repository.RatingOf(ctx, tx, *scope); err != nil {
			return err
		}
		rows, err = repository.ListReviews(ctx, tx, *scope, p.AccountID, pg.Offset, pg.Limit+1)
		return err
	})
	if err != nil {
		return nil, err
	}
	pageOf := page(rows, pg)
	out.NextCursor = pageOf.NextCursor
	out.Items = []model.Review{}
	for i := range pageOf.Items {
		out.Items = append(out.Items, *s.reviewOut(ctx, p, &pageOf.Items[i]))
	}
	return out, nil
}

// OrderReview is the review an order carries, for the one-order read.
func (s *Services) orderReview(ctx context.Context, p *Principal, o *repository.OrderRow) (*model.Review, error) {
	if !o.Reviewed {
		return nil, nil
	}
	var row *repository.ReviewRow
	if err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		row, err = repository.ReviewOfOrder(ctx, tx, o.ID)
		return err
	}); err != nil {
		return nil, err
	}
	return s.reviewOut(ctx, p, row), nil
}
