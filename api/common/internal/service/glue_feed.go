package service

import (
	"context"
	"encoding/base64"
	"fmt"
	"strconv"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// Slotter is the ads domain's seam into the feed (api.md §2.11): the feed only
// interleaves what it returns and never decides an ad. It fails closed: an
// error, or a viewer it will not serve, is no sponsored cards.
type Slotter interface {
	Slot(ctx context.Context, viewer *Principal, placement string, organicCount int) ([]model.FeedItem, error)
}

const (
	FeedFollowing = "following"
	FeedForYou    = "for_you"

	// A sponsored card follows the 3rd organic card and then every 5th (D77).
	firstSponsoredAfter = 3
	sponsoredEvery      = 5
)

// sponsoredSlots is how many sponsored cards belong in the page of n organic
// cards that starts after offset organic cards, and the organic count each
// follows (relative to the page).
func sponsoredSlots(offset, n int) []int {
	var out []int
	for k := firstSponsoredAfter; k <= offset+n; k += sponsoredEvery {
		if k > offset {
			out = append(out, k-offset)
		}
	}
	return out
}

// interleave places each sponsored card after the organic card its slot names.
func interleave(organic, sponsored []model.FeedItem, offset int) []model.FeedItem {
	slots := sponsoredSlots(offset, len(organic))
	out := make([]model.FeedItem, 0, len(organic)+len(slots))
	next := 0
	for i, it := range organic {
		out = append(out, it)
		if next < len(slots) && next < len(sponsored) && slots[next] == i+1 {
			out = append(out, sponsored[next])
			next++
		}
	}
	return out
}

// Feed serves GET /feed. The rank is frozen at the first page for the cursor's
// 24 h life (api.md §5); engagement, attribution and sponsored cards stay live.
// Following carries followed designers' posts and Reels plus what they
// reposted; For You (the default) never carries a repost.
func (s *Services) Feed(ctx context.Context, p *Principal, tab, cursor string, limit int) (model.Page[model.FeedItem], error) {
	if tab == "" {
		tab = FeedForYou
	}
	var out model.Page[model.FeedItem]
	if tab != FeedFollowing && tab != FeedForYou {
		return out, invalid("tab must be following or for_you")
	}
	offset := 0
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		snapshotID, ids := "", []string(nil)
		if raw, err := base64.RawURLEncoding.DecodeString(cursor); err == nil && cursor != "" {
			if id, off, ok := strings.Cut(string(raw), ":"); ok {
				if n, err := strconv.Atoi(off); err == nil && n >= 0 {
					if list, err := repository.LoadSnapshot(ctx, tx, id, p.AccountID, "feed:"+tab); err == nil {
						snapshotID, offset, ids = id, n, list
					}
				}
			}
		}
		if snapshotID == "" {
			rank := repository.ForYouIDs
			if tab == FeedFollowing {
				rank = repository.FollowingIDs
			}
			list, err := rank(ctx, tx, p.AccountID, rankDepth)
			if err != nil {
				return err
			}
			if snapshotID, err = repository.SaveSnapshot(ctx, tx, p.AccountID, "feed:"+tab, list); err != nil {
				return err
			}
			ids, offset = list, 0
		}
		end := min(offset+limit, len(ids))
		if offset > end {
			offset = end
		}
		visibleIDs, err := repository.WithoutNotInterested(ctx, tx, p.AccountID, ids[offset:end])
		if err != nil {
			return err
		}
		items, err := s.feedItems(ctx, tx, p, visibleIDs, tab == FeedFollowing)
		if err != nil {
			return err
		}
		out.Items = items
		if end < len(ids) {
			next := base64.RawURLEncoding.EncodeToString([]byte(fmt.Sprintf("%s:%d", snapshotID, end)))
			out.NextCursor = &next
		}
		return nil
	})
	if err != nil {
		return out, err
	}
	s.signFeedItems(ctx, out.Items)
	organic := len(out.Items)
	if organic > 0 && !p.Minor() && s.Slotter != nil {
		if sponsored, err := s.Slotter.Slot(ctx, p, "feed", organic); err == nil && len(sponsored) > 0 {
			out.Items = interleave(out.Items, sponsored, offset)
		}
	}
	if out.Items == nil {
		out.Items = []model.FeedItem{}
	}
	return out, nil
}

// feedItems builds the cards for ids in order: the post, its Reel columns, the
// viewer's repost state and, on Following, who reposted it.
func (s *Services) feedItems(ctx context.Context, tx pgx.Tx, p *Principal, ids []string, attribute bool) ([]model.FeedItem, error) {
	if len(ids) == 0 {
		return nil, nil
	}
	posts, err := repository.PostsByIDs(ctx, tx, p.AccountID, ids, nil)
	if err != nil {
		return nil, err
	}
	shown := make([]string, len(posts))
	for i, post := range posts {
		shown[i] = post.ID
	}
	meta, err := repository.FeedMetaFor(ctx, tx, p.AccountID, shown)
	if err != nil {
		return nil, err
	}
	var by map[string]*model.RepostedBy
	if attribute {
		if by, err = repository.RepostedByFollowed(ctx, tx, p.AccountID, shown); err != nil {
			return nil, err
		}
	}
	out := make([]model.FeedItem, len(posts))
	for i, post := range posts {
		m := meta[post.ID]
		out[i] = model.FeedItem{Post: post, Kind: m.Kind, DurationMS: m.DurationMS, ViewCount: m.ViewCount,
			RepostCount: m.RepostCount, Reposted: m.Reposted, RepostedBy: by[post.ID], PosterKey: m.PosterKey}
		if m.Kind != "image" {
			out[i].Playback = &model.Playback{State: m.State}
			if m.State == "ready" && m.HLSPrefix != nil {
				out[i].ManifestKey = *m.HLSPrefix + "master.m3u8"
			}
		}
	}
	return out, nil
}

// signFeedItems signs the image keys and a ready Reel's playlist the reads
// left in place, after the transaction has closed: a feed Reel card plays
// inline, so it needs the playlist as the Reels player does.
func (s *Services) signFeedItems(ctx context.Context, items []model.FeedItem) {
	var media []*model.PostMedia
	for i := range items {
		for j := range items[i].Media {
			media = append(media, &items[i].Media[j])
		}
	}
	s.signPostMedia(ctx, media)
	for i := range items {
		if items[i].Playback != nil {
			if poster := s.thumb(ctx, items[i].PosterKey); poster != nil {
				items[i].Playback.PosterURL = *poster
			}
			if u, ok := s.reelManifestURL(ctx, items[i].ManifestKey); ok {
				items[i].Playback.ManifestURL = u
			}
		}
	}
}

// ── Reposts (C43) ───────────────────────────────────────────────────────

// SetRepost is the idempotent toggle on a post or a ready Reel the caller may
// see; anything else is not_found, as for a block.
func (s *Services) SetRepost(ctx context.Context, p *Principal, postID string, on bool) (model.RepostState, error) {
	var out model.RepostState
	if err := active(p); err != nil {
		return out, err
	}
	if err := s.take(ctx, p, ratelimit.Rule{Name: "social", Max: int64(s.Config.Limits.SocialPerMin), Window: time.Minute}); err != nil {
		return out, err
	}
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		if err := repository.RepostablePost(ctx, tx, p.AccountID, postID); err != nil {
			return err
		}
		var err error
		out, err = repository.SetRepost(ctx, tx, postID, p.AccountID, on)
		return err
	})
	return out, err
}

func encodeRepostCursor(at time.Time, postID string) string {
	return base64.RawURLEncoding.EncodeToString([]byte(strconv.FormatInt(at.UnixMicro(), 10) + ":" + postID))
}

func decodeRepostCursor(cursor string) *repository.RepostCursor {
	raw, err := base64.RawURLEncoding.DecodeString(cursor)
	if err != nil {
		return nil
	}
	micro, id, ok := strings.Cut(string(raw), ":")
	n, perr := strconv.ParseInt(micro, 10, 64)
	if !ok || perr != nil || !repository.IsUUID(id) {
		return nil
	}
	return &repository.RepostCursor{At: time.UnixMicro(n), PostID: id}
}

// Reposts is the Reposts tab: what the account reposted, newest first. It
// follows the profile rule (a missing, suspended or blocked profile is not
// found) and shows only what the viewer may see.
func (s *Services) Reposts(ctx context.Context, p *Principal, username, cursor string, limit int) (model.Page[model.FeedItem], error) {
	out := model.Page[model.FeedItem]{Items: []model.FeedItem{}}
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		accountID, _, err := visibleProfile(ctx, tx, p, username)
		if err != nil {
			return err
		}
		ids, times, err := repository.RepostedIDs(ctx, tx, p.AccountID, accountID, decodeRepostCursor(cursor), limit+1)
		if err != nil {
			return err
		}
		more := len(ids) > limit
		if more {
			ids, times = ids[:limit], times[:limit]
		}
		items, err := s.feedItems(ctx, tx, p, ids, false)
		if err != nil {
			return err
		}
		if items != nil {
			out.Items = items
		}
		if more {
			next := encodeRepostCursor(times[len(times)-1], ids[len(ids)-1])
			out.NextCursor = &next
		}
		return nil
	})
	s.signFeedItems(ctx, out.Items)
	return out, err
}

// Tagged is the Tagged tab: the looks designers tagged the account in, newest
// first, under the same profile and visibility rules as the Reposts tab.
func (s *Services) Tagged(ctx context.Context, p *Principal, username, cursor string, limit int) (model.Page[model.FeedItem], error) {
	return s.taggedPage(ctx, p, username, cursor, limit, false)
}

// ModelTaggedPosts is GET /models/{username}/tagged-posts: the looks that tag the model as wearing them.
func (s *Services) ModelTaggedPosts(ctx context.Context, p *Principal, username, cursor string, limit int) (model.Page[model.FeedItem], error) {
	return s.taggedPage(ctx, p, username, cursor, limit, true)
}

func (s *Services) taggedPage(ctx context.Context, p *Principal, username, cursor string, limit int, modelOnly bool) (model.Page[model.FeedItem], error) {
	out := model.Page[model.FeedItem]{Items: []model.FeedItem{}}
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		accountID, _, err := visibleProfile(ctx, tx, p, username)
		if err != nil {
			return err
		}
		if modelOnly {
			if err := s.modelShown(ctx, tx, p, accountID); err != nil {
				return err
			}
		}
		tagged := repository.TaggedIDs
		if modelOnly {
			tagged = repository.TaggedModelIDs
		}
		ids, times, err := tagged(ctx, tx, p.AccountID, accountID, decodeRepostCursor(cursor), limit+1)
		if err != nil {
			return err
		}
		more := len(ids) > limit
		if more {
			ids, times = ids[:limit], times[:limit]
		}
		items, err := s.feedItems(ctx, tx, p, ids, false)
		if err != nil {
			return err
		}
		if items != nil {
			out.Items = items
		}
		if more {
			next := encodeRepostCursor(times[len(times)-1], ids[len(ids)-1])
			out.NextCursor = &next
		}
		return nil
	})
	s.signFeedItems(ctx, out.Items)
	return out, err
}

// UntagSelf is DELETE /posts/{id}/tags/me: a tagged account takes its own tag off.
func (s *Services) UntagSelf(ctx context.Context, p *Principal, postID string) error {
	if !repository.IsUUID(postID) {
		return repository.ErrNotFound
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		ok, err := repository.UntagSelf(ctx, tx, postID, p.AccountID)
		if err == nil && !ok {
			return repository.ErrNotFound
		}
		return err
	})
}

// BlockedAccounts is GET /blocks.
func (s *Services) BlockedAccounts(ctx context.Context, p *Principal, pg Paging) (any, error) {
	var list []model.BlockedAccount
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		var err error
		list, err = repository.BlockedBy(ctx, tx, p.AccountID, pg.Offset, pg.Limit+1)
		return err
	})
	return page(list, pg), err
}
