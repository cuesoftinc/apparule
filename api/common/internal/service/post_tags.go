package service

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
	"github.com/cuesoftinc/apparule/api/common/internal/tagging"
)

// ── Post categories (ruling R120; docs/api.md §5) ────────────────────────

const (
	// tagImages is how many of a post's pictures the model reads.
	tagImages = 3
	// maxPostTags is how many tags a post keeps.
	maxPostTags = 10
	// tagSuggestionsPerMinute caps the composer's suggestions per account.
	tagSuggestionsPerMinute = 20
	// suggestionBudget is how long the composer waits for a suggestion.
	suggestionBudget = 25 * time.Second
	// tagBackfillBatch and tagBackfillMax bound one backfill pass.
	tagBackfillBatch = 100
	tagBackfillMax   = 1000
	// tagPassMax bounds the posts one captures pass queues.
	tagPassMax = 20
	// tagRequeueAfter is how long a queued tagging may still be in flight:
	// requeue leaves younger ones alone.
	tagRequeueAfter = time.Hour
)

// ParseCategory is explore's category word: ok is false for one that is not a category.
func ParseCategory(name string) (string, bool) {
	name = strings.TrimSpace(name)
	return name, name == "" || repository.ValidCategory(name)
}

// postTagRequest is social.post_tag_requested (contract/social.post_tag_requested.schema.json).
func postTagRequest(postID, caption string, keys []string) map[string]any {
	if utf8.RuneCountInString(caption) > 500 {
		caption = string([]rune(caption)[:500])
	}
	if len(keys) > tagImages {
		keys = keys[:tagImages]
	}
	return map[string]any{"post_id": postID, "images": keys, "caption": caption}
}

// queuePostTags queues the tagging of a post once, from a transaction that is
// not the one that wrote the post (a Reel that became ready, the backfill).
// Nothing is queued where no model is set, and a post that already has an
// audience tag or was queued before is left alone.
func (s *Services) queuePostTags(ctx context.Context, tx pgx.Tx, postID, caption string, keys []string) error {
	if s.Tagger == nil || len(keys) == 0 {
		return nil
	}
	first, err := repository.MarkTagsRequested(ctx, tx, postID)
	if err != nil || !first {
		return err
	}
	return repository.Enqueue(ctx, tx, kafka.EventSocialPostTagRequested, postID, postTagRequest(postID, caption, keys))
}

// wantsTags is true when publishing a post with these tags should queue its tagging.
func (s *Services) wantsTags(tags []string, keys []string) bool {
	return s.Tagger != nil && len(keys) > 0 && !tagging.HasAudience(tags)
}

// OnPostTagRequested reads a post's pictures into tags and merges them into
// the tags the poster typed. The model being unreachable is retried by the
// consumer; a post nothing could be read for keeps the tags it has.
func (s *Services) OnPostTagRequested(ctx context.Context, raw json.RawMessage) error {
	var msg struct {
		PostID  string   `json:"post_id"`
		Images  []string `json:"images"`
		Caption string   `json:"caption"`
	}
	if err := json.Unmarshal(raw, &msg); err != nil {
		return err
	}
	if s.Tagger == nil {
		slog.WarnContext(ctx, "post not tagged: no model is configured", "step", "tagging", "post_id", msg.PostID)
		return nil
	}
	var pictures []tagging.Picture
	for _, key := range msg.Images {
		key := key
		if !s.garmentKeyOwned(&key) {
			slog.WarnContext(ctx, "post tagging skipped a picture outside this environment", "step", "tagging", "post_id", msg.PostID)
			continue
		}
		data, err := s.Store.Get(ctx, key)
		if errors.Is(err, storage.ErrMissing) {
			continue
		}
		if err != nil {
			return err
		}
		if mt := tagging.MediaType(data); mt != "" {
			pictures = append(pictures, tagging.Picture{MediaType: mt, Data: data})
		}
	}
	if len(pictures) == 0 {
		slog.WarnContext(ctx, "post not tagged: no picture could be read", "step", "tagging", "post_id", msg.PostID)
		return nil
	}
	result, err := s.Tagger.Read(ctx, pictures, msg.Caption)
	if err != nil {
		return err
	}
	if result.Empty() {
		slog.WarnContext(ctx, "post not tagged: the model could not say", "step", "tagging", "post_id", msg.PostID)
		return nil
	}
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		_, err := repository.MergePostTags(ctx, tx, msg.PostID, func(existing []string) []string {
			return tagging.Merge(existing, result, maxPostTags)
		})
		return err
	})
}

// OnPostTagRequestedFailed records a tagging that kept failing: the post keeps its own tags.
func (s *Services) OnPostTagRequestedFailed(ctx context.Context, raw json.RawMessage, cause error) error {
	var msg struct {
		PostID string `json:"post_id"`
	}
	_ = json.Unmarshal(raw, &msg)
	slog.WarnContext(ctx, "post not tagged: the model kept failing", "step", "tagging", "post_id", msg.PostID, "error", cause)
	return nil
}

// PostTagsBackfill queues every published post with no audience tag (job
// post_tags_backfill): one with no tags and one whose poster typed only other
// words. It only counts them unless POST_TAGS_BACKFILL=write; requeue first
// queues again the posts an earlier tagging left without an audience tag. A
// pass is bounded, so a long backlog takes several passes and an empty one
// changes nothing.
func (s *Services) PostTagsBackfill(ctx context.Context) error {
	if !s.Config.Tagging.BackfillWrite {
		var n int
		err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
			n, err = repository.CountPostsToTag(ctx, tx)
			return err
		})
		slog.InfoContext(ctx, "post tags backfill dry run: nothing written", "step", "sweep", "posts_without_audience", n, "model_set", s.Tagger != nil)
		return err
	}
	if s.Tagger == nil {
		return errors.New("post tags backfill needs ANTHROPIC_API_KEY")
	}
	if s.Config.Tagging.BackfillRequeue {
		var n int64
		if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
			n, err = repository.RequeuePostTags(ctx, tx, tagRequeueAfter)
			return err
		}); err != nil {
			return err
		}
		slog.InfoContext(ctx, "post tags backfill requeued", "step", "sweep", "requeued", n)
	}
	queued, err := s.queueUntaggedPosts(ctx, tagBackfillMax)
	slog.InfoContext(ctx, "post tags backfill", "step", "sweep", "queued", queued)
	return err
}

// QueueUntaggedPosts is the captures job's share of the backfill: with
// POST_TAGS_BACKFILL=write and a model set, each pass queues a few posts that
// have no audience tag, so one published while the model was off, or written
// by the seed, still reaches Women and Men. Elsewhere it does nothing.
func (s *Services) QueueUntaggedPosts(ctx context.Context) (int, error) {
	if !s.Config.Tagging.BackfillWrite || s.Tagger == nil {
		return 0, nil
	}
	return s.queueUntaggedPosts(ctx, tagPassMax)
}

// queueUntaggedPosts queues up to max posts PostsToTag lists, in batches.
func (s *Services) queueUntaggedPosts(ctx context.Context, max int) (int, error) {
	queued := 0
	for queued < max {
		batch := min(tagBackfillBatch, max-queued)
		n, listed := 0, 0
		err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
			posts, err := repository.PostsToTag(ctx, tx, batch)
			if err != nil {
				return err
			}
			listed = len(posts)
			for _, p := range posts {
				if len(p.Keys) == 0 {
					// Nothing to read: it is never listed again.
					if _, err := repository.MarkTagsRequested(ctx, tx, p.ID); err != nil {
						return err
					}
					continue
				}
				if err := s.queuePostTags(ctx, tx, p.ID, p.Caption, p.Keys); err != nil {
					return err
				}
				n++
			}
			return nil
		})
		if err != nil {
			return queued, err
		}
		queued += n
		if listed < batch {
			break
		}
	}
	return queued, nil
}

// TagSuggestionInput is POST /posts/tag-suggestions.
type TagSuggestionInput struct {
	Caption string `json:"caption"`
	Media   []struct {
		MediaID string `json:"media_id"`
	} `json:"media"`
}

// TagSuggestion is its answer: the audience (nil when unsure), the tags and
// the controlled vocabulary the app offers to change them from.
type TagSuggestion struct {
	Audience   *string            `json:"audience"`
	Tags       []string           `json:"tags"`
	Vocabulary tagging.Vocabulary `json:"vocabulary"`
}

// TagSuggestions reads the pictures the caller uploaded for a post into the
// composer's suggested category and tags. A model that is off, slow or wrong
// answers no tags with the vocabulary, never an error.
func (s *Services) TagSuggestions(ctx context.Context, p *Principal, in TagSuggestionInput) (*TagSuggestion, error) {
	if len(in.Media) < 1 || len(in.Media) > 4 {
		return nil, invalid("Send 1 to 4 pictures")
	}
	if utf8.RuneCountInString(in.Caption) > 500 {
		return nil, invalid("The caption is at most 500 characters")
	}
	ids := make([]string, len(in.Media))
	for i, m := range in.Media {
		if ids[i] = strings.TrimSpace(m.MediaID); ids[i] == "" {
			return nil, invalid("Every picture needs a media_id")
		}
	}
	if ok, wait := s.Limiter.Take(ctx, "tagsuggest|"+p.AccountID, 1, ratelimit.Rule{Name: "tag_suggestions", Max: tagSuggestionsPerMinute, Window: time.Minute}); !ok {
		return nil, rateLimited(wait, "Too many suggestions; try again shortly")
	}
	var keys []string
	if err := s.as(ctx, p, func(tx pgx.Tx) error {
		rows, err := repository.GetMedia(ctx, tx, ids)
		if err != nil {
			return err
		}
		byID := map[string]repository.MediaRow{}
		for _, m := range rows {
			byID[m.ID] = m
		}
		for _, id := range ids {
			m, ok := byID[id]
			if !ok || m.AccountID != p.AccountID || m.Kind != "post_media" || m.Stage != "tmp" {
				return invalid("Every image must be one you uploaded for this post")
			}
			keys = append(keys, m.Key)
		}
		return nil
	}); err != nil {
		return nil, err
	}
	out := &TagSuggestion{Tags: []string{}, Vocabulary: tagging.Words}
	if s.Tagger == nil {
		return out, nil
	}
	ctx, cancel := context.WithTimeout(ctx, suggestionBudget)
	defer cancel()
	var pictures []tagging.Picture
	for _, key := range keys {
		data, err := s.Store.Get(ctx, key)
		if err != nil {
			slog.WarnContext(ctx, "tag suggestion could not read a picture", "step", "tagging", "error", err)
			continue
		}
		if mt := tagging.MediaType(data); mt != "" {
			pictures = append(pictures, tagging.Picture{MediaType: mt, Data: data})
		}
	}
	r := s.Tagger.Tag(ctx, pictures, in.Caption)
	if r.Audience != "" {
		out.Audience = &r.Audience
	}
	if len(r.Tags) > 0 {
		out.Tags = r.Tags
	}
	return out, nil
}
