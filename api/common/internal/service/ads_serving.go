package service

import (
	"context"
	"log/slog"
	"sort"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/ads"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

const (
	// serveTTL is how long a card's events count (the card is on screen well inside it).
	serveTTL = time.Hour
	// Frequency caps per viewer per campaign per day (D77): the advertiser lowers, never raises.
	feedFrequencyMax  = 3
	storyFrequencyMax = 2
	// A one-minute flush plus a retry covers a minute of events; a claim outlives the token.
	claimTTL = 25 * time.Hour
	// adsPingTimeout: a feed page does not wait longer than this to learn that it carries no ads.
	adsPingTimeout = 300 * time.Millisecond
)

var _ ads.Slotter = (*Services)(nil)

// Slot is the ads.Slotter seam: the sponsored items to interleave into a page
// of organic items. It fails closed (an empty list and a nil error) for every
// reason D77 names, so the feed and the tray never decide ads.
func (s *Services) Slot(ctx context.Context, viewerID, placement string, organicCount int) ([]ads.Sponsored, error) {
	return s.slot(ctx, viewerID, placement, adSlotPositions(organicCount))
}

// slot serves one sponsored item for each of the slots, fewer when fewer
// campaigns are eligible.
func (s *Services) slot(ctx context.Context, viewerID, placement string, slots []int) ([]ads.Sponsored, error) {
	if !adPlacements[placement] || s.Ads.Counters == nil || s.Ads.Serve == nil {
		return nil, nil
	}
	if len(slots) == 0 {
		return nil, nil
	}
	// The counters are checked while the database is read: the two round trips overlap instead of adding up.
	pinged := make(chan error, 1)
	go func() {
		pctx, cancel := context.WithTimeout(ctx, adsPingTimeout)
		defer cancel()
		pinged <- s.Ads.Counters.Ping(pctx)
	}()
	// The viewer's facts and the candidates are read in one round trip (N250).
	viewer, cands, err := repository.ReadAdServing(ctx, s.DB, viewerID, placement, 50)
	if perr := <-pinged; perr != nil {
		slog.WarnContext(ctx, "ads not served: counters unavailable", "step", "ads.serve", "error", perr)
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	// A null band is 13 to 17 (D72): a minor or an unknown age is never served.
	if !viewer.Active || viewer.AgeBand == nil || *viewer.AgeBand != "18_plus" {
		return nil, nil
	}
	now := s.Now()
	type scored struct {
		c   repository.AdCandidate
		lag float64
	}
	var eligible []scored
	for _, c := range cands {
		if !audienceMatches(c.Audience, viewer, c.DesignerID) || dailyCapReached(c, now) {
			continue
		}
		eligible = append(eligible, scored{c, scheduleLag(c.AdCampaignRow, now)})
	}
	// The campaign furthest behind its schedule wins; no bid decides it (D75).
	sort.SliceStable(eligible, func(i, j int) bool { return eligible[i].lag > eligible[j].lag })
	var out []ads.Sponsored
	day := ads.Day(now)
	for _, e := range eligible {
		if len(out) == len(slots) {
			break
		}
		c := e.c
		cap := min(c.FrequencyCap, feedFrequencyMax)
		if placement == ads.PlacementStory {
			cap = min(c.FrequencyCap, storyFrequencyMax)
		}
		n, err := s.Ads.Counters.Frequency(ctx, viewerID, c.ID, placement, day)
		if err != nil {
			slog.WarnContext(ctx, "ads not served: counters unavailable", "step", "ads.serve", "error", err)
			return nil, nil // fails closed
		}
		if n > cap {
			continue
		}
		token, _ := s.Ads.Serve.Issue(c.ID, viewerID, placement, serveTTL, now)
		item := ads.Sponsored{
			ServeID: token, Label: ads.Label, CampaignID: c.ID, ExpiresAt: now.Add(serveTTL), Kind: c.CreativeKind,
			CTA: deref(c.Creative.CTA), Headline: deref(c.Creative.Headline), AfterOrganic: slots[len(out)],
			Advertiser: ads.Advertiser{AccountID: c.AccountID, Username: c.AdvertiserUsername, DisplayName: c.AdvertiserName, AvatarURL: s.thumb(ctx, c.AdvertiserAvatarKey)},
		}
		if c.Creative.PostID != nil {
			item.PostID = *c.Creative.PostID
		}
		if c.MediaKey != nil {
			item.MediaKey = *c.MediaKey
			item.MediaURL = deref(s.thumb(ctx, c.MediaKey))
		}
		out = append(out, item)
	}
	return out, nil
}

// adSlotPositions: one sponsored item for every 5 organic items, never among the first 3.
func adSlotPositions(organic int) []int {
	var out []int
	for at := 5; at <= organic; at += 5 {
		out = append(out, at)
	}
	return out
}

// audienceMatches is targeting on what the product already holds (D78): the
// age band is fixed to 18 and over (checked by the caller); regions come
// from the viewer's profile location, and a viewer with none matches only a
// campaign with no region; followers are the advertiser's follow rows;
// interests are the style tags of what the viewer liked, saved or follows.
func audienceMatches(a model.AdAudience, v *repository.AdViewer, designerID string) bool {
	if len(a.Regions) > 0 && !regionMatch(a.Regions, v.Location) {
		return false
	}
	switch a.Kind {
	case "followers":
		return v.FollowIDs[designerID]
	case "interests":
		if len(a.StyleTags) == 0 {
			return true // regions alone narrow it
		}
		for _, t := range a.StyleTags {
			if v.Tags[strings.ToLower(t)] {
				return true
			}
		}
		return false
	}
	return true
}

func regionMatch(regions []model.AdRegion, loc *model.Location) bool {
	if loc == nil {
		return false
	}
	_, ok := matchedRegion(regions, loc)
	return ok
}

func matchedRegion(regions []model.AdRegion, loc *model.Location) (model.AdRegion, bool) {
	for _, r := range regions {
		if !strings.EqualFold(r.Country, loc.Country) {
			continue
		}
		if r.State != "" && !strings.EqualFold(r.State, loc.State) {
			continue
		}
		if r.City != "" && !strings.EqualFold(r.City, loc.City) {
			continue
		}
		return r, true
	}
	return model.AdRegion{}, false
}

// dailyCapReached compares today's durable impressions at the frozen prices with the daily cap.
func dailyCapReached(c repository.AdCandidate, now time.Time) bool {
	if c.DailyCapMinor == nil || c.CPMMinor == nil {
		return false
	}
	var spend int64
	if c.CPMMinor.Feed != nil {
		spend += c.TodayFeed * *c.CPMMinor.Feed / 1000
	}
	if c.CPMMinor.Story != nil {
		spend += c.TodayStory * *c.CPMMinor.Story / 1000
	}
	return spend >= *c.DailyCapMinor
}

// scheduleLag is how far spend is behind an even pace to the end date.
func scheduleLag(c repository.AdCampaignRow, now time.Time) float64 {
	total := c.EndsAt.Sub(c.StartsAt).Seconds()
	if total <= 0 || c.BudgetMinor <= 0 {
		return 0
	}
	elapsed := min(max(now.Sub(c.StartsAt).Seconds(), 0), total)
	return elapsed/total - float64(c.SpentMinor)/float64(c.BudgetMinor)
}

// ── Events, hide, why ───────────────────────────────────────────────────

// AdEvent is one element of POST /ads/events.
type AdEvent struct {
	ServeID string    `json:"serve_id"`
	Kind    string    `json:"kind"`
	At      time.Time `json:"at"`
}

const adEventsMax = 50

// RecordAdEvents counts impressions and clicks reported with the serve ids
// the server issued. A serve id counts once per kind; a forged, repeated,
// expired or somebody else's id counts nothing, and nothing is ever an error
// (D80). An unreachable counter drops the events: a lost count under-bills.
func (s *Services) RecordAdEvents(ctx context.Context, p *Principal, events []AdEvent) {
	if s.Ads.Counters == nil || s.Ads.Serve == nil || p.Suspended || p.DeletionPending || len(events) == 0 {
		return
	}
	if len(events) > adEventsMax {
		events = events[:adEventsMax]
	}
	if ok, _ := s.Limiter.Take(ctx, p.AccountID, int64(len(events)), ratelimitPerMinute("ad_events", s.Config.Ads.EventsPerMin)); !ok {
		return // absorbed past the limit, never an error
	}
	now := s.Now()
	type counted struct {
		sv   ads.Serve
		id   string
		kind string
	}
	var valid []counted
	var campaigns []string
	for _, e := range events {
		sv, err := s.Ads.Serve.Parse(e.ServeID)
		if err != nil || sv.ViewerID != p.AccountID || now.Unix() > sv.ExpiresAt || (e.Kind != ads.EventImpression && e.Kind != ads.EventClick) {
			continue
		}
		valid = append(valid, counted{sv, e.ServeID, e.Kind})
		campaigns = append(campaigns, sv.CampaignID)
	}
	if len(valid) == 0 {
		return
	}
	var live map[string]bool
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		live, err = repository.AdCampaignsCountable(ctx, tx, campaigns)
		return err
	}); err != nil {
		slog.WarnContext(ctx, "ad events dropped", "step", "ads.events", "error", err)
		return
	}
	day := ads.Day(now)
	for _, v := range valid {
		if !live[v.sv.CampaignID] {
			continue
		}
		first, err := s.Ads.Counters.Claim(ctx, v.id, v.kind, claimTTL)
		if err != nil {
			slog.WarnContext(ctx, "ad events dropped", "step", "ads.events", "error", err)
			return
		}
		if !first {
			continue
		}
		if err := s.Ads.Counters.Count(ctx, v.sv.CampaignID, v.sv.Placement, day, v.kind, p.AccountID); err != nil {
			slog.WarnContext(ctx, "ad event not counted", "step", "ads.events", "error", err)
			return
		}
	}
}

// serveOf checks a serve id belongs to the caller and still names its card.
func (s *Services) serveOf(p *Principal, serveID string) (ads.Serve, error) {
	sv, err := s.Ads.Serve.Parse(serveID)
	if err != nil || sv.ViewerID != p.AccountID || s.Now().After(time.Unix(sv.ExpiresAt, 0).Add(ads.HideGrace)) {
		return sv, repository.ErrNotFound
	}
	return sv, nil
}

// HideAd is POST /ads/serves/{serve_id}/hide: the campaign never returns to this account (D77).
func (s *Services) HideAd(ctx context.Context, p *Principal, serveID string, reason *string) error {
	sv, err := s.serveOf(p, serveID)
	if err != nil {
		return err
	}
	if reason != nil && len(*reason) > 200 {
		return invalid("reason is at most 200 characters")
	}
	// The campaign is another account's: the lookup is the system's, the hide is the caller's own.
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		if _, err := repository.AdWhy(ctx, tx, sv.CampaignID); err != nil {
			return err
		}
		return repository.InsertAdHide(ctx, tx, p.AccountID, sv.CampaignID, reason)
	})
}

// WhyAd is GET /ads/serves/{serve_id}/why: plain reasons from the audience rule and what the viewer holds.
func (s *Services) WhyAd(ctx context.Context, p *Principal, serveID string) (*model.AdWhy, error) {
	sv, err := s.serveOf(p, serveID)
	if err != nil {
		return nil, err
	}
	var facts *repository.AdWhyFacts
	var viewer *repository.AdViewer
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		if facts, err = repository.AdWhy(ctx, tx, sv.CampaignID); err != nil {
			return err
		}
		viewer, err = repository.AdViewerFacts(ctx, tx, p.AccountID)
		return err
	}); err != nil {
		return nil, err
	}
	out := &model.AdWhy{Reasons: []string{"Paid for by " + facts.AdvertiserName}}
	a := facts.Audience
	if len(a.Regions) > 0 && viewer.Location != nil {
		if r, ok := matchedRegion(a.Regions, viewer.Location); ok {
			out.Reasons = append(out.Reasons, "You're in "+regionName(r))
		}
	}
	switch a.Kind {
	case "followers":
		if viewer.FollowIDs[facts.DesignerID] {
			out.Reasons = append(out.Reasons, "You follow this designer")
		}
	case "interests":
		for _, t := range a.StyleTags {
			if viewer.Tags[strings.ToLower(t)] {
				out.Reasons = append(out.Reasons, "You like looks tagged "+t)
			}
		}
	default:
		if len(a.Regions) == 0 {
			out.Reasons = append(out.Reasons, "Shown to everyone 18 and over")
		}
	}
	return out, nil
}

// countryNames are how an ad's reason names these countries; every other
// country reads as CLDR's name (GET /countries), never as a bare code.
var countryNames = map[string]string{
	"NG": "Nigeria", "GH": "Ghana", "KE": "Kenya", "ZA": "South Africa", "SN": "Senegal", "CI": "Côte d'Ivoire",
	"GB": "the United Kingdom", "US": "the United States", "CA": "Canada", "FR": "France", "DE": "Germany",
	"AE": "the United Arab Emirates", "JP": "Japan", "KR": "South Korea", "IN": "India", "IT": "Italy", "ES": "Spain", "NL": "the Netherlands",
}

// regionName is the most specific place of a region, in words.
func regionName(r model.AdRegion) string {
	switch {
	case r.City != "":
		return r.City
	case r.State != "":
		return r.State
	}
	if n, ok := countryNames[strings.ToUpper(r.Country)]; ok {
		return n
	}
	if c, ok := country(r.Country); ok {
		return c.Name
	}
	return strings.ToUpper(r.Country)
}
