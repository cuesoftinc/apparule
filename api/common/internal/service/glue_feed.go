package service

import (
	"context"
	"encoding/base64"
	"encoding/json"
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
	// The organic page is cached per viewer (N280); the sponsored cards are chosen, counted and signed on every
	// request below, never cached.
	params := tab + "|" + cursor + "|" + strconv.Itoa(limit)
	look := s.ReadCache.Get(ctx, "feed", p.AccountID, params)
	var cached feedPage
	if look.Hit && json.Unmarshal(look.Body, &cached) == nil {
		out = model.Page[model.FeedItem]{Items: cached.Items, NextCursor: cached.Next}
		offset := cached.Offset
		return s.withSponsored(ctx, p, out, offset), nil
	}
	out, offset, err := s.organicFeed(ctx, p, tab, cursor, limit)
	if err != nil {
		return out, err
	}
	if look.Usable() {
		if b, err := json.Marshal(feedPage{Items: out.Items, Next: out.NextCursor, Offset: offset}); err == nil {
			s.ReadCache.Put(ctx, look, feedTTL, b)
		}
	}
	return s.withSponsored(ctx, p, out, offset), nil
}

// feedTTL is how long a viewer's feed page is reused: the rank is frozen for the cursor's 24 h anyway, so this only
// bounds how stale other people's like and comment counts and a new post's arrival can be; the viewer's own likes,
// saves and Not interested, and every post, profile, follow, block and moderation write, drop it at once.
const feedTTL = 30 * time.Second

// feedPage is what the cache keeps of one organic feed page, signed and before the sponsored cards.
type feedPage struct {
	Items  []model.FeedItem `json:"items"`
	Next   *string          `json:"next"`
	Offset int              `json:"offset"`
}

// withSponsored interleaves the sponsored cards the slotter picks for this request after the organic page.
func (s *Services) withSponsored(ctx context.Context, p *Principal, out model.Page[model.FeedItem], offset int) model.Page[model.FeedItem] {
	organic := len(out.Items)
	if organic > 0 && !p.Minor() && s.Slotter != nil {
		if sponsored, err := s.Slotter.Slot(ctx, p, "feed", organic); err == nil && len(sponsored) > 0 {
			out.Items = interleave(out.Items, sponsored, offset)
		}
	}
	if out.Items == nil {
		out.Items = []model.FeedItem{}
	}
	return out
}

// organicFeed reads one page of the feed from the database, signed, and the offset it starts at.
func (s *Services) organicFeed(ctx context.Context, p *Principal, tab, cursor string, limit int) (model.Page[model.FeedItem], int, error) {
	var out model.Page[model.FeedItem]
	fingerprint := "feed:" + tab
	queueRank := func(b *pgx.Batch, out *[]string) {
		if tab == FeedFollowing {
			repository.QueueFollowingIDs(b, out, p.AccountID, rankDepth)
		} else {
			repository.QueueForYouIDs(b, out, p.AccountID, rankDepth)
		}
	}
	offset := 0
	// One connection, two round trips: the ranking (or the cursor's frozen one), then the snapshot it is frozen in
	// with the page's cards (N250: each statement on its own was a round trip of about 39 ms).
	err := s.DB.AccountPipeline(ctx, p.AccountID, func(pl *repository.Pipeline) error {
		var ids, ranked []string
		cursorID, found := "", false
		if raw, err := base64.RawURLEncoding.DecodeString(cursor); err == nil && cursor != "" {
			if id, off, ok := strings.Cut(string(raw), ":"); ok {
				if n, err := strconv.Atoi(off); err == nil && n >= 0 {
					cursorID, offset = id, n
				}
			}
		}
		if err := pl.Send(ctx, func(b *pgx.Batch) {
			if cursorID != "" {
				repository.QueueLoadSnapshot(b, &ids, &found, cursorID, p.AccountID, fingerprint)
			} else {
				queueRank(b, &ranked)
			}
		}); err != nil {
			return err
		}
		if cursorID != "" && !found {
			// The cursor's snapshot is gone: rank again from the top.
			if err := pl.Send(ctx, func(b *pgx.Batch) { queueRank(b, &ranked) }); err != nil {
				return err
			}
		}
		snapshotID := cursorID
		if !found {
			snapshotID, ids, offset = "", ranked, 0
		}
		end := min(offset+limit, len(ids))
		if offset > end {
			offset = end
		}
		var items func() []model.FeedItem
		if err := pl.Send(ctx, func(b *pgx.Batch) {
			if snapshotID == "" {
				repository.QueueSaveSnapshot(b, &snapshotID, p.AccountID, fingerprint, ids)
			}
			items = s.queueFeedItems(b, p, ids[offset:end], tab == FeedFollowing)
		}); err != nil {
			return err
		}
		out.Items = items()
		if end < len(ids) {
			next := base64.RawURLEncoding.EncodeToString([]byte(fmt.Sprintf("%s:%d", snapshotID, end)))
			out.NextCursor = &next
		}
		return nil
	})
	if err != nil {
		return out, 0, err
	}
	s.signFeedItems(ctx, out.Items)
	return out, offset, nil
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
	return feedCards(posts, meta, by), nil
}

// queueFeedItems is feedItems for ids not yet filtered by Not interested, queued on one batch: every read is keyed
// by ids, and the cards are built, without the posts the viewer said Not interested in, once the batch has run.
func (s *Services) queueFeedItems(b *pgx.Batch, p *Principal, ids []string, attribute bool) func() []model.FeedItem {
	if len(ids) == 0 {
		return func() []model.FeedItem { return nil }
	}
	visible := repository.QueueNotInterested(b, p.AccountID, ids)
	posts := repository.QueuePostsByIDs(b, p.AccountID, ids, nil)
	var meta map[string]repository.FeedMeta
	repository.QueueFeedMeta(b, &meta, p.AccountID, ids)
	var by map[string]*model.RepostedBy
	if attribute {
		repository.QueueRepostedByFollowed(b, &by, p.AccountID, ids)
	}
	return func() []model.FeedItem {
		keep := map[string]bool{}
		for _, id := range visible() {
			keep[id] = true
		}
		var shown []model.Post
		for _, post := range posts() {
			if keep[post.ID] {
				shown = append(shown, post)
			}
		}
		return feedCards(shown, meta, by)
	}
}

// feedCards puts each post's feed columns and attribution on its card.
func feedCards(posts []model.Post, meta map[string]repository.FeedMeta, by map[string]*model.RepostedBy) []model.FeedItem {
	if len(posts) == 0 {
		return nil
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
	return out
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
