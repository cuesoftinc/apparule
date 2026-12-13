package service

import (
	"context"
	"errors"
	"net/http"
	"slices"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/ads"
	"github.com/cuesoftinc/apparule/api/common/internal/currency"
	"github.com/cuesoftinc/apparule/api/common/internal/iap"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// AdsDeps are the ads domain's parts outside Postgres. A nil part fails
// closed: no Counters or no Serve signer means no ad is served and no event
// counts; no Policy means a creative cannot be submitted (api.md §2.11).
type AdsDeps struct {
	Counters ads.Counters
	Serve    *ads.Signer
	Policy   AdPolicy
}

const (
	adMaxStoryVideoMS = 15_000
	adMaxRegions      = 20
	adMaxTags         = 10
	adMinImpressions  = 5000
)

var (
	adPlacements = map[string]bool{ads.PlacementFeed: true, ads.PlacementStory: true}
	adCTAs       = map[string]bool{"view_look": true, "request_look": true, "view_profile": true}
	adAudiences  = map[string]bool{"everyone": true, "followers": true, "interests": true}
)

func adForbidden(reason, message string) *Error {
	return &Error{Status: http.StatusForbidden, Code: "forbidden", Message: message, Details: map[string]any{"reason": reason}}
}

func adInvalid(code, message, field string) *Error {
	return &Error{Status: http.StatusUnprocessableEntity, Code: code, Message: message, Details: map[string]any{"field": field}}
}

func adNotEditable(message string) *Error { return conflict("campaign_not_editable", message) }

// adID is a campaign id the database can compare; anything else is not found.
func adID(id string) (string, error) {
	if _, err := uuid.Parse(id); err != nil {
		return "", repository.ErrNotFound
	}
	return id, nil
}

// adsEligible is the gate of every advertiser route: a designer profile of 18
// and over (D65, D72: no age band reads as 13 to 17).
func (s *Services) adsEligible(ctx context.Context, p *Principal) (string, error) {
	if err := active(p); err != nil {
		return "", err
	}
	if p.DesignerID == nil {
		return "", adForbidden("designer_required", "Ads are for designer accounts")
	}
	var facts *repository.AdvertiserFacts
	if err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		facts, err = repository.AdvertiserOf(ctx, tx, p.AccountID)
		return err
	}); err != nil {
		return "", err
	}
	if facts.AgeBand == nil || *facts.AgeBand != "18_plus" {
		return "", adForbidden("age_band", "Ads aren't available for your account")
	}
	return *p.DesignerID, nil
}

// ── Rate card and estimates (D75) ───────────────────────────────────────

// adProvider is the provider a currency settles through (D76).
func (s *Services) adProvider(cur string) string {
	if s.Config.Ads.PaystackTakes(cur) {
		return "paystack"
	}
	return "stripe"
}

func (s *Services) adProviderAvailable(provider string) bool {
	if provider == "paystack" {
		return s.Config.Paystack.PublicKey != "" && s.Config.Paystack.SecretKey != ""
	}
	return s.Config.Ads.Stripe.Enabled()
}

// adRates reads the price per 1,000 of each placement in cur, deriving and
// storing the currency's rows from the naira card and the stored rate when
// it has none yet.
func adRates(ctx context.Context, tx pgx.Tx, cur string) (map[string]int64, error) {
	if !currency.Known(cur) {
		return nil, adInvalid("currency_unsupported", "That currency isn't available for ads", "currency")
	}
	out := map[string]int64{}
	for _, placement := range []string{ads.PlacementFeed, ads.PlacementStory} {
		cpm, ok, err := repository.AdRate(ctx, tx, placement, cur)
		if err != nil {
			return nil, err
		}
		if !ok {
			if _, err := repository.DeriveAdRate(ctx, tx, cur, currency.Exponent(cur)); err != nil {
				return nil, err
			}
			if cpm, ok, err = repository.AdRate(ctx, tx, placement, cur); err != nil {
				return nil, err
			}
		}
		if !ok {
			return nil, adInvalid("currency_unsupported", "That currency isn't available for ads", "currency")
		}
		out[placement] = cpm
	}
	return out, nil
}

// adMinBudget is the price of 5,000 impressions at the dearer chosen placement.
func adMinBudget(rates map[string]int64, placements []string) int64 {
	var top int64
	for _, pl := range placements {
		top = max(top, rates[pl])
	}
	return top * adMinImpressions / 1000
}

// RateCard is GET /ads/rate-card. With no cur it is in the advertiser's own
// currency: the profile country's, else that of region (the caller's own
// region, an ISO 3166 code), never an assumed one. When neither names a
// priced currency the card has no currency and no prices, only the
// supported currencies to choose from.
func (s *Services) RateCard(ctx context.Context, p *Principal, cur, region string) (*model.AdRateCard, error) {
	return s.RateCardFor(ctx, p, cur, region, "")
}

// RateCardFor is RateCard as a build published through store reads it: the iOS
// build pays with Apple In-App Purchase, which is USD only, so its card is in
// USD and names that currency alone.
func (s *Services) RateCardFor(ctx context.Context, p *Principal, cur, region, store string) (*model.AdRateCard, error) {
	if _, err := s.adsEligible(ctx, p); err != nil {
		return nil, err
	}
	cur = strings.ToUpper(strings.TrimSpace(cur))
	out := &model.AdRateCard{Placements: []model.AdRatePlacement{}, SupportedCurrencies: []model.AdSupportedCurrency{}}
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		codes, err := repository.AdRateCurrencies(ctx, tx)
		if err != nil {
			return err
		}
		if storeIsApple(store) {
			codes, cur = []string{iap.Currency}, iap.Currency
			out.SupportedCurrencies = append(out.SupportedCurrencies, model.AdSupportedCurrency{Currency: iap.Currency, Provider: appleProvider, Available: s.Config.Ads.AppleIAP.Enabled})
		} else {
			for _, c := range codes {
				if !currency.Known(c) {
					continue
				}
				provider := s.adProvider(c)
				out.SupportedCurrencies = append(out.SupportedCurrencies, model.AdSupportedCurrency{Currency: c, Provider: provider, Available: s.adProviderAvailable(provider)})
			}
		}
		if cur == "" {
			if cur, err = advertiserCurrency(ctx, tx, p, codes, region); err != nil || cur == "" {
				return err
			}
		}
		out.Currency = cur
		rates, err := adRates(ctx, tx, cur)
		if err != nil {
			return err
		}
		for _, pl := range []string{ads.PlacementFeed, ads.PlacementStory} {
			out.Placements = append(out.Placements, model.AdRatePlacement{Placement: pl, CPMMinor: rates[pl], MinBudgetMinor: adMinBudget(rates, []string{pl})})
		}
		out.MinBudgetMinor = adMinBudget(rates, []string{ads.PlacementFeed, ads.PlacementStory})
		return nil
	})
	return out, err
}

// advertiserCurrency is the currency of the advertiser's profile country
// when ads are priced in it, else that of region when they are, else "".
func advertiserCurrency(ctx context.Context, tx pgx.Tx, p *Principal, codes []string, region string) (string, error) {
	facts, err := repository.AdvertiserOf(ctx, tx, p.AccountID)
	if err != nil {
		return "", err
	}
	for _, place := range []string{facts.Country, region} {
		if c, ok := country(place); ok && c.Currency != "" && currency.Known(c.Currency) && slices.Contains(codes, c.Currency) {
			return c.Currency, nil
		}
	}
	return "", nil
}

// ── Validation ──────────────────────────────────────────────────────────

func normalizeAudience(a model.AdAudience) (model.AdAudience, error) {
	if !adAudiences[a.Kind] {
		return a, adInvalid("audience_invalid", "Choose who sees this ad", "audience.kind")
	}
	out := model.AdAudience{Kind: a.Kind}
	if a.Kind == "followers" {
		return out, nil
	}
	if len(a.Regions) > adMaxRegions {
		return a, adInvalid("audience_invalid", "Choose at most 20 regions", "audience.regions")
	}
	for _, r := range a.Regions {
		r.Country = strings.ToUpper(strings.TrimSpace(r.Country))
		r.State, r.City = strings.TrimSpace(r.State), strings.TrimSpace(r.City)
		if len(r.Country) != 2 || r.Country[0] < 'A' || r.Country[0] > 'Z' || r.Country[1] < 'A' || r.Country[1] > 'Z' {
			return a, adInvalid("audience_invalid", "A region needs a two-letter country", "audience.regions")
		}
		if r.State == "" && r.City != "" {
			r.State = "" // a city alone is allowed: it narrows within the country
		}
		out.Regions = append(out.Regions, r)
	}
	if a.Kind == "interests" {
		if len(a.StyleTags) > adMaxTags {
			return a, adInvalid("audience_invalid", "Choose at most 10 style tags", "audience.style_tags")
		}
		seen := map[string]bool{}
		for _, t := range a.StyleTags {
			t = strings.ToLower(strings.TrimSpace(strings.TrimPrefix(strings.TrimSpace(t), "#")))
			if t == "" || utf8.RuneCountInString(t) > 30 {
				return a, adInvalid("audience_invalid", "A style tag is 1 to 30 characters", "audience.style_tags")
			}
			if !seen[t] {
				seen[t] = true
				out.StyleTags = append(out.StyleTags, t)
			}
		}
		if len(out.StyleTags) == 0 && len(out.Regions) == 0 {
			return a, adInvalid("audience_invalid", "Choose style tags or regions for an interests audience", "audience")
		}
	}
	return out, nil
}

func normalizePlacements(in []string) ([]string, error) {
	if len(in) < 1 || len(in) > 2 {
		return nil, adInvalid("validation_failed", "Choose feed, story or both", "placements")
	}
	seen := map[string]bool{}
	var out []string
	for _, p := range in {
		if !adPlacements[p] || seen[p] {
			return nil, adInvalid("validation_failed", "Choose feed, story or both", "placements")
		}
		seen[p] = true
		out = append(out, p)
	}
	return out, nil
}

// validateWindow: a campaign runs 1 to 30 days and never starts in the past.
func validateWindow(start, end, now time.Time) error {
	switch {
	case start.Before(now.Add(-time.Minute)):
		return adInvalid("audience_invalid", "The start date is in the past", "starts_at")
	case !end.After(start):
		return adInvalid("audience_invalid", "The end date is before the start date", "ends_at")
	case end.Sub(start) < 24*time.Hour:
		return adInvalid("audience_invalid", "A campaign runs at least 1 day", "ends_at")
	case end.Sub(start) > 30*24*time.Hour:
		return adInvalid("audience_invalid", "A campaign runs at most 30 days", "ends_at")
	}
	return nil
}

// AdCreativeInput is the creative of POST /ads/campaigns and PATCH.
type AdCreativeInput struct {
	Kind     string  `json:"kind"`
	PostID   *string `json:"post_id"`
	MediaID  *string `json:"media_id"`
	Headline *string `json:"headline"`
	CTA      *string `json:"cta"`
}

// validateCreative checks the creative belongs to the advertiser and can be
// run: a promoted post is one of their own, visible posts or Reels; a story
// ad is their own ad_creative upload, a video of at most 15 seconds, with a
// headline of at most 40 characters and one call to action.
func validateCreative(ctx context.Context, tx pgx.Tx, accountID, designerID string, in AdCreativeInput) (model.AdCreative, error) {
	out := model.AdCreative{Kind: in.Kind, ReviewState: "pending"}
	switch in.Kind {
	case "promoted_post":
		if in.PostID == nil {
			return out, adInvalid("validation_failed", "Pick one of your posts to promote", "creative.post_id")
		}
		id, err := adID(*in.PostID)
		if err != nil {
			return out, adInvalid("validation_failed", "Pick one of your own posts", "creative.post_id")
		}
		post, err := repository.OwnAdPost(ctx, tx, id, designerID)
		if errors.Is(err, repository.ErrNotFound) {
			return out, adInvalid("validation_failed", "Pick one of your own posts", "creative.post_id")
		}
		if err != nil {
			return out, err
		}
		if post.Hidden || !post.Ready || (post.Kind != "image" && post.Kind != "reel") {
			return out, adInvalid("validation_failed", "That post can't be promoted", "creative.post_id")
		}
		out.PostID = &id
		cta := "view_look"
		if in.CTA != nil {
			if !adCTAs[*in.CTA] {
				return out, adInvalid("validation_failed", "Choose a call to action from the list", "creative.cta")
			}
			cta = *in.CTA
		}
		out.CTA = &cta
	case "story_ad":
		if in.MediaID == nil {
			return out, adInvalid("validation_failed", "Upload the photo or video of your story ad", "creative.media_id")
		}
		id, err := adID(*in.MediaID)
		if err != nil {
			return out, adInvalid("validation_failed", "Upload the photo or video of your story ad", "creative.media_id")
		}
		m, err := repository.OwnAdMedia(ctx, tx, id, accountID)
		if errors.Is(err, repository.ErrNotFound) || (err == nil && m.Kind != "ad_creative") {
			return out, adInvalid("validation_failed", "Upload the photo or video of your story ad", "creative.media_id")
		}
		if err != nil {
			return out, err
		}
		if m.MediaType == "video" && m.DurationMS != nil && *m.DurationMS > adMaxStoryVideoMS {
			e := adInvalid("video_too_long", "A story ad video is at most 15 seconds", "creative.media_id")
			e.Details["max_seconds"] = adMaxStoryVideoMS / 1000
			return out, e
		}
		out.MediaID = &id
		head := strings.TrimSpace(deref(in.Headline))
		if n := utf8.RuneCountInString(head); n < 1 || n > 40 {
			return out, adInvalid("validation_failed", "The headline is 1 to 40 characters", "creative.headline")
		}
		out.Headline = &head
		if in.CTA == nil || !adCTAs[*in.CTA] {
			return out, adInvalid("validation_failed", "Choose a call to action from the list", "creative.cta")
		}
		cta := *in.CTA
		out.CTA = &cta
	default:
		return out, adInvalid("validation_failed", "A creative is a promoted post or a story ad", "creative.kind")
	}
	return out, nil
}

// ── Campaigns ───────────────────────────────────────────────────────────

// AdCampaignInput is POST /ads/campaigns.
type AdCampaignInput struct {
	Name          string           `json:"name"`
	Creative      AdCreativeInput  `json:"creative"`
	Placements    []string         `json:"placements"`
	Audience      model.AdAudience `json:"audience"`
	Currency      string           `json:"currency"`
	BudgetMinor   int64            `json:"budget_minor"`
	DailyCapMinor *int64           `json:"daily_cap_minor"`
	FrequencyCap  *int             `json:"frequency_cap_per_day"`
	StartsAt      time.Time        `json:"starts_at"`
	EndsAt        time.Time        `json:"ends_at"`
}

// adOut signs the creative's image for the response; it runs after the
// transaction closes.
func (s *Services) adOut(ctx context.Context, c *repository.AdCampaignRow) *model.AdCampaign {
	out := c.AdCampaign
	if c.MediaKey != nil {
		out.Creative.MediaURL = s.thumb(ctx, c.MediaKey)
	}
	vat := c.Vat(c.BudgetMinor)
	out.VAT, out.TotalMinor = &vat, c.BudgetMinor+vat.AmountMinor
	return &out
}

func (s *Services) adCampaign(ctx context.Context, p *Principal, id string, fn func(tx pgx.Tx, c *repository.AdCampaignRow) error) (*model.AdCampaign, error) {
	if _, err := s.adsEligible(ctx, p); err != nil {
		return nil, err
	}
	id, err := adID(id)
	if err != nil {
		return nil, err
	}
	var row *repository.AdCampaignRow
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		var err error
		if row, err = repository.GetAdCampaign(ctx, tx, id, true); err != nil {
			return err
		}
		if row.AccountID != p.AccountID {
			return repository.ErrNotFound
		}
		return fn(tx, row)
	})
	if err != nil {
		return nil, err
	}
	return s.adOut(ctx, row), nil
}

func (s *Services) CreateAdCampaign(ctx context.Context, p *Principal, in AdCampaignInput, key string) (*model.AdCampaign, error) {
	designerID, err := s.adsEligible(ctx, p)
	if err != nil {
		return nil, err
	}
	return Idempotent(ctx, s, p, "POST /ads/campaigns", key, in, func() (*model.AdCampaign, error) {
		return s.createAdCampaign(ctx, p, designerID, in, key)
	})
}

func (s *Services) createAdCampaign(ctx context.Context, p *Principal, designerID string, in AdCampaignInput, key string) (*model.AdCampaign, error) {
	name := strings.TrimSpace(in.Name)
	if n := utf8.RuneCountInString(name); n < 1 || n > 80 {
		return nil, adInvalid("validation_failed", "The campaign name is 1 to 80 characters", "name")
	}
	placements, err := normalizePlacements(in.Placements)
	if err != nil {
		return nil, err
	}
	audience, err := normalizeAudience(in.Audience)
	if err != nil {
		return nil, err
	}
	if err := validateWindow(in.StartsAt, in.EndsAt, s.Now()); err != nil {
		return nil, err
	}
	freq := 3
	if in.FrequencyCap != nil {
		if *in.FrequencyCap < 1 || *in.FrequencyCap > 3 {
			return nil, adInvalid("validation_failed", "A viewer sees an ad 1 to 3 times a day", "frequency_cap_per_day")
		}
		freq = *in.FrequencyCap
	}
	if in.DailyCapMinor != nil && (*in.DailyCapMinor < 1 || *in.DailyCapMinor > in.BudgetMinor) {
		return nil, adInvalid("validation_failed", "The daily cap is above zero and at most the budget", "daily_cap_minor")
	}
	cur := strings.ToUpper(strings.TrimSpace(in.Currency))
	var idemKey *string
	if key != "" {
		idemKey = &key
	}
	var row *repository.AdCampaignRow
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		n, err := repository.CountAdCampaignsToday(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		if n >= s.Config.Ads.CampaignsPerDay {
			return rateLimited(24*time.Hour, "You can create 10 campaigns a day")
		}
		rates, err := adRates(ctx, tx, cur)
		if err != nil {
			return err
		}
		if min := adMinBudget(rates, placements); in.BudgetMinor < min {
			e := adInvalid("budget_too_low", "Budget is too low", "budget_minor")
			e.Details["min_budget_minor"] = min
			return e
		}
		creative, err := validateCreative(ctx, tx, p.AccountID, designerID, in.Creative)
		if err != nil {
			return err
		}
		facts, err := repository.AdvertiserOf(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		vatBps, vatReason := advertiserVat(facts)
		id, err := repository.InsertAdCampaign(ctx, tx, repository.NewAdCampaign{
			VatRateBps: vatBps, VatReason: vatReason,
			DesignerID: designerID, AccountID: p.AccountID, Name: name, Currency: cur, Placements: placements, Audience: audience,
			BudgetMinor: in.BudgetMinor, DailyCapMinor: in.DailyCapMinor, FrequencyCap: freq, StartsAt: in.StartsAt, EndsAt: in.EndsAt,
			IdempotencyKey: idemKey, Creative: creative})
		if err != nil {
			return err
		}
		row, err = repository.GetAdCampaign(ctx, tx, id, false)
		return err
	})
	if errors.Is(err, repository.ErrConflict) && key != "" {
		// A concurrent duplicate of the same key lost on the unique index.
		err = s.as(ctx, p, func(tx pgx.Tx) error {
			id, err := repository.AdCampaignIdempotent(ctx, tx, p.AccountID, key)
			if err != nil {
				return err
			}
			row, err = repository.GetAdCampaign(ctx, tx, id, false)
			return err
		})
	}
	if err != nil {
		return nil, err
	}
	return s.adOut(ctx, row), nil
}

func (s *Services) AdCampaigns(ctx context.Context, p *Principal, status string, pg Paging) (any, error) {
	if _, err := s.adsEligible(ctx, p); err != nil {
		return nil, err
	}
	var rows []repository.AdCampaignRow
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		rows, err = repository.ListAdCampaigns(ctx, tx, p.AccountID, status, pg.Offset, pg.Limit+1)
		return err
	})
	if err != nil {
		return nil, err
	}
	items := make([]model.AdCampaign, len(rows))
	for i := range rows {
		items[i] = *s.adOut(ctx, &rows[i])
	}
	return page(items, pg), nil
}

func (s *Services) AdCampaign(ctx context.Context, p *Principal, id string) (*model.AdCampaign, error) {
	return s.adCampaign(ctx, p, id, func(pgx.Tx, *repository.AdCampaignRow) error { return nil })
}

func (s *Services) DeleteAdCampaign(ctx context.Context, p *Principal, id string) error {
	_, err := s.adCampaign(ctx, p, id, func(tx pgx.Tx, c *repository.AdCampaignRow) error {
		if c.Status != "draft" {
			return adNotEditable("Only a draft can be deleted")
		}
		return repository.DeleteAdCampaign(ctx, tx, c.ID)
	})
	return err
}

// AdCampaignPatch is PATCH /ads/campaigns/{id}.
type AdCampaignPatch struct {
	Name          *string           `json:"name"`
	Creative      *AdCreativeInput  `json:"creative"`
	Audience      *model.AdAudience `json:"audience"`
	BudgetMinor   *int64            `json:"budget_minor"`
	DailyCapMinor *int64            `json:"daily_cap_minor"`
	FrequencyCap  *int              `json:"frequency_cap_per_day"`
	StartsAt      *time.Time        `json:"starts_at"`
	EndsAt        *time.Time        `json:"ends_at"`
	Placements    []string          `json:"placements"`
}

func (in AdCampaignPatch) onlyName() bool {
	return in.Creative == nil && in.Audience == nil && in.BudgetMinor == nil && in.DailyCapMinor == nil && in.FrequencyCap == nil &&
		in.StartsAt == nil && in.EndsAt == nil && in.Placements == nil
}

func isPaidLive(status string) bool {
	switch status {
	case "scheduled", "active", "paused", "budget_used":
		return true
	}
	return false
}

// PatchAdCampaign edits a campaign. A draft or a rejected campaign takes any
// field (a rejected one returns to draft); a paid one takes a new name, a
// later end, a higher budget (paid as a top-up) and lower caps, and an
// audience or creative edit pauses delivery and re-enters review (D79).
func (s *Services) PatchAdCampaign(ctx context.Context, p *Principal, id string, in AdCampaignPatch) (*model.AdCampaign, error) {
	designerID, err := s.adsEligible(ctx, p)
	if err != nil {
		return nil, err
	}
	edited := false
	out, err := s.adCampaign(ctx, p, id, func(tx pgx.Tx, c *repository.AdCampaignRow) error {
		if in.Name != nil {
			name := strings.TrimSpace(*in.Name)
			if n := utf8.RuneCountInString(name); n < 1 || n > 80 {
				return adInvalid("validation_failed", "The campaign name is 1 to 80 characters", "name")
			}
			in.Name = &name
		}
		switch {
		case c.Status == "draft" || c.Status == "rejected":
			if err := s.patchDraft(ctx, tx, p, designerID, c, in); err != nil {
				return err
			}
		case isPaidLive(c.Status):
			var err error
			if edited, err = s.patchLive(ctx, tx, p, designerID, c, in); err != nil {
				return err
			}
		case c.Status == "approved" && in.onlyName():
		default:
			return adNotEditable("This campaign can't be edited now")
		}
		if in.Name != nil {
			c.Name = *in.Name
		}
		return repository.SaveAdCampaign(ctx, tx, c)
	})
	if err == nil && edited {
		// The edit awaits review; a Policy that is away leaves it pending for the sweep.
		if rerr := s.reviewCampaign(ctx, out.ID); rerr != nil {
			return nil, rerr
		}
		return s.AdCampaign(ctx, p, out.ID)
	}
	return out, err
}

func (s *Services) patchDraft(ctx context.Context, tx pgx.Tx, p *Principal, designerID string, c *repository.AdCampaignRow, in AdCampaignPatch) error {
	if in.Placements != nil {
		pl, err := normalizePlacements(in.Placements)
		if err != nil {
			return err
		}
		c.Placements = pl
	}
	if in.Audience != nil {
		a, err := normalizeAudience(*in.Audience)
		if err != nil {
			return err
		}
		c.Audience = a
	}
	if in.StartsAt != nil {
		c.StartsAt = *in.StartsAt
	}
	if in.EndsAt != nil {
		c.EndsAt = *in.EndsAt
	}
	if in.StartsAt != nil || in.EndsAt != nil {
		if err := validateWindow(c.StartsAt, c.EndsAt, s.Now()); err != nil {
			return err
		}
	}
	if in.BudgetMinor != nil {
		c.BudgetMinor = *in.BudgetMinor
	}
	if in.DailyCapMinor != nil {
		c.DailyCapMinor = in.DailyCapMinor
	}
	if c.DailyCapMinor != nil && (*c.DailyCapMinor < 1 || *c.DailyCapMinor > c.BudgetMinor) {
		return adInvalid("validation_failed", "The daily cap is above zero and at most the budget", "daily_cap_minor")
	}
	if in.FrequencyCap != nil {
		if *in.FrequencyCap < 1 || *in.FrequencyCap > 3 {
			return adInvalid("validation_failed", "A viewer sees an ad 1 to 3 times a day", "frequency_cap_per_day")
		}
		c.FrequencyCap = *in.FrequencyCap
	}
	if in.Creative != nil {
		cr, err := validateCreative(ctx, tx, p.AccountID, designerID, *in.Creative)
		if err != nil {
			return err
		}
		c.Creative = cr
	}
	if in.BudgetMinor != nil || in.Placements != nil {
		rates, err := adRates(ctx, tx, c.Currency)
		if err != nil {
			return err
		}
		if min := adMinBudget(rates, c.Placements); c.BudgetMinor < min {
			e := adInvalid("budget_too_low", "Budget is too low", "budget_minor")
			e.Details["min_budget_minor"] = min
			return e
		}
	}
	if c.Status == "rejected" {
		c.Status = "draft"
		c.Creative.ReviewState, c.Creative.RejectionReason = "pending", nil
	}
	return nil
}

func (s *Services) patchLive(ctx context.Context, tx pgx.Tx, p *Principal, designerID string, c *repository.AdCampaignRow, in AdCampaignPatch) (edited bool, err error) {
	if in.Placements != nil || in.StartsAt != nil {
		return false, adNotEditable("A running campaign keeps its placements and start")
	}
	if c.Status == "paused" && c.PausedReason != nil && *c.PausedReason != "advertiser" && *c.PausedReason != "edit_in_review" &&
		(in.Audience != nil || in.Creative != nil) {
		return false, adNotEditable("This campaign is paused and can't be edited")
	}
	if in.EndsAt != nil {
		if !in.EndsAt.After(c.EndsAt) || in.EndsAt.Sub(c.StartsAt) > 30*24*time.Hour {
			return false, adInvalid("audience_invalid", "The end date moves later, within 30 days of the start", "ends_at")
		}
		c.EndsAt = *in.EndsAt
	}
	if in.BudgetMinor != nil {
		if *in.BudgetMinor <= c.BudgetMinor {
			return false, adInvalid("budget_too_low", "A budget can only go up", "budget_minor")
		}
		e := *in.BudgetMinor
		c.PendingBudgetMinor = &e
	}
	if in.DailyCapMinor != nil {
		if *in.DailyCapMinor < 1 || *in.DailyCapMinor > c.BudgetMinor {
			return false, adInvalid("validation_failed", "The daily cap is above zero and at most the budget", "daily_cap_minor")
		}
		c.DailyCapMinor = in.DailyCapMinor
	}
	if in.FrequencyCap != nil {
		if *in.FrequencyCap < 1 || *in.FrequencyCap > c.FrequencyCap {
			return false, adInvalid("validation_failed", "An advertiser can lower the daily limit, never raise it", "frequency_cap_per_day")
		}
		c.FrequencyCap = *in.FrequencyCap
	}
	if in.Audience != nil {
		a, err := normalizeAudience(*in.Audience)
		if err != nil {
			return false, err
		}
		c.Audience = a
		edited = true
	}
	if in.Creative != nil {
		cr, err := validateCreative(ctx, tx, p.AccountID, designerID, *in.Creative)
		if err != nil {
			return false, err
		}
		c.Creative = cr
		edited = true
	}
	if edited {
		c.Status = "paused"
		reason := "edit_in_review"
		c.PausedReason = &reason
		c.Creative.ReviewState, c.Creative.RejectionReason = "pending", nil
	}
	return edited, nil
}

// ratelimitPerMinute is one rule of n a minute for a named counter.
func ratelimitPerMinute(name string, n int) ratelimit.Rule {
	return ratelimit.Rule{Name: name, Max: int64(n), Window: time.Minute}
}
