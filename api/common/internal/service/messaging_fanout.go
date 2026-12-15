package service

import (
	"context"
	"log/slog"
	"sync"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// fanoutReachPerHour is the most accounts that do not follow the sender one
// account may reach or try to reach in an hour; the next one goes to the review
// queue with restrict_messaging available (flows/trust-safety.md §3, Fan-out).
const fanoutReachPerHour = 25

// fanout collects the non-followers one call reached or tried to reach. The
// throttles answer from inside the transaction that then rolls back, so the
// attempt is kept here and written on its own after the call.
type fanout struct {
	mu      sync.Mutex
	targets map[string]bool
}

// noteStrangers records accounts that do not follow the sender as reached or
// attempted by the transaction tx. Every path into a throttle runs in `as`, which
// owns the collector, so no entry point (message, story reply, group) can miss it.
func (s *Services) noteStrangers(tx pgx.Tx, ids ...string) {
	v, ok := s.fanouts.Load(tx)
	if !ok {
		slog.Warn("stranger attempt outside a counted transaction", "step", "fanout")
		return
	}
	f := v.(*fanout)
	f.mu.Lock()
	defer f.mu.Unlock()
	for _, id := range ids {
		f.targets[id] = true
	}
}

// flushFanout writes the attempts of one call outside any request transaction
// and files one open system report when the hour's reach passes the limit.
func (s *Services) flushFanout(ctx context.Context, p *Principal, f *fanout) {
	f.mu.Lock()
	ids := make([]string, 0, len(f.targets))
	for id := range f.targets {
		ids = append(ids, id)
	}
	f.mu.Unlock()
	if len(ids) == 0 {
		return
	}
	// A cancelled or timed-out request still counts: the write has its own short budget.
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 5*time.Second)
	defer cancel()
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		n, err := repository.RecordFanout(ctx, tx, p.AccountID, ids, time.Hour)
		if err != nil || n <= fanoutReachPerHour {
			return err
		}
		return repository.FileFanoutReport(ctx, tx, p.AccountID)
	})
	if err != nil {
		// The send already answered; the count is a safety net and never fails it.
		slog.WarnContext(ctx, "fan-out count not written", "step", "fanout", "error", err)
	}
}
