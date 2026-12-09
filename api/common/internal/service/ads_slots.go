package service

import (
	"context"
	"log/slog"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/ads"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// adsSlotter is the ads domain behind the feed's Slotter seam: the feed
// interleaves what it returns and never decides an ad.
type adsSlotter struct{ s *Services }

// NewAdsSlotter is the feed's Slotter backed by Services.Slot.
func NewAdsSlotter(s *Services) Slotter { return adsSlotter{s} }

// ServeCampaignOf turns a serve id into the campaign it names for the viewer
// that was served it (a report of an ad by serve id).
func (s *Services) ServeCampaignOf(_ context.Context, viewerID, serveID string) (string, error) {
	sv, err := s.Ads.Serve.Parse(serveID)
	if err != nil || sv.ViewerID != viewerID {
		return "", repository.ErrNotFound
	}
	return sv.CampaignID, nil
}

func (a adsSlotter) Slot(ctx context.Context, p *Principal, placement string, organic int) ([]model.FeedItem, error) {
	s := a.s
	cards, err := s.slot(ctx, p.AccountID, placement, sponsoredSlots(0, organic))
	if err != nil || len(cards) == 0 {
		return nil, err
	}
	var posts map[string]model.FeedItem
	if ids := promotedPostIDs(cards); len(ids) > 0 {
		err := s.as(ctx, p, func(tx pgx.Tx) error {
			items, err := s.feedItems(ctx, tx, p, ids, false)
			if err != nil {
				return err
			}
			posts = make(map[string]model.FeedItem, len(items))
			for _, it := range items {
				posts[it.ID] = it
			}
			return nil
		})
		if err == nil {
			for id, it := range posts {
				one := []model.FeedItem{it}
				s.signFeedItems(ctx, one)
				posts[id] = one[0]
			}
		}
		if err != nil {
			slog.WarnContext(ctx, "ads not served: promoted posts unread", "step", "ads.serve", "error", err)
			return nil, nil
		}
	}
	out := make([]model.FeedItem, 0, len(cards))
	for _, c := range cards {
		var it model.FeedItem
		if c.PostID != "" {
			found, ok := posts[c.PostID]
			if !ok {
				continue // a hidden or deleted post is never promoted
			}
			it = found
		} else {
			it = adCreativeCard(c)
		}
		it.Sponsored = sponsoredOf(c)
		out = append(out, it)
	}
	return out, nil
}

func promotedPostIDs(cards []ads.Sponsored) []string {
	var ids []string
	for _, c := range cards {
		if c.PostID != "" {
			ids = append(ids, c.PostID)
		}
	}
	return ids
}

// adCreativeCard is the feed card of a story-ad creative: no post behind it,
// the creative's own picture and headline.
func adCreativeCard(c ads.Sponsored) model.FeedItem {
	media := []model.PostMedia{}
	if c.MediaURL != "" {
		media = append(media, model.PostMedia{URL: c.MediaURL})
	}
	return model.FeedItem{
		Post: model.Post{
			ID: c.CampaignID, Caption: c.Headline, StyleTags: []string{}, Media: media,
			Designer:  model.PostDesigner{ID: c.Advertiser.AccountID, Username: c.Advertiser.Username, DisplayName: c.Advertiser.DisplayName, AvatarURL: c.Advertiser.AvatarURL},
			CreatedAt: time.Now().UTC(),
		},
		Kind: "image",
	}
}

func accountRefOf(a ads.Advertiser) model.AccountRef {
	return model.AccountRef{ID: a.AccountID, Username: a.Username, DisplayName: a.DisplayName, AvatarURL: a.AvatarURL, IsDesigner: true}
}

func sponsoredOf(c ads.Sponsored) *model.Sponsored {
	return &model.Sponsored{ServeID: c.ServeID, Label: c.Label, Advertiser: accountRefOf(c.Advertiser), CTA: c.CTA, ExpiresAt: c.ExpiresAt,
		Kind: c.Kind, PostID: c.PostID, MediaURL: c.MediaURL, Headline: c.Headline}
}

// storyAdGroups are the sponsored groups placed in a page of the tray.
func (s *Services) storyAdGroups(ctx context.Context, p *Principal, organic int) []model.StoryTrayItem {
	if p.Minor() {
		return nil
	}
	cards, err := s.Slot(ctx, p.AccountID, ads.PlacementStory, organic)
	if err != nil {
		return nil
	}
	out := make([]model.StoryTrayItem, 0, len(cards))
	for _, c := range cards {
		out = append(out, model.StoryTrayItem{Account: accountRefOf(c.Advertiser), Unseen: true, LatestAt: time.Now().UTC(), Sponsored: sponsoredOf(c)})
	}
	return out
}

// interleaveStoryAds puts each ad group after every 5th group of the tray (D77).
func interleaveStoryAds(groups, ads []model.StoryTrayItem) []model.StoryTrayItem {
	if len(ads) == 0 {
		return groups
	}
	out := make([]model.StoryTrayItem, 0, len(groups)+len(ads))
	next := 0
	for i, g := range groups {
		out = append(out, g)
		if next < len(ads) && (i+1)%5 == 0 {
			out = append(out, ads[next])
			next++
		}
	}
	return out
}
