package service

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// takePublicRead counts one anonymous read against the caller's source: the
// share link is open to anyone, so it is limited by address, not account.
func (s *Services) takePublicRead(ctx context.Context, source string) error {
	rule := ratelimit.Rule{Name: "public_read", Max: int64(s.Config.Limits.PublicReadsPerMin), Window: time.Minute}
	if ok, wait := s.Limiter.Take(ctx, "public:"+source, 1, rule); !ok {
		return rateLimited(wait, "Too many requests; try again shortly")
	}
	return nil
}

// PublicPostOrReel is GET /posts/{id} for a reader who is not signed in: the
// same answer as PostOrReel for a post anyone may read, and not_found for any
// other. It runs in an anonymous read-only transaction and never carries a
// viewer's state.
func (s *Services) PublicPostOrReel(ctx context.Context, source, id string) (any, error) {
	if err := s.takePublicRead(ctx, source); err != nil {
		return nil, err
	}
	if !validUUID(id) {
		return nil, repository.ErrNotFound
	}
	var item *model.FeedItem
	var reel *model.Reel
	err := s.DB.AsAnonymous(ctx, func(tx pgx.Tx) error {
		kind, err := repository.PublicPostKind(ctx, tx, id)
		if err != nil {
			return err
		}
		if kind != "image" {
			reel, err = repository.GetReel(ctx, tx, repository.AnonymousViewer, id)
			return err
		}
		post, err := repository.GetPost(ctx, tx, repository.AnonymousViewer, id, nil)
		if err != nil {
			return err
		}
		meta, err := repository.FeedMetaFor(ctx, tx, repository.AnonymousViewer, []string{id})
		m := meta[id]
		item = &model.FeedItem{Post: *post, Kind: kind, ViewCount: m.ViewCount, RepostCount: m.RepostCount}
		return err
	})
	if err != nil {
		return nil, err
	}
	if item != nil {
		item.Liked, item.Saved, item.Reposted = false, false, false
		s.signPosts(ctx, []model.Post{item.Post}) // Media shares the backing array
		return item, nil
	}
	reel.Liked, reel.Saved, reel.Reposted = false, false, false
	reels := []model.Reel{*reel}
	s.signReels(ctx, reels)
	return &reels[0], nil
}

// PublicComments is GET /posts/{id}/comments for a reader who is not signed
// in: the thread of a post anyone may read, with no comment liked.
func (s *Services) PublicComments(ctx context.Context, source, postID string, pg Paging) (any, error) {
	if err := s.takePublicRead(ctx, source); err != nil {
		return nil, err
	}
	if !validUUID(postID) {
		return nil, repository.ErrNotFound
	}
	var list []model.Comment
	err := s.DB.AsAnonymous(ctx, func(tx pgx.Tx) error {
		if _, err := repository.PublicPostKind(ctx, tx, postID); err != nil {
			return err
		}
		var err error
		list, err = repository.ListComments(ctx, tx, repository.AnonymousViewer, postID, pg.Offset, pg.Limit+1)
		return err
	})
	for i := range list {
		list[i].Liked = false
	}
	return page(list, pg), err
}
