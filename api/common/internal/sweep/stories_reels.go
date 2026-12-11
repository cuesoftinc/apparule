package sweep

import (
	"context"
	"log/slog"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// storyPurgeBatch bounds one pass of the story purge.
const storyPurgeBatch = 500

// Stories is stories_purge (data-model.md §7.1): a story removed by its
// author, or an hour past its expiry, leaves with its views and its objects.
func (s *Sweeper) Stories(ctx context.Context) error {
	var keys []string
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		keys, err = repository.PurgeStories(ctx, tx, storyPurgeBatch)
		return err
	})
	if err != nil {
		return err
	}
	for _, k := range keys {
		if err := s.Store.Delete(ctx, k); err != nil {
			slog.WarnContext(ctx, "story object not deleted", "step", "sweep", "error", err)
		}
	}
	slog.Log(ctx, idleLevel(int64(len(keys))), "stories purged", "step", "sweep", "objects", len(keys))
	return nil
}

// Media is media_resend (data-model.md §7.2): a transcode job still open after
// ten minutes is sent again with its request id, each wait doubling up to two
// hours, a job sent eight times fails as provider_unavailable (a late result
// still revives it), and a source video is deleted a day after its job is ready.
func (s *Sweeper) Media(ctx context.Context) error {
	var resent, spent int64
	var sources map[string]string
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		stuck, err := repository.StuckTranscodeJobs(ctx, tx, service.TranscodeResend, service.TranscodeResendLimit)
		if err != nil {
			return err
		}
		for _, id := range stuck {
			again, err := s.Services.ResendTranscode(ctx, tx, id)
			if err != nil {
				return err
			}
			if again {
				resent++
			}
		}
		sources, err = repository.SpentTranscodeSources(ctx, tx, 24*time.Hour)
		return err
	})
	if err != nil {
		return err
	}
	for id, key := range sources {
		if err := s.Store.Delete(ctx, key); err != nil {
			slog.WarnContext(ctx, "video source not deleted", "step", "sweep", "error", err)
			continue
		}
		if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error { return repository.MarkTranscodeSourceDeleted(ctx, tx, id) }); err != nil {
			return err
		}
		spent++
	}
	slog.Log(ctx, idleLevel(resent, spent), "media swept", "step", "sweep", "resent", resent, "sources_deleted", spent)
	s.settle(ctx)
	return nil
}
