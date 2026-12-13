package main

import (
	"context"
	"log/slog"
	"time"

	"golang.org/x/sync/singleflight"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
)

const (
	// liveSettleBudget is how long one on-demand read waits for messages on the results lane.
	liveSettleBudget = 3 * time.Second
	// liveSettleWork is how long a message already taken may take to handle: cancelling it at the budget
	// would roll it back, and a handler slower than the budget would never finish.
	liveSettleWork = 25 * time.Second
)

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
			dctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), liveSettleWork)
			defer cancel()
			if _, err := results.Drain(dctx, liveSettleBudget); err != nil {
				slog.WarnContext(ctx, "live settle did not read the results lane; the sweep continues", "step", "live_settle", "error", err)
			}
			return nil, nil
		})
	}
}
