package service

import (
	"context"
	"log/slog"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// FlushAdCounters is the ads half of counters_flush (system-design.md §6.12):
// it takes the Redis counts, writes them into the durable rollups, and sends
// ads.spend_batch with each paid campaign's cumulative totals. Spend is only
// ever recognised from these rows, so a lost minute under-bills (D80). It
// returns the campaigns it wrote for.
func (s *Services) FlushAdCounters(ctx context.Context) (int, error) {
	if s.Ads.Counters == nil {
		return 0, nil
	}
	deltas, err := s.Ads.Counters.Drain(ctx)
	if err != nil {
		slog.WarnContext(ctx, "ad counters not flushed", "step", "ads.flush", "error", err)
		if len(deltas) == 0 {
			return 0, err
		}
	}
	if len(deltas) == 0 {
		return 0, nil
	}
	seen := map[string]bool{}
	var ids []string
	if werr := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		for _, d := range deltas {
			if err := repository.UpsertAdRollup(ctx, tx, d.CampaignID, d.Placement, d.Day, d.Impressions, d.Clicks, d.Reach); err != nil {
				return err
			}
			if !seen[d.CampaignID] {
				seen[d.CampaignID] = true
				ids = append(ids, d.CampaignID)
			}
		}
		grown, err := repository.AdsWithNewImpressions(ctx, tx, ids)
		if err != nil {
			return err
		}
		for _, id := range grown {
			c, err := repository.GetAdCampaign(ctx, tx, id, false)
			if err != nil {
				return err
			}
			if err := s.sendSpendBatch(ctx, tx, c); err != nil {
				return err
			}
		}
		return nil
	}); werr != nil {
		return 0, werr // the drained minute is lost: it under-bills
	}
	return len(ids), err
}

// AdsSchedule is the five-minute ads_schedule job: paid campaigns start at
// starts_at; those past ends_at end and ask for their refund; one whose
// promoted post is gone ends the same way; creatives the policy never
// answered are asked again; ad checkouts nobody returned from are verified.
func (s *Services) AdsSchedule(ctx context.Context) (map[string]int, error) {
	counts := map[string]int{}
	var start, past, gone, review []string
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		if start, err = repository.AdsToStart(ctx, tx); err != nil {
			return err
		}
		if past, gone, err = repository.AdsToEnd(ctx, tx); err != nil {
			return err
		}
		review, err = repository.AdsAwaitingReview(ctx, tx)
		return err
	}); err != nil {
		return counts, err
	}
	each := func(ids []string, name string, fn func(tx pgx.Tx, c *repository.AdCampaignRow) error) {
		for _, id := range ids {
			err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
				c, err := repository.GetAdCampaign(ctx, tx, id, true)
				if err != nil {
					return err
				}
				return fn(tx, c)
			})
			if err != nil {
				slog.ErrorContext(ctx, "ads schedule step failed", "step", "ads.schedule", "job", name, "campaign_id", id, "error", err)
				continue
			}
			counts[name]++
		}
	}
	now := s.Now()
	each(start, "started", func(tx pgx.Tx, c *repository.AdCampaignRow) error {
		if c.Status != "scheduled" || c.StartsAt.After(now) {
			return nil
		}
		c.Status = "active"
		return repository.SaveAdCampaign(ctx, tx, c)
	})
	each(past, "ended", func(tx pgx.Tx, c *repository.AdCampaignRow) error { return s.endByClock(ctx, tx, c, "schedule") })
	each(gone, "post_deleted", func(tx pgx.Tx, c *repository.AdCampaignRow) error { return s.endByClock(ctx, tx, c, "post_deleted") })
	for _, id := range review {
		if err := s.reviewCampaign(ctx, id); err != nil {
			slog.ErrorContext(ctx, "ad review retry failed", "step", "ads.schedule", "campaign_id", id, "error", err)
			continue
		}
		counts["reviewed"]++
	}
	checked, err := s.VerifyPendingAdCharges(ctx, 25)
	counts["payments_checked"] = checked
	return counts, err
}

// endByClock ends a campaign the schedule or a deleted post stops. One nobody
// paid for is cancelled, with nothing to refund.
func (s *Services) endByClock(ctx context.Context, tx pgx.Tx, c *repository.AdCampaignRow, why string) error {
	switch c.Status {
	case "approved", "scheduled", "active", "paused", "budget_used":
	default:
		return nil
	}
	if c.PaidAt == nil {
		return s.finishAd(ctx, tx, c, "cancelled", why)
	}
	return s.finishAd(ctx, tx, c, "ended", why)
}
