package service

import (
	"context"
	"fmt"
	"net/http"
	"path"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

const (
	// storyVideoMaxMS is a story video's longest length (D67).
	storyVideoMaxMS = 15_000
	storyMaxViews   = 50
	// videoMaxBytes caps a video ticket (D68: 100 MiB).
	videoMaxBytes = 100 << 20
)

func forbidden(reason, message string) *Error {
	e := newErr(http.StatusForbidden, "forbidden", message)
	e.Details = map[string]any{"reason": reason}
	return e
}

// isAdult reads the account's age band: an account that has not answered is
// held to the 13 to 17 rules (D72, flows/trust-safety.md §3).
func isAdult(ctx context.Context, tx pgx.Tx, accountID string) (bool, error) {
	var band *string
	if err := tx.QueryRow(ctx, `SELECT age_band FROM account WHERE id = $1`, accountID).Scan(&band); err != nil {
		return false, err
	}
	return band != nil && *band == "18_plus", nil
}

// signStory signs the story's media after the transaction has closed.
func (s *Services) signStory(ctx context.Context, st *model.Story) {
	sign := s.mediaURL(ctx)
	st.Media.URL = sign(st.Media.Key)
	st.Media.PosterURL = s.thumb(ctx, st.Media.PosterKey)
}

func (s *Services) storyOut(ctx context.Context, rows []repository.StoryRow) []model.Story {
	out := make([]model.Story, len(rows))
	for i := range rows {
		out[i] = rows[i].Story
		s.signStory(ctx, &out[i])
	}
	return out
}

// StoryInput is POST /stories.
type StoryInput struct {
	MediaID     string  `json:"media_id"`
	Audience    string  `json:"audience"`
	TextOverlay *string `json:"text_overlay"`
	LookPostID  *string `json:"look_post_id"`
}

// CreateStory posts one photo or one video of at most 15 seconds the upload
// gate already allowed (D67).
func (s *Services) CreateStory(ctx context.Context, p *Principal, in StoryInput) (*model.Story, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if _, err := uuid.Parse(in.MediaID); err != nil {
		return nil, invalid("media_id is required")
	}
	if in.Audience == "" {
		in.Audience = "followers"
	}
	if in.Audience != "followers" && in.Audience != "everyone" {
		return nil, invalid("audience must be followers or everyone")
	}
	var text *string
	if in.TextOverlay != nil {
		t := strings.TrimSpace(*in.TextOverlay)
		if n := len([]rune(t)); n < 1 || n > 80 {
			return nil, invalid("text_overlay must be 1-80 characters")
		}
		text = &t
	}
	var lookID *string
	if in.LookPostID != nil && *in.LookPostID != "" {
		if _, err := uuid.Parse(*in.LookPostID); err != nil {
			return nil, invalid("look_post_id must be a post id")
		}
		lookID = in.LookPostID
	}

	// checked reads everything the post depends on; it runs before the copies
	// and again, to confirm nothing moved, in the transaction that posts.
	checked := func(tx pgx.Tx) (*repository.MediaRowFull, error) {
		if in.Audience == "everyone" {
			if p.DesignerID == nil {
				return nil, forbidden("designer_required", "Only designer accounts can post to everyone")
			}
			adult, err := isAdult(ctx, tx, p.AccountID)
			if err != nil {
				return nil, err
			}
			if !adult {
				return nil, forbidden("age_band", "Your story can only go to your followers")
			}
		}
		if err := repository.LockStoryCap(ctx, tx, p.AccountID); err != nil {
			return nil, err
		}
		n, oldest, err := repository.StoriesInWindow(ctx, tx, p.AccountID)
		if err != nil {
			return nil, err
		}
		if n >= repository.StoryWindow {
			wait := time.Hour
			if oldest != nil {
				wait = max(time.Second, oldest.Add(24*time.Hour).Sub(s.Now()))
			}
			return nil, rateLimited(wait, "You've reached today's limit of 30 stories")
		}
		media, err := repository.GetMediaFull(ctx, tx, []string{in.MediaID})
		if err != nil {
			return nil, err
		}
		if len(media) != 1 || media[0].AccountID != p.AccountID || media[0].Kind != "story" || media[0].Stage != "tmp" {
			return nil, invalid("The story must use media you uploaded for it")
		}
		m := &media[0]
		if m.MediaType == "video" && (m.DurationMS == nil || *m.DurationMS > storyVideoMaxMS) {
			e := newErr(http.StatusUnprocessableEntity, "video_too_long", "A story video can be up to 15 seconds")
			e.Details = map[string]any{"max_seconds": 15}
			return nil, e
		}
		if lookID != nil {
			if _, err := repository.GetPost(ctx, tx, p.AccountID, *lookID, nil); err != nil {
				return nil, invalid("look_post_id must be a post you can see")
			}
		}
		return m, nil
	}
	var media *repository.MediaRowFull
	if err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		media, err = checked(tx)
		return err
	}); err != nil {
		return nil, err
	}

	// The copies hold no connection; the row is written once they exist, under
	// an id chosen here.
	id := uuid.NewString()
	kind := "photo"
	ext := ".jpg"
	if media.MediaType == "video" {
		kind, ext = "video", ".mp4"
	}
	if e := path.Ext(media.Key); e != "" {
		ext = e
	}
	finalKey := fmt.Sprintf("%s/media/stories/%s%s", s.Store.Prefix(), id, ext)
	moves := [][2]string{{media.Key, finalKey}}
	var posterKey *string
	if media.PosterKey != nil {
		k := fmt.Sprintf("%s/media/stories/%s-poster.jpg", s.Store.Prefix(), id)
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
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		m, err := checked(tx)
		if err != nil {
			return err
		}
		var duration *int
		if kind == "video" {
			duration = m.DurationMS
		}
		if err := repository.InsertStory(ctx, tx, repository.NewStory{ID: id, AuthorID: p.AccountID, MediaID: m.ID, Key: finalKey,
			PosterKey: posterKey, Kind: kind, Width: m.Width, Height: m.Height, DurationMS: duration, Audience: in.Audience,
			Text: text, LookID: lookID}); err != nil {
			return err
		}
		used, err := repository.ConfirmStoryMedia(ctx, tx, m.ID, finalKey)
		if err != nil {
			return err
		}
		if !used {
			return conflict("media_used", "That upload was already used")
		}
		return nil
	})
	if err != nil {
		keys := []string{finalKey}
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
	return s.story(ctx, p, id)
}

// story reads one story as its caller sees it.
func (s *Services) story(ctx context.Context, p *Principal, id string) (*model.Story, error) {
	var row *repository.StoryRow
	if err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		row, err = repository.GetStoryFor(ctx, tx, p.AccountID, id)
		return err
	}); err != nil {
		return nil, err
	}
	out := s.storyOut(ctx, []repository.StoryRow{*row})
	return &out[0], nil
}

// StoryTray is the ring row (GET /stories/tray).
func (s *Services) StoryTray(ctx context.Context, p *Principal, pg Paging) (any, error) {
	var list []model.StoryTrayItem
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		list, err = repository.StoryTray(ctx, tx, p.AccountID, pg.Offset, pg.Limit+1)
		return err
	})
	out := page(list, pg)
	if err == nil && pg.Offset == 0 {
		out.Items = interleaveStoryAds(out.Items, s.storyAdGroups(ctx, p, len(out.Items)))
	}
	return out, err
}

// ProfileStories is GET /profiles/{username}/stories: not_found when the
// profile is not visible or has nothing the caller may see.
func (s *Services) ProfileStories(ctx context.Context, p *Principal, username string) (any, error) {
	var rows []repository.StoryRow
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		id, _, err := visibleProfile(ctx, tx, p, username)
		if err != nil {
			return err
		}
		if rows, err = repository.StoriesOf(ctx, tx, p.AccountID, id); err != nil {
			return err
		}
		if len(rows) == 0 {
			return repository.ErrNotFound
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	return map[string]any{"items": s.storyOut(ctx, rows)}, nil
}

// MarkStoriesSeen is POST /stories/views: at most 50 ids, absorbed past the
// per-minute limit, never an error for an id that cannot be seen.
func (s *Services) MarkStoriesSeen(ctx context.Context, p *Principal, ids []string) error {
	if len(ids) == 0 {
		return nil
	}
	if len(ids) > storyMaxViews {
		ids = ids[:storyMaxViews]
	}
	if err := s.take(ctx, p, ratelimit.Rule{Name: "views", Max: 600, Window: time.Minute}); err != nil {
		return nil
	}
	return s.as(ctx, p, func(tx pgx.Tx) error { return repository.MarkStoriesSeen(ctx, tx, p.AccountID, ids) })
}

// StoryViewers is the author's viewer list; not_found for anyone else, for a
// deleted story and for an expired one.
func (s *Services) StoryViewers(ctx context.Context, p *Principal, id string, pg Paging) (any, error) {
	var list []model.StoryViewer
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		h, err := repository.GetStoryHead(ctx, tx, id)
		if err != nil {
			return err
		}
		if h.AuthorID != p.AccountID || h.Deleted || h.Expired {
			return repository.ErrNotFound
		}
		list, err = repository.StoryViewers(ctx, tx, p.AccountID, h.ID, pg.Offset, pg.Limit+1)
		return err
	})
	return page(list, pg), err
}

// DeleteStory removes the author's story at once; anyone else gets not_found.
func (s *Services) DeleteStory(ctx context.Context, p *Principal, id string) error {
	return s.as(ctx, p, func(tx pgx.Tx) error {
		h, err := repository.GetStoryHead(ctx, tx, id)
		if err != nil {
			return err
		}
		if h.AuthorID != p.AccountID || h.Deleted {
			return repository.ErrNotFound
		}
		return repository.DeleteStory(ctx, tx, h.ID)
	})
}
