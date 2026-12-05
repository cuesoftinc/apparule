package sweep

import (
	"context"
	"fmt"
	"log/slog"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// SocialRetention runs daily (system-design.md §6.12): each part of the social
// set's retention adds its step to steps. This one holds the evidence-hold
// part: a hold ends 30 days after the report, and its copies under evidence/
// go with it.
func (s *Sweeper) SocialRetention(ctx context.Context) error {
	counts := map[string]int64{}
	var keys []string
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		for name, step := range s.socialSteps() {
			k, n, err := step(ctx, tx)
			if err != nil {
				return fmt.Errorf("%s: %w", name, err)
			}
			keys = append(keys, k...)
			counts[name] = n
		}
		return nil
	})
	if err != nil {
		return err
	}
	var tally objectTally
	for _, k := range keys {
		tally.delete(ctx, s.Store, k, s.Now())
	}
	counts["objects"] = tally.deleted
	if tally.failed > 0 {
		slog.Warn("social retention swept partially", "step", "sweep", "counts", counts, "failures", tally.failed)
		return fmt.Errorf("social retention partial: %d object deletions failed", tally.failed)
	}
	slog.Info("social retention swept", "step", "sweep", "counts", counts)
	return nil
}

type retentionStep func(ctx context.Context, tx pgx.Tx) (keys []string, rows int64, err error)

func (s *Sweeper) socialSteps() map[string]retentionStep {
	return map[string]retentionStep{
		"evidence_holds": func(ctx context.Context, tx pgx.Tx) ([]string, int64, error) {
			keys, n, err := repository.ExpireEvidence(ctx, tx)
			return keys, int64(n), err
		},
	}
}
