package service

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"path"
	"strconv"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/capability"
	"github.com/cuesoftinc/apparule/api/common/internal/currency"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

const (
	reelMinMS = 3_000
	reelMaxMS = 20_000
	// TranscodeResend is how long a job waits before it is sent again; each send doubles the wait up to
	// TranscodeResendLimit, and a job is sent transcodeAttempts times (about eight and a half hours) before it fails.
	TranscodeResend      = 10 * time.Minute
	TranscodeResendLimit = 2 * time.Hour
	transcodeAttempts    = 8
	// manifestTTL is how long a signed playback URL lives.
	manifestTTL = 15 * time.Minute
)

// PriceInput is the Money of POST /posts.
type PriceInput struct {
	AmountMinor int64  `json:"amount_minor"`
	Currency    string `json:"currency"`
}

// priceOf validates an optional price: positive minor units in a known ISO
// 4217 currency (C37).
func priceOf(in *PriceInput) (*int64, string, error) {
	if in == nil {
		return nil, "", nil
	}
	code := strings.ToUpper(strings.TrimSpace(in.Currency))
	if in.AmountMinor <= 0 || !currency.Known(code) {
		return nil, "", invalid("price must be a positive amount in a supported currency")
	}
	amount := in.AmountMinor
	return &amount, code, nil
}

var errPriceCurrency = newErr(http.StatusUnprocessableEntity, "price_currency_missing",
	"Give the price its currency, or add your country to your profile")

// legacyPrice is a bare base_price_cents in the designer's own currency (the
// profile country's); with no country to read it from the price is refused,
// never assumed to be naira.
func (s *Services) legacyPrice(ctx context.Context, p *Principal, cents int64) (*int64, string, error) {
	if cents <= 0 {
		return nil, "", invalid("base_price_cents must be positive or null")
	}
	var code string
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		facts, err := repository.AdvertiserOf(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		if c, ok := country(facts.Country); ok && currency.Known(c.Currency) {
			code = c.Currency
		}
		return nil
	})
	if err != nil {
		return nil, "", err
	}
	if code == "" {
		return nil, "", errPriceCurrency
	}
	return &cents, code, nil
}

// hlsURL is the API-served playlist URL of a master key, when the API serves playlists.
func (s *Services) hlsURL(key string) (string, bool) {
	if s.HLS == nil {
		return "", false
	}
	return s.HLS.ManifestURL(key)
}

// signReels signs the poster and playback URLs a read left as keys.
func (s *Services) signReels(ctx context.Context, reels []model.Reel) {
	sign := s.mediaURL(ctx)
	for i := range reels {
		v := &reels[i]
		if v.PosterKey != "" {
			v.Playback.PosterURL = sign(v.PosterKey)
		}
		if u, ok := s.reelManifestURL(ctx, v.ManifestKey); ok {
			v.Playback.ManifestURL = u
		}
	}
}

// reelManifestURL is the playback URL of a master playlist key: the API-served
// playlist when the API serves them, else a signed store URL.
func (s *Services) reelManifestURL(ctx context.Context, key string) (string, bool) {
	if key == "" {
		return "", false
	}
	if u, ok := s.hlsURL(key); ok {
		return u, true
	}
	if u, err := s.Store.SignedURL(ctx, key, manifestTTL); err == nil {
		return u, true
	}
	return "", false
}

// PostOrReel is GET /posts/{id}: a Reel or replay answers with its playback;
// any other post answers as before. A post that is not ready is not_found to
// everyone but its author. The kind, the post with its parts and engagement,
// and the Reel are read in one round trip; the kind picks the answer.
func (s *Services) PostOrReel(ctx context.Context, p *Principal, id string) (any, error) {
	if !repository.IsUUID(id) {
		return nil, repository.ErrNotFound
	}
	var kind string
	var post func() (*model.Post, error)
	var reel func() (*model.Reel, error)
	var meta map[string]repository.FeedMeta
	if err := s.DB.AccountPipeline(ctx, p.AccountID, func(pl *repository.Pipeline) error {
		return pl.Send(ctx, func(b *pgx.Batch) {
			repository.QueuePostKind(b, &kind, id)
			post = repository.QueueGetPost(b, p.AccountID, id, nil)
			repository.QueueFeedMeta(b, &meta, p.AccountID, []string{id})
			reel = repository.QueueGetReel(b, p.AccountID, id)
		})
	}); err != nil {
		return nil, err
	}
	switch kind {
	case "":
		return nil, repository.ErrNotFound
	case "image":
		got, err := post()
		if err != nil {
			return nil, err
		}
		s.signPosts(ctx, []model.Post{*got}) // copies the header; Media shares the backing array
		m := meta[id]
		return &model.FeedItem{Post: *got, Kind: kind, ViewCount: m.ViewCount, RepostCount: m.RepostCount, Reposted: m.Reposted}, nil
	}
	got, err := reel()
	if err != nil {
		return nil, err
	}
	reels := []model.Reel{*got}
	s.signReels(ctx, reels)
	return &reels[0], nil
}

// ranked reads a frozen ranking (the feed's snapshot, 24 hours) and hydrates
// one page of Reels from it; the order is frozen, the counts stay live.
func (s *Services) rankedReels(ctx context.Context, p *Principal, fingerprint, cursor string, limit int, withReposts bool,
	rank func(tx pgx.Tx) ([]string, error)) (model.Page[model.Reel], error) {
	var out model.Page[model.Reel]
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		snapshotID, offset := "", 0
		var ids []string
		if raw, err := base64.RawURLEncoding.DecodeString(cursor); err == nil && cursor != "" {
			if id, off, ok := strings.Cut(string(raw), ":"); ok {
				if n, err := strconv.Atoi(off); err == nil && n >= 0 {
					if list, err := repository.LoadSnapshot(ctx, tx, id, p.AccountID, fingerprint); err == nil {
						snapshotID, offset, ids = id, n, list
					}
				}
			}
		}
		if snapshotID == "" {
			list, err := rank(tx)
			if err != nil {
				return err
			}
			if snapshotID, err = repository.SaveSnapshot(ctx, tx, p.AccountID, fingerprint, list); err != nil {
				return err
			}
			ids = list
		}
		end := min(offset+limit, len(ids))
		if offset > end {
			offset = end
		}
		shownIDs, err := repository.WithoutNotInterested(ctx, tx, p.AccountID, ids[offset:end])
		if err != nil {
			return err
		}
		reels, err := repository.ReelsByIDs(ctx, tx, p.AccountID, shownIDs)
		if err != nil {
			return err
		}
		if withReposts && len(reels) > 0 {
			shown := make([]string, len(reels))
			for i := range reels {
				shown[i] = reels[i].ID
			}
			by, err := repository.RepostedBy(ctx, tx, p.AccountID, shown)
			if err != nil {
				return err
			}
			for i := range reels {
				if r, ok := by[reels[i].ID]; ok {
					r := r
					reels[i].RepostedBy = &r
				}
			}
		}
		out.Items = reels
		if end < len(ids) {
			next := base64.RawURLEncoding.EncodeToString([]byte(fmt.Sprintf("%s:%d", snapshotID, end)))
			out.NextCursor = &next
		}
		return nil
	})
	s.signReels(ctx, out.Items)
	if out.Items == nil {
		out.Items = []model.Reel{}
	}
	return out, err
}

// ForYouReels is GET /reels.
func (s *Services) ForYouReels(ctx context.Context, p *Principal, cursor string, limit int) (model.Page[model.Reel], error) {
	return s.rankedReels(ctx, p, "reels:for_you", cursor, limit, false, func(tx pgx.Tx) ([]string, error) {
		return repository.ForYouReelIDs(ctx, tx, p.AccountID, rankDepth)
	})
}

// FollowingReels is GET /reels/following.
func (s *Services) FollowingReels(ctx context.Context, p *Principal, cursor string, limit int) (model.Page[model.Reel], error) {
	return s.rankedReels(ctx, p, "reels:following", cursor, limit, true, func(tx pgx.Tx) ([]string, error) {
		return repository.FollowingReelIDs(ctx, tx, p.AccountID, rankDepth)
	})
}

// ProfileReels is GET /profiles/{username}/reels: the profile's visibility
// rule, a designer's Reels (a regular account has none, but exists).
func (s *Services) ProfileReels(ctx context.Context, p *Principal, username string, pg Paging) (any, error) {
	var list []model.Reel
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		_, d, err := visibleProfile(ctx, tx, p, username)
		if err != nil || d == nil {
			return err
		}
		list, err = repository.ReelsByDesigner(ctx, tx, p.AccountID, d.ID, pg.Offset, pg.Limit+1)
		return err
	})
	if len(list) > pg.Limit {
		s.signReels(ctx, list[:pg.Limit])
	} else {
		s.signReels(ctx, list)
	}
	return page(list, pg), err
}

// ViewInput is one entry of POST /posts/{id}/views.
type ViewInput struct {
	PostID    string `json:"post_id"`
	WatchedMS int64  `json:"watched_ms"`
}

// ReelViews counts qualifying views: 3 seconds watched or half the clip, once
// per account per 24 hours, never the author's own. It never fails or says
// why, so the rule is never learned (D68).
func (s *Services) ReelViews(ctx context.Context, p *Principal, firstID string, views []ViewInput) {
	if len(views) == 0 {
		return
	}
	if len(views) > 20 {
		views = views[:20]
	}
	if s.take(ctx, p, ratelimit.Rule{Name: "views", Max: 600, Window: time.Minute}) != nil {
		return
	}
	seen := map[string]bool{}
	for _, v := range views {
		if seen[v.PostID] || v.WatchedMS <= 0 {
			continue
		}
		seen[v.PostID] = true
		if _, err := uuid.Parse(v.PostID); err != nil {
			continue
		}
		err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
			duration, author, err := repository.ReelForView(ctx, tx, p.AccountID, v.PostID)
			if err != nil {
				return err
			}
			watched := min(v.WatchedMS, int64(duration))
			if author == p.AccountID || (watched < reelMinMS && watched*2 < int64(duration)) {
				return nil
			}
			_, err = repository.CountReelView(ctx, tx, v.PostID, p.AccountID)
			return err
		})
		if err != nil && !errors.Is(err, repository.ErrNotFound) {
			slog.WarnContext(ctx, "reel view not counted", "step", "views", "error", err)
		}
	}
}

// requireReelDesigner is the rule of D65: Reels are for designer accounts.
func requireReelDesigner(p *Principal) (string, error) {
	if p.DesignerID == nil {
		return "", forbidden("designer_required", "Reels are for designer accounts")
	}
	return *p.DesignerID, nil
}

// CreateReel is POST /posts with kind reel: one video the gate allowed,
// 3 to 90 seconds; the post waits, hidden from every feed, until its
// transcode is ready (D68, D69).
func (s *Services) CreateReel(ctx context.Context, p *Principal, in PostInput) (*model.Reel, error) {
	designerID, err := requireReelDesigner(p)
	if err != nil {
		return nil, err
	}
	if err := active(p); err != nil {
		return nil, err
	}
	if err := s.require(capability.Reels); err != nil {
		return nil, err
	}
	in.Caption = strings.TrimSpace(in.Caption)
	if in.Caption == "" || len([]rune(in.Caption)) > 500 {
		return nil, invalid("Caption must be 1-500 characters")
	}
	if len(in.Media) != 1 {
		return nil, invalid("A Reel is exactly one video")
	}
	turnaround := 14
	if in.TurnaroundDays != nil {
		turnaround = *in.TurnaroundDays
	}
	if turnaround < 1 || turnaround > 365 {
		return nil, invalid("turnaround_days must be 1-365")
	}
	price, code, err := priceOf(in.Price)
	if err != nil {
		return nil, err
	}
	if in.Price == nil && in.BasePriceCents != nil {
		if price, code, err = s.legacyPrice(ctx, p, *in.BasePriceCents); err != nil {
			return nil, err
		}
	}
	tags := cleanTags(in.StyleTags)
	mediaID := in.Media[0].MediaID
	if mediaID == "" {
		mediaID = mediaIDFromURL(in.Media[0].URL)
	}

	checked := func(tx pgx.Tx) (*repository.MediaRowFull, string, error) {
		n, err := repository.CountPostsToday(ctx, tx, designerID)
		if err != nil {
			return nil, "", err
		}
		if n >= s.Config.Limits.PostsPerDay {
			return nil, "", rateLimited(time.Hour, "You've posted the most for today")
		}
		media, err := repository.GetMediaFull(ctx, tx, []string{mediaID})
		if err != nil {
			return nil, "", err
		}
		if len(media) != 1 || media[0].AccountID != p.AccountID || media[0].Kind != "reel" || media[0].Stage != "tmp" || media[0].MediaType != "video" {
			return nil, "", invalid("The Reel must use a video you uploaded for it")
		}
		m := &media[0]
		if m.DurationMS == nil || *m.DurationMS < reelMinMS {
			e := newErr(http.StatusUnprocessableEntity, "video_too_short", "A Reel must be at least 3 seconds")
			e.Details = map[string]any{"min_seconds": 3}
			return nil, "", e
		}
		if *m.DurationMS > reelMaxMS {
			e := newErr(http.StatusUnprocessableEntity, "video_too_long", "Reels can be up to 20 seconds")
			e.Details = map[string]any{"max_seconds": 20}
			return nil, "", e
		}
		display, err := repository.DesignerByID(ctx, tx, designerID)
		if err != nil {
			return nil, "", err
		}
		return m, display.DisplayName, nil
	}
	var media *repository.MediaRowFull
	var designerName string
	if err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		media, designerName, err = checked(tx)
		return err
	}); err != nil {
		return nil, err
	}
	alt := strings.TrimSpace(in.Media[0].AltText)
	if alt == "" {
		alt = "Reel by " + designerName
	}

	postID, jobID := uuid.NewString(), uuid.NewString()
	ext := path.Ext(media.Key)
	if ext == "" {
		ext = ".mp4"
	}
	sourceKey := fmt.Sprintf("%s/media/source/%s/0%s", s.Store.Prefix(), postID, ext)
	moves := [][2]string{{media.Key, sourceKey}}
	var posterKey *string
	if media.PosterKey != nil {
		k := fmt.Sprintf("%s/media/video/%s/upload-poster.jpg", s.Store.Prefix(), postID)
		posterKey = &k
		moves = append(moves, [2]string{*media.PosterKey, k})
	}
	for i, m := range moves {
		if err := s.Store.Copy(ctx, m[0], m[1]); err != nil {
			for _, done := range moves[:i] {
				_ = s.Store.Delete(ctx, done[1])
			}
			return nil, err
		}
	}
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		m, _, err := checked(tx)
		if err != nil {
			return err
		}
		requestID := uuid.NewString()
		if err := repository.InsertReel(ctx, tx, repository.NewReel{ID: postID, DesignerID: designerID, Caption: in.Caption, StyleTags: tags,
			BasePriceCents: price, Currency: code, TurnaroundDays: turnaround, DurationMS: *m.DurationMS, Width: m.Width, Height: m.Height,
			AltText: alt, SourceKey: sourceKey, PosterKey: posterKey, JobRequestID: requestID, JobID: jobID, OwnerID: p.AccountID}); err != nil {
			return err
		}
		used, err := repository.ConfirmStoryMedia(ctx, tx, m.ID, sourceKey)
		if err != nil {
			return err
		}
		if !used {
			return conflict("media_used", "That upload was already used")
		}
		return repository.EnqueueRequest(ctx, tx, kafka.EventMediaTranscodeRequested, jobID, requestID,
			s.transcodeRequest(jobID, postID, p.AccountID, sourceKey, *m.DurationMS, m.Width, m.Height, m.Size, posterKey))
	})
	if err != nil {
		keys := []string{sourceKey}
		if posterKey != nil {
			keys = append(keys, *posterKey)
		}
		s.dropUnreferenced(ctx, keys...)
		return nil, err
	}
	_ = s.Store.Delete(ctx, media.Key)
	if media.PosterKey != nil {
		_ = s.Store.Delete(ctx, *media.PosterKey)
	}
	var reel *model.Reel
	err = s.as(ctx, p, func(tx pgx.Tx) (err error) {
		reel, err = repository.GetReel(ctx, tx, p.AccountID, postID)
		return err
	})
	if err != nil {
		return nil, err
	}
	reels := []model.Reel{*reel}
	s.signReels(ctx, reels)
	return &reels[0], nil
}

func cleanTags(in []string) []string {
	tags := make([]string, 0, len(in))
	for _, t := range in {
		if t = strings.ToLower(strings.TrimSpace(t)); t != "" && len(tags) < 10 {
			tags = append(tags, t)
		}
	}
	return tags
}

// transcodeRequest is media.transcode_requested (contract/media.transcode_requested.schema.json).
func (s *Services) transcodeRequest(jobID, postID, ownerID, sourceKey string, durationMS, width, height int, size int64, posterKey *string) map[string]any {
	source := map[string]any{
		"object":      map[string]any{"bucket": s.Store.Bucket(), "key": sourceKey, "size": size, "content_type": "video/mp4"},
		"width":       width,
		"height":      height,
		"duration_ms": durationMS,
	}
	if posterKey != nil {
		source["poster"] = map[string]any{"bucket": s.Store.Bucket(), "key": *posterKey, "content_type": "image/jpeg"}
	}
	return map[string]any{
		"job_id": jobID, "post_id": postID, "owner_id": ownerID, "purpose": "reel", "source": source,
		"output_prefix": fmt.Sprintf("%s/media/video/%s/", s.Store.Prefix(), postID),
	}
}

// OnTranscodeResult applies api/media's verdict on a job (media.transcode_result):
// the first result per request wins, a stale or repeated one changes nothing.
func (s *Services) OnTranscodeResult(ctx context.Context, raw json.RawMessage) error {
	var msg struct {
		JobID       string  `json:"job_id"`
		PostID      string  `json:"post_id"`
		State       string  `json:"state"`
		ProviderJob *string `json:"provider_job"`
		HLSPrefix   *string `json:"hls_prefix"`
		Poster      *struct {
			Bucket string `json:"bucket"`
			Key    string `json:"key"`
		} `json:"poster"`
		DurationMS *int    `json:"duration_ms"`
		ErrorCode  *string `json:"error_code"`
	}
	if err := json.Unmarshal(raw, &msg); err != nil {
		return err
	}
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		if first, err := s.firstResult(ctx, tx, kafka.EventMediaTranscodeResult); err != nil || !first {
			return err
		}
		job, err := repository.LockTranscodeJob(ctx, tx, msg.JobID)
		if errors.Is(err, repository.ErrNotFound) {
			return nil
		}
		if err != nil {
			return err
		}
		if job.PostID != msg.PostID || job.State == "ready" {
			return nil
		}
		// A job given up on only because the provider was away is revived by a late ready result: the ladder exists.
		revive := job.State == "failed" && job.ErrorCode == "provider_unavailable" && msg.State == "ready"
		if job.State == "failed" && !revive {
			return nil
		}
		var poster *string
		if msg.Poster != nil {
			poster = &msg.Poster.Key
		}
		if msg.State == "ready" && !s.transcodeOutputsOwned(job.PostID, msg.HLSPrefix, msg.Poster) {
			code := "transcode_failed"
			return repository.FinishTranscode(ctx, tx, job, false, msg.ProviderJob, nil, nil, nil, &code)
		}
		if err := repository.FinishTranscode(ctx, tx, job, msg.State == "ready", msg.ProviderJob, msg.HLSPrefix, poster, msg.DurationMS, msg.ErrorCode); err != nil {
			return err
		}
		if msg.State == "ready" && poster != nil {
			// The Reel's poster is the picture the tagger reads.
			caption, err := repository.PostCaption(ctx, tx, job.PostID)
			if err != nil {
				return err
			}
			return s.queuePostTags(ctx, tx, job.PostID, caption, []string{*poster})
		}
		return nil
	})
}

// transcodeOutputsOwned is true when a ready result names only what this
// Reel's job may have written: the ladder under <store prefix>/media/video/<post>/,
// and a poster in the store's own bucket under that same prefix.
func (s *Services) transcodeOutputsOwned(postID string, hlsPrefix *string, poster *struct {
	Bucket string `json:"bucket"`
	Key    string `json:"key"`
}) bool {
	want := fmt.Sprintf("%s/media/video/%s/", s.Store.Prefix(), postID)
	if hlsPrefix == nil || *hlsPrefix != want {
		return false
	}
	return poster == nil || (poster.Bucket == s.Store.Bucket() && strings.HasPrefix(poster.Key, want) && !strings.Contains(poster.Key, ".."))
}

// OnTranscodeResultFailed fails the job whose result could not be stored.
func (s *Services) OnTranscodeResultFailed(ctx context.Context, raw json.RawMessage, _ error) error {
	var msg struct {
		JobID string `json:"job_id"`
	}
	if err := json.Unmarshal(raw, &msg); err != nil {
		return err
	}
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		job, err := repository.LockTranscodeJob(ctx, tx, msg.JobID)
		if errors.Is(err, repository.ErrNotFound) || (err == nil && job.State != "queued" && job.State != "processing") {
			return nil
		}
		if err != nil {
			return err
		}
		code := "transcode_failed"
		return repository.FinishTranscode(ctx, tx, job, false, nil, nil, nil, nil, &code)
	})
}

// ResendTranscode sends a job that is due again with the same request id;
// a job sent eight times fails as provider_unavailable, and a late ready result
// still revives it (data-model.md §7.2). It runs inside the sweep's system transaction.
func (s *Services) ResendTranscode(ctx context.Context, tx pgx.Tx, id string) (resent bool, err error) {
	job, err := repository.LockTranscodeJob(ctx, tx, id)
	if err != nil {
		return false, err
	}
	if job.State != "queued" && job.State != "processing" {
		return false, nil
	}
	if job.Attempts+1 >= transcodeAttempts {
		code := "provider_unavailable"
		return false, repository.FinishTranscode(ctx, tx, job, false, nil, nil, nil, nil, &code)
	}
	if err := repository.TouchTranscodeJob(ctx, tx, job.ID); err != nil {
		return false, err
	}
	return true, repository.EnqueueRequest(ctx, tx, kafka.EventMediaTranscodeRequested, job.ID, job.RequestID,
		s.transcodeRequest(job.ID, job.PostID, job.OwnerID, job.SourceKey, job.DurationMS, job.SourceWidth, job.SourceHeight, 0, job.PosterKey))
}

// videoRef is the video of media.uploaded: the gateway's re-encoded clip.
type videoRef struct {
	Object struct {
		Bucket string `json:"bucket"`
		Key    string `json:"key"`
		Size   int64  `json:"size"`
	} `json:"object"`
	Width      int `json:"width"`
	Height     int `json:"height"`
	DurationMS int `json:"duration_ms"`
	Poster     *struct {
		Bucket string `json:"bucket"`
		Key    string `json:"key"`
	} `json:"poster"`
}

// objectInTmp reports whether an object sits in this environment's bucket under tmp/.
func (s *Services) objectInTmp(bucket, key string) bool {
	return bucket == s.Store.Bucket() && strings.HasPrefix(key, storage.TmpPrefix(s.Store))
}

// inTmp reports whether a clip's objects sit in this environment's tmp/.
func (s *Services) inTmp(v *videoRef) bool {
	if !s.objectInTmp(v.Object.Bucket, v.Object.Key) {
		return false
	}
	return v.Poster == nil || s.objectInTmp(v.Poster.Bucket, v.Poster.Key)
}

// deleteLadder removes a deleted Reel's HLS files; a prefix is never empty or shared.
func (s *Services) deleteLadder(ctx context.Context, prefix string) {
	if prefix == "" || !strings.HasSuffix(prefix, "/") {
		return
	}
	objects, err := s.Store.List(ctx, prefix)
	if err != nil {
		slog.WarnContext(ctx, "reel files not listed", "step", "delete", "error", err)
		return
	}
	for _, o := range objects {
		_ = s.Store.Delete(ctx, o.Key)
	}
}
