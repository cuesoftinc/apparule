package sweep

import (
	"context"
	"log/slog"
)

// AdsFlush is the ads half of counters_flush: Redis counts into ad_rollup,
// then ads.spend_batch for each paid campaign whose impressions grew.
func (s *Sweeper) AdsFlush(ctx context.Context) error {
	n, err := s.Services.FlushAdCounters(ctx)
	slog.InfoContext(ctx, "ad counters flushed", "step", "sweep", "campaigns", n)
	if err != nil {
		return err
	}
	s.settle(ctx)
	return nil
}

// AdsSchedule is ads_schedule: starts, ends, refunds, review retries, ad checkouts.
func (s *Sweeper) AdsSchedule(ctx context.Context) error {
	counts, err := s.Services.AdsSchedule(ctx)
	slog.InfoContext(ctx, "ads scheduled", "step", "sweep", "counts", counts)
	if err != nil {
		return err
	}
	s.settle(ctx)
	return nil
}
