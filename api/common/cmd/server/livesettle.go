package main

import (
	"context"
	"log/slog"
	"time"

	"golang.org/x/sync/singleflight"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
)

// liveSettleBudget bounds one on-demand read of the results lane: Go Live polls inside it.
const liveSettleBudget = 3 * time.Second

// liveSettle applies the live provider's answers waiting on the results lane while a host polls for the
// encoder address or the start, so Go Live does not wait for the per-minute sweep. Callers that arrive
// during a read share it; the lane's offsets make a repeat read harmless.
func liveSettle(lanes []lane) func(context.Context) {
	var results lane
	for _, l := range lanes {
		if l.Topic() == kafka.TopicResults {
			results = l
		}
	}
	if results == nil {
		return nil
	}
	var flights singleflight.Group
	return func(ctx context.Context) {
		_, _, _ = flights.Do("results", func() (any, error) {
			dctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), liveSettleBudget)
			defer cancel()
			if _, err := results.Drain(dctx, liveSettleBudget); err != nil {
				slog.WarnContext(ctx, "live settle did not read the results lane; the sweep continues", "step", "live_settle", "error", err)
			}
			return nil, nil
		})
	}
}
