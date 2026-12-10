package sweep

import (
	"context"
	"log/slog"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/metrics"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// moneyAttentions are the kinds of unresolved payment outcome; each reports 0
// when none is open, so a monitor sees the gauge fall instead of going stale.
var moneyAttentions = []string{"refund_needed", "not_applied"}

// Observe emits the gauges that only the database can answer (system-design.md
// §9.3): the age of the oldest unpublished outbox row and the unresolved money
// outcomes. It runs with the captures pass, so a quiet system still reports.
// A read that fails is logged and skipped; it never fails the sweep.
func (s *Sweeper) Observe(ctx context.Context) {
	var oldest time.Duration
	var money []repository.UnresolvedMoney
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		if oldest, err = repository.OutboxOldestUnpublished(ctx, tx); err != nil {
			return err
		}
		money, err = repository.UnresolvedMoneyOutcomes(ctx, tx)
		return err
	})
	if err != nil {
		slog.WarnContext(ctx, "gauges not read; the next pass retries", "step", "sweep", "error", err)
		return
	}
	emitGauges(oldest, money)
}

func emitGauges(oldest time.Duration, money []repository.UnresolvedMoney) {
	metrics.Gauge(metrics.OutboxUnpublishedAge, oldest.Seconds())
	open := map[string]repository.UnresolvedMoney{}
	for _, m := range money {
		open[m.Attention] = m
	}
	for _, attention := range moneyAttentions {
		m := open[attention]
		tag := "attention:" + attention
		metrics.Gauge(metrics.MoneyUnresolved, float64(m.Count), tag)
		metrics.Gauge(metrics.MoneyUnresolvedAge, m.Oldest.Seconds(), tag)
	}
	metrics.Flush()
}
