package service

import (
	"context"
	"fmt"
	"log/slog"
	"sort"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

// liveFramesHeld is how many scored frames are kept as a live report's
// evidence (flows/trust-safety.md §5): api/media writes one object per frame
// under live/<stream>/frames/ and keeps only the last three.
const liveFramesHeld = 3

// liveFrameKeys lists the last frames the gate scored for a live stream
// report's subject, oldest first; none for any other subject, a chat message
// of a stream or a stream whose frames are gone. Frame names sort in the order
// they were scored.
func (s *Services) liveFrameKeys(ctx context.Context, kind, subjectID string) []string {
	if kind != "live" || !repository.IsUUID(strings.TrimSpace(subjectID)) {
		return nil
	}
	stream := strings.ToLower(strings.TrimSpace(subjectID))
	objects, err := s.Store.List(ctx, fmt.Sprintf("%s/live/%s/frames/", s.Store.Prefix(), stream))
	if err != nil {
		slog.WarnContext(ctx, "live frames not listed", "step", "report", "stream", stream, "error", err)
		return nil
	}
	return lastFrames(objects)
}

func lastFrames(objects []storage.Object) []string {
	var keys []string
	for _, o := range objects {
		if strings.HasSuffix(o.Key, ".jpg") && !strings.Contains(o.Key, "..") {
			keys = append(keys, o.Key)
		}
	}
	sort.Strings(keys)
	if len(keys) > liveFramesHeld {
		keys = keys[len(keys)-liveFramesHeld:]
	}
	return keys
}

// holdCutFrames holds the last frames of a stream api/media cut for safety with
// the report the cut filed, so staff see what the gate saw (D85).
func (s *Services) holdCutFrames(ctx context.Context, streamID string) {
	keys := s.liveFrameKeys(ctx, "live", streamID)
	if len(keys) == 0 {
		return
	}
	var reportID string
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		reportID, err = repository.OpenSystemReport(ctx, tx, "live", streamID)
		return err
	}); err != nil || reportID == "" {
		return
	}
	copies := s.copyEvidence(ctx, reportID, keys)
	held := false
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		already, err := repository.HasEvidence(ctx, tx, "live", streamID)
		if err != nil || already {
			return err
		}
		held = true
		return repository.InsertEvidence(ctx, tx, repository.NewEvidence{ReportID: reportID, Kind: "live", SubjectID: streamID,
			Keys: copies, Until: s.Now().Add(repository.EvidenceHoldDays * 24 * time.Hour)})
	})
	if err != nil || !held {
		s.dropUnreferenced(ctx, copies...)
	}
	if err != nil {
		slog.WarnContext(ctx, "cut frames not held", "step", "live", "stream", streamID, "error", err)
	}
}
