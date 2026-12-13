package liveprovider

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"os"
	"path/filepath"
	"time"
)

// publishRecording sends a stream's recording to storage once MediaMTX has
// closed it, and tells common where it is (live.state recording_ready), so the
// host can post it as a Reel. A stream that never sent media has none.
func (p *Provider) publishRecording(ctx context.Context, ch *channel) error {
	if p.cfg.RecordingsDir == "" {
		return nil
	}
	path, err := p.closedRecording(ctx, ch.StreamID)
	if err != nil || path == "" {
		return err
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	sum := sha256.Sum256(data)
	key := fmt.Sprintf("%s/live/%s/recording.mp4", p.blobs.Prefix(), ch.StreamID)
	if err := p.blobs.Put(ctx, key, data, "video/mp4"); err != nil {
		return err
	}
	seconds := 0
	if !ch.FirstConnected.IsZero() {
		seconds = max(0, int(p.cfg.Now().Sub(ch.FirstConnected).Seconds()))
	}
	return p.emit(ctx, "", StateMessage{
		StreamID: ch.StreamID, State: "recording_ready", DurationS: seconds,
		Recording: &ObjectRef{Bucket: p.blobs.Bucket(), Key: key, Size: len(data), ContentType: "video/mp4", SHA256: hex.EncodeToString(sum[:])},
	})
}

// closedRecording waits for the stream's recording file to stop growing and
// returns the largest one, or "" when none appears.
func (p *Provider) closedRecording(ctx context.Context, id string) (string, error) {
	dir := filepath.Join(p.cfg.RecordingsDir, "live", id)
	deadline := time.Now().Add(p.cfg.RecordingWait)
	last := map[string]int64{}
	for {
		files, _ := filepath.Glob(filepath.Join(dir, "*.mp4"))
		now := map[string]int64{}
		best, bestSize, settled := "", int64(-1), len(files) > 0
		for _, f := range files {
			info, err := os.Stat(f)
			if err != nil {
				settled = false
				continue
			}
			now[f] = info.Size()
			if info.Size() != last[f] || info.Size() == 0 {
				settled = false
			}
			if info.Size() > bestSize {
				best, bestSize = f, info.Size()
			}
		}
		if settled {
			return best, nil
		}
		last = now
		if time.Now().After(deadline) {
			if best != "" && bestSize > 0 {
				return best, nil
			}
			return "", nil
		}
		select {
		case <-ctx.Done():
			return "", ctx.Err()
		case <-time.After(500 * time.Millisecond):
		}
	}
}
