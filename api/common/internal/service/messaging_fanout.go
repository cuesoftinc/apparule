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

type fanoutKey struct{}

// fanout collects the non-followers one call reached or tried to reach. The
// throttles answer from inside the transaction that then rolls back, so the
// attempt is read from here after it and written on its own.
type fanout struct {
	mu      sync.Mutex
	targets map[string]bool
}

// withFanout makes ctx carry a collector; the caller flushes it once its
// transaction has finished, whatever the outcome.
func withFanout(ctx context.Context) (context.Context, *fanout) {
	f := &fanout{targets: map[string]bool{}}
	return context.WithValue(ctx, fanoutKey{}, f), f
}

// noteStrangers records accounts that do not follow the sender as reached or
// attempted; a call with no collector (a path that does not flush) notes nothing.
func noteStrangers(ctx context.Context, ids ...string) {
	f, _ := ctx.Value(fanoutKey{}).(*fanout)
	if f == nil {
		return
	}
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
