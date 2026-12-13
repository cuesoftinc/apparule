package service

import (
	"context"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/ads"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// AdEstimateInput is POST /ads/estimate.
type AdEstimateInput struct {
	Placements  []string         `json:"placements"`
	Audience    model.AdAudience `json:"audience"`
	BudgetMinor int64            `json:"budget_minor"`
	Currency    string           `json:"currency"`
	StartsAt    time.Time        `json:"starts_at"`
	EndsAt      time.Time        `json:"ends_at"`
}

// expectedFrequency is how often a viewer sees an ad in a campaign (flows/ads.md §2).
const expectedFrequency = 2

// EstimateAd answers impressions and reach for a draft: the budget at the
// rate-card price with a 25% band; reach is impressions over the expected
// frequency, bounded by the audience. An audience that reaches under 1,000
// people is "Under 1,000", never a number (D78).
func (s *Services) EstimateAd(ctx context.Context, p *Principal, in AdEstimateInput) (*model.AdEstimate, error) {
	designerID, err := s.adsEligible(ctx, p)
	if err != nil {
		return nil, err
	}
	if ok, wait := s.Limiter.Take(ctx, p.AccountID, 1, ratelimit.Rule{Name: "ad_estimate", Max: int64(s.Config.Ads.EstimatesPerMin), Window: time.Minute}); !ok {
		return nil, rateLimited(wait, "Too many estimates; try again shortly")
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
	if in.BudgetMinor < 1 {
		return nil, adInvalid("validation_failed", "Enter a budget", "budget_minor")
	}
	cur := strings.ToUpper(strings.TrimSpace(in.Currency))
	out := &model.AdEstimate{}
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		rates, err := adRates(ctx, tx, cur)
		if err != nil {
			return err
		}
		facts, err := repository.AdvertiserOf(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		bps, reason := advertiserVat(facts)
		out.VAT = model.AdVat{RateBps: bps, AmountMinor: repository.VatOn(in.BudgetMinor, bps), Reason: reason}
		out.TotalMinor = in.BudgetMinor + out.VAT.AmountMinor
		out.CPMMinor = model.AdCPM{}
		var impressions float64
		share := float64(in.BudgetMinor) / float64(len(placements))
		for _, pl := range placements {
			cpm := rates[pl]
			if pl == ads.PlacementFeed {
				out.CPMMinor.Feed = &cpm
			} else {
				out.CPMMinor.Story = &cpm
			}
			impressions += share / float64(cpm) * 1000
		}
		out.Impressions = model.AdRange{Low: int64(impressions * 0.75), High: int64(impressions * 1.25)}
		return nil
	})
	if err != nil {
		return out, err
	}
	// Read after the estimate's transaction ends: the staging pool is one connection, so a read that opens its own
	// transaction inside it would wait on itself.
	var size int64
	err = s.DB.AsSystem(ctx, func(stx pgx.Tx) (err error) {
		size, err = repository.AdAudienceSize(ctx, stx, p.AccountID, designerID, audience)
		return err
	})
	if err != nil {
		return out, err
	}
	low := min(out.Impressions.Low/expectedFrequency, size)
	high := min(out.Impressions.High/expectedFrequency, size)
	if high < 1000 {
		under := int64(1000)
		out.Reach = model.AdReach{Under: &under}
	} else {
		out.Reach = model.AdReach{Low: &low, High: &high}
	}
	return out, nil
}

// AdAudienceSizeOf answers POST /ads/audience-size: how many people the
// audience rule reaches, rounded to 100 and never a number under 1,000 (D78).
func (s *Services) AdAudienceSizeOf(ctx context.Context, p *Principal, in model.AdAudience) (*model.AdAudienceSize, error) {
	designerID, err := s.adsEligible(ctx, p)
	if err != nil {
		return nil, err
	}
	if ok, wait := s.Limiter.Take(ctx, p.AccountID, 1, ratelimit.Rule{Name: "ad_estimate", Max: int64(s.Config.Ads.EstimatesPerMin), Window: time.Minute}); !ok {
		return nil, rateLimited(wait, "Too many estimates; try again shortly")
	}
	audience, err := normalizeAudience(in)
	if err != nil {
		return nil, err
	}
	var size int64
	err = s.DB.AsSystem(ctx, func(stx pgx.Tx) (err error) {
		size, err = repository.AdAudienceSize(ctx, stx, p.AccountID, designerID, audience)
		return err
	})
	if err != nil {
		return nil, err
	}
	out := &model.AdAudienceSize{}
	if size < 1000 {
		under := int64(1000)
		out.Under = &under
		return out, nil
	}
	about := (size + 50) / 100 * 100
	out.About = &about
	return out, nil
}

// AdCampaignReport is GET /ads/campaigns/{id}/report: from the rollups, in the campaign's currency, never converted.
func (s *Services) AdCampaignReport(ctx context.Context, p *Principal, id, from, to, breakdown string) (*model.AdReport, error) {
	if breakdown == "" {
		breakdown = "day"
	}
	if breakdown != "day" && breakdown != "placement" {
		return nil, invalid("breakdown is day or placement")
	}
	var fromT, toT time.Time
	var err error
	if from != "" {
		if fromT, err = time.Parse("2006-01-02", from); err != nil {
			return nil, invalid("from is a date, yyyy-mm-dd")
		}
	}
	if to != "" {
		if toT, err = time.Parse("2006-01-02", to); err != nil {
			return nil, invalid("to is a date, yyyy-mm-dd")
		}
	}
	var report *model.AdReport
	var savesOf *adSavesWindow
	_, err = s.adCampaign(ctx, p, id, func(tx pgx.Tx, c *repository.AdCampaignRow) error {
		if fromT.IsZero() {
			fromT = c.StartsAt.UTC().Truncate(24 * time.Hour)
		}
		if toT.IsZero() {
			toT = c.EndsAt.UTC().Truncate(24 * time.Hour)
		}
		if toT.Before(fromT) {
			return invalid("to is before from")
		}
		rows, err := repository.AdReportRows(ctx, tx, c.ID, fromT, toT)
		if err != nil {
			return err
		}
		report = &model.AdReport{CampaignID: c.ID, From: fromT.Format("2006-01-02"), To: toT.Format("2006-01-02"), Rows: []model.AdReportRow{}}
		t := &report.Totals
		t.Currency = c.Currency
		idx := map[string]int{}
		for _, r := range rows {
			t.Impressions += r.Impressions
			t.Reach += r.Reach
			t.Clicks += r.Clicks
			t.SpendMinor += r.Spend
			key := r.Day.Format("2006-01-02")
			if breakdown == "placement" {
				key = r.Placement
			}
			i, ok := idx[key]
			if !ok {
				row := model.AdReportRow{}
				if breakdown == "placement" {
					pl := r.Placement
					row.Placement = &pl
				} else {
					d := key
					row.Day = &d
				}
				report.Rows = append(report.Rows, row)
				i = len(report.Rows) - 1
				idx[key] = i
			}
			row := &report.Rows[i]
			row.Impressions += r.Impressions
			row.Reach += r.Reach
			row.Clicks += r.Clicks
			row.SpendMinor += r.Spend
		}
		// Reach is estimated per day and placement; a campaign's total is never more than its impressions.
		t.Reach = min(t.Reach, t.Impressions)
		if t.Impressions > 0 {
			t.CTR = float64(t.Clicks) / float64(t.Impressions)
		}
		if t.Reach > 0 {
			t.AvgFrequency = float64(t.Impressions) / float64(t.Reach)
		}
		t.SpendMinor = min(t.SpendMinor, c.BudgetMinor)
		if c.Creative.PostID != nil {
			end := c.EndsAt
			if now := s.Now(); now.Before(end) {
				end = now
			}
			savesOf = &adSavesWindow{postID: *c.Creative.PostID, from: c.StartsAt, to: end}
		}
		t.Remaining = max(c.BudgetMinor-c.SpentMinor, 0)
		return nil
	})
	if err != nil {
		return report, err
	}
	// Read after the campaign's transaction ends: the staging pool is one connection, so a read that opens its own
	// transaction inside it would wait on itself.
	if savesOf != nil {
		if err := s.DB.AsSystem(ctx, func(stx pgx.Tx) (err error) {
			report.Totals.Saves, err = repository.AdPostSaves(ctx, stx, savesOf.postID, savesOf.from, savesOf.to)
			return err
		}); err != nil {
			return nil, err
		}
	}
	return report, nil
}

// adSavesWindow is the post and the span whose saves a report counts.
type adSavesWindow struct {
	postID   string
	from, to time.Time
}

// ── Receipts (D76: the amount without tax) ──────────────────────────────

func (s *Services) AdReceipts(ctx context.Context, p *Principal, pg Paging) (any, error) {
	if _, err := s.adsEligible(ctx, p); err != nil {
		return nil, err
	}
	var list []model.AdReceipt
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		list, err = repository.ListAdReceipts(ctx, tx, p.AccountID, pg.Offset, pg.Limit+1)
		return err
	})
	return page(list, pg), err
}

const adReceiptTTL = 15 * time.Minute

// AdReceipt is one receipt with a signed link to its PDF, on this read only.
func (s *Services) AdReceipt(ctx context.Context, p *Principal, id string) (*model.AdReceipt, error) {
	if _, err := s.adsEligible(ctx, p); err != nil {
		return nil, err
	}
	id, err := adID(id)
	if err != nil {
		return nil, err
	}
	var r *model.AdReceipt
	if err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		r, err = repository.GetAdReceipt(ctx, tx, id, p.AccountID)
		return err
	}); err != nil {
		return nil, err
	}
	lines := []string{
		"Apparule ad receipt " + r.Number,
		"Campaign: " + r.CampaignName,
		"Amount: " + adMoney(r.AmountMinor, r.Currency) + " (no tax is added)",
		"Paid with: " + strings.ToUpper(r.Provider[:1]) + r.Provider[1:],
		"Reference: " + r.ProviderReference,
		"Issued: " + r.IssuedAt.UTC().Format("2 Jan 2006"),
	}
	key := "ads/receipts/" + r.ID + ".pdf"
	if err := s.Store.Put(ctx, key, minimalPDF(lines), "application/pdf"); err != nil {
		return nil, err
	}
	url, err := s.Store.SignedURL(ctx, key, adReceiptTTL)
	if err != nil {
		return nil, err
	}
	r.PDFURL = &url
	return r, nil
}
