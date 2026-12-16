package service

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"math"
	"strconv"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/capability"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// rankDepth bounds a ranked snapshot (api.md §5): deeper scrolls start over.
const rankDepth = 1000

// RankedPage serves feed and explore from a rank frozen at the first page
// for the cursor's 24 h life, so pages never duplicate or skip mid-scroll
// (api.md §5 [Decided]). Engagement state stays live; only the order is
// frozen. A cursor is bound to its caller and query; anything else starts
// a fresh scroll.
func (s *Services) rankedPage(ctx context.Context, p *Principal, fingerprint, cursor string, limit int,
	rank func(pl *repository.Pipeline) ([]string, error)) (model.Page[model.Post], error) {
	var out model.Page[model.Post]
	// One connection: the cursor's frozen ranking (or rank's own trips), then the snapshot it is frozen in with the
	// page's posts in one more (N250: each statement on its own was a round trip of about 39 ms).
	err := s.DB.AccountPipeline(ctx, p.AccountID, func(pl *repository.Pipeline) error {
		cursorID, offset, found := "", 0, false
		var ids []string
		if raw, err := base64.RawURLEncoding.DecodeString(cursor); err == nil && cursor != "" {
			if id, off, ok := strings.Cut(string(raw), ":"); ok {
				if n, err := strconv.Atoi(off); err == nil && n >= 0 {
					cursorID, offset = id, n
				}
			}
		}
		if cursorID != "" {
			if err := pl.Send(ctx, func(b *pgx.Batch) {
				repository.QueueLoadSnapshot(b, &ids, &found, cursorID, p.AccountID, fingerprint)
			}); err != nil {
				return err
			}
		}
		snapshotID := cursorID
		if !found {
			list, err := rank(pl)
			if err != nil {
				return err
			}
			snapshotID, ids, offset = "", list, 0
		}
		end := min(offset+limit, len(ids))
		if offset > end {
			offset = end
		}
		page := ids[offset:end]
		var visible func() []string
		var posts func() []model.Post
		if err := pl.Send(ctx, func(b *pgx.Batch) {
			if snapshotID == "" {
				repository.QueueSaveSnapshot(b, &snapshotID, p.AccountID, fingerprint, ids)
			}
			visible = repository.QueueNotInterested(b, p.AccountID, page)
			posts = repository.QueuePostsByIDs(b, p.AccountID, page, nil)
		}); err != nil {
			return err
		}
		keep := map[string]bool{}
		for _, id := range visible() {
			keep[id] = true
		}
		for _, post := range posts() {
			if keep[post.ID] {
				out.Items = append(out.Items, post)
			}
		}
		if end < len(ids) {
			next := base64.RawURLEncoding.EncodeToString([]byte(fmt.Sprintf("%s:%d", snapshotID, end)))
			out.NextCursor = &next
		}
		return nil
	})
	s.signPosts(ctx, out.Items)
	if out.Items == nil {
		out.Items = []model.Post{}
	}
	return out, err
}

func (s *Services) Explore(ctx context.Context, p *Principal, f repository.ExploreFilter, cursor string, limit int) (model.Page[model.Post], error) {
	near := ""
	if f.NearMe {
		near = "1"
	}
	turnaround := ""
	if f.MaxTurnaroundDays > 0 {
		turnaround = strconv.Itoa(f.MaxTurnaroundDays)
	}
	fingerprint := strings.Join([]string{"explore", f.Q, strings.Join(f.Tags, ","), f.Category, f.PriceBand, turnaround, near}, "|")
	return s.rankedPage(ctx, p, fingerprint, cursor, limit, func(pl *repository.Pipeline) ([]string, error) {
		var home *model.Location
		if f.NearMe {
			// The phone's "Use My City for Nearby Recommendations" switch: one more trip, near_me only.
			if err := pl.Send(ctx, func(b *pgx.Batch) { repository.QueueNearbyHome(b, &home, p.AccountID) }); err != nil {
				return nil, err
			}
		}
		var ids []string
		err := pl.Send(ctx, func(b *pgx.Batch) { repository.QueueExploreIDs(b, &ids, p.AccountID, f, home, rankDepth) })
		return ids, err
	})
}

func (s *Services) Post(ctx context.Context, p *Principal, id string) (*model.Post, error) {
	var out *model.Post
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		var err error
		out, err = repository.GetPost(ctx, tx, p.AccountID, id, nil)
		return err
	})
	if out != nil {
		s.signPosts(ctx, []model.Post{*out}) // copies the header; Media shares the backing array
	}
	return out, err
}

// PostInput is POST /posts. Media items name uploaded media by id, or by
// the URL a media batch returned (the mock's {url, alt_text} shape).
type PostInput struct {
	// Kind is image (the default) or reel (docs/api.md §2.7).
	Kind      string      `json:"kind"`
	Price     *PriceInput `json:"price"`
	Caption   string      `json:"caption"`
	StyleTags []string    `json:"style_tags"`
	// Tagged are the usernames the look is made for or worn by (at most 10).
	Tagged         []string `json:"tagged"`
	BasePriceCents *int64   `json:"base_price_cents"`
	TurnaroundDays *int     `json:"turnaround_days"`
	// GarmentLengthCM is the garment's length in cm (optional, 20 to 300), given to the 3D garment reader.
	GarmentLengthCM *float64 `json:"garment_length_cm"`
	Media           []struct {
		MediaID string `json:"media_id"`
		URL     string `json:"url"`
		AltText string `json:"alt_text"`
	} `json:"media"`
}

// CreatePost publishes a designer's post from uploaded media. Posting is
// allowed before KYC; accepting requests is not (flows/designer.md §1).
func (s *Services) CreatePost(ctx context.Context, p *Principal, in PostInput) (*model.Post, error) {
	designerID, err := requireDesigner(p, "Enable a designer profile to post")
	if err != nil {
		return nil, err
	}
	if err := active(p); err != nil {
		return nil, err
	}
	in.Caption = strings.TrimSpace(in.Caption)
	if in.Caption == "" || len([]rune(in.Caption)) > 500 {
		return nil, invalid("Caption must be 1-500 characters")
	}
	if len(in.Media) == 0 || len(in.Media) > 10 {
		return nil, invalid("Posts carry 1-10 images")
	}
	if len(in.Tagged) > 10 {
		return nil, invalid("A post tags at most 10 accounts")
	}
	turnaround := 14
	if in.TurnaroundDays != nil {
		turnaround = *in.TurnaroundDays
	}
	if turnaround < 1 || turnaround > 365 {
		return nil, invalid("turnaround_days must be 1-365")
	}
	priceCurrency := ""
	if in.Price != nil {
		amount, code, err := s.priceOf(ctx, p, in.Price)
		if err != nil {
			return nil, err
		}
		in.BasePriceCents, priceCurrency = amount, code
	} else if in.BasePriceCents != nil {
		amount, code, err := s.legacyPrice(ctx, p, *in.BasePriceCents)
		if err != nil {
			return nil, err
		}
		in.BasePriceCents, priceCurrency = amount, code
	}
	if err := checkGarmentLength(in.GarmentLengthCM); err != nil {
		return nil, err
	}
	tags := cleanTags(in.StyleTags)
	ids := make([]string, len(in.Media))
	for i, m := range in.Media {
		ids[i] = m.MediaID
		if ids[i] == "" {
			ids[i] = mediaIDFromURL(m.URL)
		}
	}
	// checked reads the caller's limits and media; it runs before the copies
	// and again, to confirm nothing moved, in the transaction that posts.
	checked := func(tx pgx.Tx) ([]repository.NewPostMedia, error) {
		n, err := repository.CountPostsToday(ctx, tx, designerID)
		if err != nil {
			return nil, err
		}
		if n >= s.Config.Limits.PostsPerDay {
			return nil, rateLimited(time.Hour, "You've posted the most for today")
		}
		media, err := repository.GetMedia(ctx, tx, ids)
		if err != nil {
			return nil, err
		}
		byID := map[string]repository.MediaRow{}
		for _, m := range media {
			byID[m.ID] = m
		}
		display, err := repository.DesignerByID(ctx, tx, designerID)
		if err != nil {
			return nil, err
		}
		items := make([]repository.NewPostMedia, len(ids))
		for i, id := range ids {
			m, ok := byID[id]
			if !ok || m.AccountID != p.AccountID || m.Kind != "post_media" || m.Stage != "tmp" {
				return nil, invalid("Every image must be one you uploaded for this post")
			}
			alt := strings.TrimSpace(in.Media[i].AltText)
			if alt == "" {
				alt = "Outfit by " + display.DisplayName // design.md §5 default
			}
			items[i] = repository.NewPostMedia{Key: m.Key, AltText: alt, Width: m.Width, Height: m.Height}
		}
		return items, nil
	}
	var items []repository.NewPostMedia
	if err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		items, err = checked(tx)
		return err
	}); err != nil {
		return nil, err
	}
	// Published images move to the media/ prefix (§5.1). The copies hold no
	// connection; the post row is written once they exist, under an id chosen here.
	postID := uuid.NewString()
	moves := make([][2]string, len(items))
	for i := range items {
		moves[i] = [2]string{items[i].Key, fmt.Sprintf("%s/media/%s/%d.jpg", s.Store.Prefix(), postID, i)}
	}
	dropCopies := func() {
		for _, m := range moves {
			_ = s.Store.Delete(ctx, m[1])
		}
	}
	for _, m := range moves {
		if err := s.Store.Copy(ctx, m[0], m[1]); err != nil {
			dropCopies()
			return nil, err
		}
	}
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		items, err := checked(tx)
		if err != nil {
			return err
		}
		for i := range items {
			items[i].Key = moves[i][1]
		}
		keys := make([]string, len(items))
		for i := range items {
			keys[i] = items[i].Key
		}
		needTags := s.wantsTags(tags, keys)
		if _, err := repository.InsertPost(ctx, tx, repository.NewPost{
			ID: postID, DesignerID: designerID, Caption: in.Caption, StyleTags: tags, BasePriceCents: in.BasePriceCents, Currency: priceCurrency, TurnaroundDays: turnaround,
			TagRequested: needTags, GarmentLengthCM: roundLength(in.GarmentLengthCM),
		}, items); err != nil {
			return err
		}
		if err := queueGarment3D(ctx, tx, postID, in.Caption, keys, false); err != nil {
			return err
		}
		if needTags {
			// A post the app already gave a category is not read again.
			if err := repository.Enqueue(ctx, tx, kafka.EventSocialPostTagRequested, postID, postTagRequest(postID, in.Caption, keys)); err != nil {
				return err
			}
		}
		for i, id := range ids {
			if err := repository.ConfirmMedia(ctx, tx, id, moves[i][1]); err != nil {
				return err
			}
		}
		return s.tagAccounts(ctx, tx, p, postID, in.Tagged)
	})
	if err != nil {
		// An ambiguous commit error may still have saved the post: only
		// copies no row points at go.
		keys := make([]string, len(moves))
		for i, m := range moves {
			keys[i] = m[1]
		}
		s.dropUnreferenced(ctx, keys...)
		return nil, err
	}
	for _, m := range moves {
		_ = s.Store.Delete(ctx, m[0])
	}
	return s.Post(ctx, p, postID)
}

// Garment length bounds in cm: a bib or a hat band to a floor-length train.
const (
	minGarmentLengthCM = 20
	maxGarmentLengthCM = 300
)

func checkGarmentLength(cm *float64) error {
	if cm != nil && !(*cm >= minGarmentLengthCM && *cm <= maxGarmentLengthCM) {
		return invalid("garment_length_cm must be 20-300")
	}
	return nil
}

// roundLength is the length to one decimal, as the column holds it.
func roundLength(cm *float64) *float64 {
	if cm == nil {
		return nil
	}
	v := math.Round(*cm*10) / 10
	return &v
}

// mediaIDFromURL accepts .../media/{id} as the mock's composer returns it.
func mediaIDFromURL(u string) string {
	u = strings.TrimRight(u, "/")
	return u[strings.LastIndex(u, "/")+1:]
}

// PostPatch is the body of an edit: a field left out stays as published.
type PostPatch struct {
	Caption        *string     `json:"caption"`
	Price          *PriceInput `json:"price"`
	ClearPrice     bool        `json:"clear_price"`
	TurnaroundDays *int        `json:"turnaround_days"`
	// GarmentLengthCM sets the garment length; ClearGarmentLength removes it. Either one gives the 3D garment a new reading.
	GarmentLengthCM    *float64 `json:"garment_length_cm"`
	ClearGarmentLength bool     `json:"clear_garment_length"`
}

// UpdatePost lets a post's author change its caption, price and turnaround.
func (s *Services) UpdatePost(ctx context.Context, p *Principal, id string, in PostPatch) (*model.Post, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	edit := repository.PostEdit{ClearPrice: in.ClearPrice, TurnaroundDays: in.TurnaroundDays}
	if in.Caption != nil {
		c := strings.TrimSpace(*in.Caption)
		if c == "" || len([]rune(c)) > 500 {
			return nil, invalid("Caption must be 1-500 characters")
		}
		edit.Caption = &c
	}
	if in.TurnaroundDays != nil && (*in.TurnaroundDays < 1 || *in.TurnaroundDays > 365) {
		return nil, invalid("turnaround_days must be 1-365")
	}
	if in.Price != nil && !in.ClearPrice {
		amount, code, err := s.priceOf(ctx, p, in.Price)
		if err != nil {
			return nil, err
		}
		edit.BasePriceCents, edit.Currency = amount, code
	}
	if in.ClearGarmentLength && in.GarmentLengthCM != nil {
		return nil, invalid("Send garment_length_cm or clear_garment_length, not both")
	}
	if err := checkGarmentLength(in.GarmentLengthCM); err != nil {
		return nil, err
	}
	edit.GarmentLengthCM, edit.ClearGarmentLength = roundLength(in.GarmentLengthCM), in.ClearGarmentLength
	if edit.GarmentLengthCM != nil || edit.ClearGarmentLength {
		// Each length edit can start a new garment job: a post takes a few an hour, so looping edits cannot flood the worker.
		rule := ratelimit.Rule{Name: "garment_redraw", Max: garmentRedrawsPerHour, Window: time.Hour}
		if ok, wait := s.Limiter.Take(ctx, "garment_redraw:"+p.AccountID+":"+id, 1, rule); !ok {
			return nil, rateLimited(wait, "This garment was changed too often; try again later")
		}
	}
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		designerID, _, err := repository.PostOwner(ctx, tx, id)
		if err != nil {
			return err
		}
		if p.DesignerID == nil || *p.DesignerID != designerID {
			return newErr(403, "forbidden", "Only the author can edit")
		}
		before, err := repository.PostGarmentLength(ctx, tx, id)
		if err != nil {
			return err
		}
		if err := repository.UpdatePost(ctx, tx, id, edit); err != nil {
			return err
		}
		if edit.GarmentLengthCM == nil && !edit.ClearGarmentLength {
			return nil
		}
		return s.redrawForLength(ctx, tx, id, before)
	})
	if err != nil {
		return nil, err
	}
	return s.Post(ctx, p, id)
}

func (s *Services) DeletePost(ctx context.Context, p *Principal, id string) error {
	var keys []string
	var hls string
	// Every shopper's Try On pictures of the post go with it; row-level security
	// hides them from the author, so their files are read as the system first.
	var renders []string
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		if _, perr := uuid.Parse(id); perr != nil {
			return nil
		}
		renders, err = repository.TryOnRenderObjects(ctx, tx, id)
		return err
	}); err != nil {
		return err
	}
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		designerID, k, err := repository.PostOwner(ctx, tx, id)
		if errors.Is(err, repository.ErrNotFound) {
			return nil // already gone: a repeated delete answers as the first did
		}
		if err != nil {
			return err
		}
		if p.DesignerID == nil || *p.DesignerID != designerID {
			// An organiser's live replays are posted under their creator profile, which is not a designer's.
			if own, err := repository.OwnsProfile(ctx, tx, p.AccountID, designerID); err != nil || !own {
				return orForbidden(err, "Only the author can delete")
			}
		}
		keys = k
		prefix, sources, err := repository.ReelObjects(ctx, tx, id)
		if err != nil {
			return err
		}
		hls, keys = prefix, append(keys, sources...)
		garment, err := repository.GarmentObjects(ctx, tx, id)
		if err != nil {
			return err
		}
		keys = append(keys, garment...)
		return repository.DeletePost(ctx, tx, id)
	})
	if err == nil {
		// A request or notification keeps showing the post's first picture.
		var shown map[string]bool
		if len(keys) > 0 {
			if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
				shown, err = repository.PostPicturesStillShown(ctx, tx, keys)
				return err
			}); err != nil {
				shown = map[string]bool{}
				for _, k := range keys {
					shown[k] = true // unread: keep every picture rather than break one
				}
			}
		}
		for _, k := range keys {
			if !shown[k] {
				_ = s.Store.Delete(ctx, k)
			}
		}
		s.dropRenderFiles(ctx, renders)
		s.deleteLadder(ctx, hls)
	}
	return err
}

// SetLike and SetSave are idempotent toggles (MI-18).
func (s *Services) SetLike(ctx context.Context, p *Principal, postID string, on bool) error {
	if err := s.take(ctx, p, ratelimit.Rule{Name: "social", Max: int64(s.Config.Limits.SocialPerMin), Window: time.Minute}); err != nil {
		return nil // over the limit, idempotent toggles are absorbed silently (engineering.md §3)
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		author, err := s.visiblePost(ctx, tx, p, postID)
		if err != nil {
			return err
		}
		changed, err := repository.SetLike(ctx, tx, postID, p.AccountID, on)
		if err != nil || !changed || !on || author.AccountID == p.AccountID {
			return err
		}
		return notify(ctx, tx, note{To: author.AccountID, Kind: "like", PayloadRef: postID, RefKind: "post",
			Msg: say("n.like", "user", p.Username), Actor: s.actor(ctx, tx, p), ThumbKey: author.ThumbKey})
	})
}

func (s *Services) SetSave(ctx context.Context, p *Principal, postID string, on bool) error {
	if err := s.take(ctx, p, ratelimit.Rule{Name: "social", Max: int64(s.Config.Limits.SocialPerMin), Window: time.Minute}); err != nil {
		return nil
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		if _, err := s.visiblePost(ctx, tx, p, postID); err != nil {
			return err
		}
		return repository.SetSave(ctx, tx, postID, p.AccountID, on)
	})
}

// SetNotInterested is POST and DELETE /posts/{id}/not-interested: hides the post from
// the caller's feeds and Reels and lowers its designer and style in For You. Both
// directions are idempotent; taking it back works even after the post became unreadable.
func (s *Services) SetNotInterested(ctx context.Context, p *Principal, postID string, on bool) error {
	if err := s.take(ctx, p, ratelimit.Rule{Name: "social", Max: int64(s.Config.Limits.SocialPerMin), Window: time.Minute}); err != nil {
		return nil
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		if !repository.IsUUID(postID) {
			return repository.ErrNotFound
		}
		if on {
			if _, err := s.visiblePost(ctx, tx, p, postID); err != nil {
				return err
			}
		}
		return repository.SetNotInterested(ctx, tx, p.AccountID, postID, on)
	})
}

// visiblePost returns a post's author, or not_found when the post is gone
// or a block stands between the caller and its author.
func (s *Services) visiblePost(ctx context.Context, tx pgx.Tx, p *Principal, postID string) (*repository.PostAuthor, error) {
	// The post and whether the viewer and its author have blocked each other are one round trip.
	return repository.GetVisiblePostAuthor(ctx, tx, p.AccountID, postID)
}

func (s *Services) Comments(ctx context.Context, p *Principal, postID string, pg Paging) (any, error) {
	var list []model.Comment
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		if _, err := s.visiblePost(ctx, tx, p, postID); err != nil {
			return err
		}
		var err error
		list, err = repository.ListComments(ctx, tx, p.AccountID, postID, pg.Offset, pg.Limit+1)
		return err
	})
	return page(list, pg), err
}

func (s *Services) AddComment(ctx context.Context, p *Principal, postID, body string, parentID *string) (*model.Comment, error) {
	return s.AddCommentKeyed(ctx, p, postID, body, parentID, "")
}

// AddCommentKeyed is AddComment for a send that may repeat: a repeat of the
// same clientKey returns the comment already made, counts and notifies once.
func (s *Services) AddCommentKeyed(ctx context.Context, p *Principal, postID, body string, parentID *string, clientKey string) (*model.Comment, error) {
	body = strings.TrimSpace(body)
	if body == "" || len([]rune(body)) > 500 {
		return nil, invalid("Comment body must be 1-500 characters")
	}
	if err := active(p); err != nil {
		return nil, err
	}
	if err := s.take(ctx, p, ratelimit.Rule{Name: "comment", Max: int64(s.Config.Limits.CommentsPerMin), Window: time.Minute}); err != nil {
		return nil, err
	}
	var out *model.Comment
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		author, err := s.visiblePost(ctx, tx, p, postID)
		if err != nil {
			return err
		}
		var created bool
		if out, created, err = repository.InsertCommentKeyed(ctx, tx, postID, p.AccountID, body, parentID, clientKey); err != nil {
			return err
		}
		if !created || author.AccountID == p.AccountID {
			return nil
		}
		return notify(ctx, tx, note{To: author.AccountID, Kind: "comment", PayloadRef: postID, RefKind: "post",
			Msg: say("n.comment", "user", p.Username), Actor: s.actor(ctx, tx, p), ThumbKey: author.ThumbKey})
	})
	return out, err
}

// SetCommentLike is an idempotent toggle on a comment of a visible post and
// answers the comment as the caller now sees it.
func (s *Services) SetCommentLike(ctx context.Context, p *Principal, commentID string, on bool) (*model.Comment, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if err := s.take(ctx, p, ratelimit.Rule{Name: "social", Max: int64(s.Config.Limits.SocialPerMin), Window: time.Minute}); err != nil {
		return nil, err
	}
	var out *model.Comment
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		postID, err := repository.CommentPost(ctx, tx, p.AccountID, commentID)
		if err != nil {
			return err
		}
		if _, err := s.visiblePost(ctx, tx, p, postID); err != nil {
			return err
		}
		out, err = repository.SetCommentLike(ctx, tx, commentID, p.AccountID, on)
		return err
	})
	return out, err
}

// DeleteComment removes a comment, with its replies, for its author or the
// owner of the post it sits on.
func (s *Services) DeleteComment(ctx context.Context, p *Principal, commentID string) error {
	if err := active(p); err != nil {
		return err
	}
	if _, err := uuid.Parse(commentID); err != nil {
		return newErr(404, "not_found", "Not found")
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		postID, authorID, ownerID, err := repository.CommentAuthors(ctx, tx, commentID)
		if err != nil {
			return err
		}
		if authorID != p.AccountID && ownerID != p.AccountID {
			return newErr(403, "forbidden", "Only the author can delete")
		}
		return repository.DeleteComment(ctx, tx, postID, commentID)
	})
}

// AddShare counts one share of a visible post and answers the new total.
func (s *Services) AddShare(ctx context.Context, p *Principal, postID string) (int, error) {
	if err := s.take(ctx, p, ratelimit.Rule{Name: "social", Max: int64(s.Config.Limits.SocialPerMin), Window: time.Minute}); err != nil {
		return 0, err
	}
	var n int
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		if _, err := s.visiblePost(ctx, tx, p, postID); err != nil {
			return err
		}
		var err error
		n, err = repository.AddShare(ctx, tx, postID, p.AccountID)
		return err
	})
	return n, err
}

// ── Profiles and follows (pages.md B6, B2) ──────────────────────────────

func (s *Services) Profile(ctx context.Context, p *Principal, username string) (*model.PublicProfile, error) {
	var out *model.PublicProfile
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		var err error
		out, err = readProfile(ctx, tx, p.AccountID, username)
		return err
	})
	return out, err
}

// readProfile is GET /profiles/{username} for the viewer given as an account
// id; repository.AnonymousViewer is a reader who is not signed in, who gets no
// follow state and only an account anyone may read.
func readProfile(ctx context.Context, tx pgx.Tx, viewer, username string) (*model.PublicProfile, error) {
	anonymous := viewer == repository.AnonymousViewer
	d, err := repository.DesignerByUsername(ctx, tx, username)
	if err == nil {
		var follows *bool
		var rating model.RatingSummary
		adult := false
		if anonymous {
			if err := hiddenFrom(ctx, tx, viewer, d.AccountID); err != nil {
				return nil, err
			}
			if rating, err = repository.RatingOf(ctx, tx, repository.ReviewScope{DesignerID: d.ID}); err != nil {
				return nil, err
			}
			if d.AccountID != viewer {
				if adult, err = isAdult(ctx, tx, d.AccountID); err != nil {
					return nil, err
				}
			}
		} else {
			// The block, the follow, the rating and the age band are one round trip.
			facts, err := repository.ReadProfileFacts(ctx, tx, viewer, d.ID, d.AccountID)
			if err != nil {
				return nil, err
			}
			if facts.Blocked {
				return nil, repository.ErrNotFound
			}
			follows, rating, adult = &facts.Follows, facts.Rating, facts.Adult
		}
		profile := publicDesigner(d)
		profile.Rating = &rating
		if d.AccountID != viewer {
			profile.Location = publicCity(profile.Location, adult)
		}
		return &model.PublicProfile{Kind: "designer", Designer: &profile, ViewerFollows: follows, ViewerIsSelf: d.AccountID == viewer}, nil
	}
	if !errors.Is(err, repository.ErrNotFound) {
		return nil, err
	}
	id, acc, err := repository.PublicAccount(ctx, tx, username)
	if err != nil {
		return nil, err
	}
	if err := hiddenFrom(ctx, tx, viewer, id); err != nil {
		return nil, err
	}
	if id != viewer {
		acc.Location = nil
	}
	if !anonymous {
		acc.ID = id
	}
	return &model.PublicProfile{Kind: "user", Account: &acc, ViewerIsSelf: id == viewer}, nil
}

// publicCity is all a stranger sees of a designer's location: the business
// city of a designer aged 18 and over, and nothing for a 13 to 17 account or
// one with no band. Only the owner reads the full location.
func publicCity(loc *model.Location, adult bool) *model.Location {
	if loc == nil || !adult || loc.City == "" {
		return nil
	}
	return &model.Location{City: loc.City}
}

// publicDesigner hides the payout details of someone else's profile.
func publicDesigner(d *repository.DesignerRow) model.DesignerProfile {
	out := d.DesignerProfile
	out.PayoutAccount = model.PayoutAccount{KYCState: d.PayoutAccount.KYCState}
	return out
}

func (s *Services) ProfilePosts(ctx context.Context, p *Principal, username string, pg Paging) (any, error) {
	var list []model.Post
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		var err error
		list, err = profilePosts(ctx, tx, p.AccountID, username, pg)
		return err
	})
	s.signPosts(ctx, list)
	return page(list, pg), err
}

// profilePosts is the looks grid of a profile for the viewer given as an
// account id (repository.AnonymousViewer: a reader who is not signed in).
func profilePosts(ctx context.Context, tx pgx.Tx, viewer, username string, pg Paging) ([]model.Post, error) {
	_, d, err := visibleProfileFor(ctx, tx, viewer, username)
	if err != nil || d == nil { // a regular user has no posts, but exists
		return nil, err
	}
	return repository.PostsByDesigner(ctx, tx, viewer, d.ID, pg.Offset, pg.Limit+1, pg.Anchor, nil)
}

// visibleProfile applies the rule of GET /profiles/{username}: a missing,
// suspended or blocked profile is not found. It returns the account id and,
// for a designer, the designer row.
func visibleProfile(ctx context.Context, tx pgx.Tx, p *Principal, username string) (string, *repository.DesignerRow, error) {
	return visibleProfileFor(ctx, tx, p.AccountID, username)
}

// visibleProfileFor is visibleProfile for a viewer given as an account id,
// repository.AnonymousViewer being a reader who is not signed in.
func visibleProfileFor(ctx context.Context, tx pgx.Tx, viewer, username string) (string, *repository.DesignerRow, error) {
	d, err := repository.CreatorByUsername(ctx, tx, username)
	var id string
	switch {
	case err == nil:
		id = d.AccountID
	case errors.Is(err, repository.ErrNotFound):
		d = nil
		if id, _, err = repository.PublicAccount(ctx, tx, username); err != nil {
			return "", nil, err
		}
	default:
		return "", nil, err
	}
	if err := hiddenFrom(ctx, tx, viewer, id); err != nil {
		return "", nil, err
	}
	return id, d, nil
}

// hiddenFrom is not_found for a profile the viewer may not read: a block
// either way for a signed-in reader, and for a reader who is not signed in an
// account that is private or on its way out.
func hiddenFrom(ctx context.Context, tx pgx.Tx, viewer, accountID string) error {
	if viewer != repository.AnonymousViewer {
		return hidden(repository.Blocked(ctx, tx, viewer, accountID))
	}
	open, err := repository.PublicAccountOpen(ctx, tx, accountID)
	if err != nil {
		return err
	}
	if !open {
		return repository.ErrNotFound
	}
	return nil
}

func (s *Services) SavedPosts(ctx context.Context, p *Principal, pg Paging) (any, error) {
	var list []model.Post
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		var err error
		list, err = repository.SavedPosts(ctx, tx, p.AccountID, pg.Offset, pg.Limit+1, pg.Anchor, nil)
		return err
	})
	s.signPosts(ctx, list)
	return page(list, pg), err
}

func (s *Services) Followers(ctx context.Context, p *Principal, username string, pg Paging) (any, error) {
	var list []model.UserSummary
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		_, d, err := visibleProfile(ctx, tx, p, username)
		if err != nil || d == nil { // a regular user has no followers, but exists
			return err
		}
		list, err = repository.FollowersOf(ctx, tx, p.AccountID, d.ID, pg.Offset, pg.Limit+1)
		return err
	})
	return page(list, pg), err
}

func (s *Services) Following(ctx context.Context, p *Principal, username string, pg Paging) (any, error) {
	var list []model.UserSummary
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		id, _, err := visibleProfile(ctx, tx, p, username)
		if err != nil {
			return err
		}
		list, err = repository.FollowingOf(ctx, tx, p.AccountID, id, pg.Offset, pg.Limit+1)
		return err
	})
	return page(list, pg), err
}

func (s *Services) SuggestedDesigners(ctx context.Context, p *Principal, pg Paging) (any, error) {
	var list []model.UserSummary
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		a, err := repository.GetAccount(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		// The "Use My City for Nearby Recommendations" switch gates the city.
		city := ""
		if a.PrivacyPrefs.NearbyRecommendations && a.ProfileLocation != nil {
			city = a.ProfileLocation.City
		}
		list, err = repository.SuggestedDesigners(ctx, tx, p.AccountID, city, pg.Offset, pg.Limit+1)
		return err
	})
	return page(list, pg), err
}

func (s *Services) SearchDesigners(ctx context.Context, p *Principal, q string, pg Paging) (any, error) {
	var list []model.UserSummary
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		var err error
		list, err = repository.SearchDesigners(ctx, tx, p.AccountID, q, pg.Offset, pg.Limit+1)
		return err
	})
	return page(list, pg), err
}

// SetFollow toggles a follow (MI-7). Blocked pairs can't follow.
func (s *Services) SetFollow(ctx context.Context, p *Principal, username string, on bool) error {
	if err := s.take(ctx, p, ratelimit.Rule{Name: "social", Max: int64(s.Config.Limits.SocialPerMin), Window: time.Minute}); err != nil {
		return nil
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		d, err := repository.DesignerByUsername(ctx, tx, username)
		if err != nil {
			return err
		}
		if on {
			if err := hidden(repository.Blocked(ctx, tx, p.AccountID, d.AccountID)); err != nil {
				return err
			}
			if d.AccountID == p.AccountID {
				return invalid("You can't follow yourself")
			}
		}
		changed, err := repository.SetFollow(ctx, tx, p.AccountID, d.ID, on)
		if err != nil || !changed || !on {
			return err
		}
		return notify(ctx, tx, note{To: d.AccountID, Kind: "follow", PayloadRef: p.Username, RefKind: "account",
			Msg: say("n.follow", "user", p.Username), Actor: s.actor(ctx, tx, p)})
	})
}

// SetBlock is silent (data-model.md §6.2): no notification. Blocking also
// drops follows in both directions.
func (s *Services) SetBlock(ctx context.Context, p *Principal, username string, on bool) error {
	return s.SetBlockFrom(ctx, p, username, on, nil)
}

// BlockSource is the content a block was made from, as the Report Sheet names
// it (`subject_kind` and `subject_id`); it only dresses the staff signal.
type BlockSource struct {
	Kind string `json:"from_kind"`
	ID   string `json:"from_id"`
}

// SetBlockFrom is SetBlock with where the block was made. A new block also
// files a `blocked` row in the staff queue (Apple guideline 1.2: a block
// notifies the developer): the blocker as reporter, the blocked account as
// subject and [from] as detail, named only when it resolves to content the
// blocker can see and the blocked account owns. The row shares no allowance
// with the block itself: an account on its way out, or one past
// blockSignalsPerHour new signals, still blocks but files nothing. The blocked
// account is never told, and the row changes nothing the blocker reads
// (flows/trust-safety.md §3).
func (s *Services) SetBlockFrom(ctx context.Context, p *Principal, username string, on bool, from *BlockSource) error {
	var created string
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		id, err := repository.AccountByRef(ctx, tx, username)
		if err != nil {
			return err
		}
		if id == p.AccountID {
			return invalid("You can't block yourself")
		}
		if ok, wait := s.Limiter.Take(ctx, "block|"+p.AccountID+"|"+id, 1, ratelimit.Rule{Name: "block_toggle", Max: blockTogglesPerMinute, Window: time.Minute}); !ok {
			return rateLimited(wait, "Too many changes; try again shortly")
		}
		var name, detail string
		if on {
			if err := tx.QueryRow(ctx, `SELECT username FROM account WHERE id = $1`, id).Scan(&name); err != nil {
				return err
			}
			// The source is read before the block hides it from the blocker.
			if detail, err = s.blockDetail(ctx, tx, p, id, from); err != nil {
				return err
			}
		}
		changed, err := repository.SetBlock(ctx, tx, p.AccountID, id, on)
		if err != nil || !on {
			return err
		}
		if _, err = tx.Exec(ctx, `DELETE FROM follow f USING designer_profile d WHERE f.designer_id = d.id AND
			((f.follower_id = $1 AND d.account_id = $2) OR (f.follower_id = $2 AND d.account_id = $1))`, p.AccountID, id); err != nil {
			return err
		}
		if !changed {
			return nil
		}
		created = id
		return s.blockSignal(ctx, tx, p, id, name, detail)
	})
	if err == nil && created != "" {
		// Both sides' sockets ask again about their live rooms; nothing is closed and nothing is shown to either person.
		// One signal per blocker and target pair every few seconds (a new pair always signals); the rooms are also rechecked on api/realtime's own timer.
		if g, ok := s.Pings.(Rechecker); ok {
			if ok, _ := s.Limiter.Take(ctx, "recheck|"+p.AccountID+"|"+created, 1, ratelimit.Rule{Name: "block_recheck", Max: 1, Window: blockRecheckGap}); ok {
				g.Recheck(ctx, []string{p.AccountID, created})
			}
		}
	}
	return err
}

// blockSignalsPerHour bounds the staff rows one account's blocks file, as
// reportsPerHour bounds its reports (a dated default, 8 Dec 2026).
const blockSignalsPerHour = 20

// blockTogglesPerMinute bounds how often one person can flip a block on one
// account, and blockRecheckGap how often a block signals api/realtime for it.
const (
	blockTogglesPerMinute = 10
	blockRecheckGap       = 5 * time.Second
)

// blockSignal files the staff row for a new block, once while one is open.
func (s *Services) blockSignal(ctx context.Context, tx pgx.Tx, p *Principal, blockedID, blockedName, detail string) error {
	if active(p) != nil {
		return nil
	}
	var open bool
	if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM report WHERE reporter_id = $1 AND subject_kind = 'account'
		AND subject_id = $2 AND reason = 'blocked' AND status = 'open')`, p.AccountID, blockedID).Scan(&open); err != nil || open {
		return err
	}
	if ok, _ := s.Limiter.Take(ctx, p.AccountID, 1, ratelimit.Rule{Name: "block_signals", Max: blockSignalsPerHour, Window: time.Hour}); !ok {
		return nil
	}
	_, err := repository.InsertReportAt(ctx, tx, repository.NewReport{ReporterID: p.AccountID, Kind: "account", SubjectID: blockedID,
		Reason: "blocked", Detail: &detail, Preview: model.ReportPreview{Text: blockedName, AuthorUsername: &blockedName},
		DueAt: repository.DueAt("blocked", s.Now())})
	return err
}

// blockDetail names where a block was made. The source is resolved as a
// report subject is (the blocker must see it) and must be the blocked
// account's own content or a conversation they are in; anything else reads
// "Blocked", so the queue never names content the blocker made up.
func (s *Services) blockDetail(ctx context.Context, tx pgx.Tx, p *Principal, blockedID string, from *BlockSource) (string, error) {
	if from == nil {
		return "Blocked", nil
	}
	kind, id := strings.TrimSpace(from.Kind), strings.TrimSpace(from.ID)
	if !reportKinds[kind] || id == "" || len([]rune(id)) > 200 {
		return "Blocked", nil
	}
	// A savepoint: a source that fails to resolve never aborts the block.
	sp, err := tx.Begin(ctx)
	if err != nil {
		return "", err
	}
	target, err := s.reportTarget(ctx, sp, p, kind, id)
	owned := err == nil && target.OwnerID != nil && *target.OwnerID == blockedID
	if err == nil && !owned && kind == "conversation" {
		err = sp.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM conversation_member WHERE conversation_id = $1::uuid
			AND account_id = $2 AND state IN ('active', 'requested'))`, target.SubjectID, blockedID).Scan(&owned)
	}
	if err != nil {
		if rbErr := sp.Rollback(ctx); rbErr != nil {
			return "", rbErr
		}
		return "Blocked", nil
	}
	if err := sp.Commit(ctx); err != nil {
		return "", err
	}
	if !owned {
		return "Blocked", nil
	}
	switch {
	case kind == "account":
		return "Blocked from the profile", nil
	case strings.HasPrefix(target.SubjectID, "live_comment:"):
		return "Blocked from live comment " + strings.TrimPrefix(target.SubjectID, "live_comment:"), nil
	}
	return "Blocked from " + kind + " " + target.SubjectID, nil
}

func (s *Services) actor(ctx context.Context, tx pgx.Tx, p *Principal) *model.Actor {
	a, err := repository.LoadAccountNotify(ctx, tx, p.AccountID)
	if err != nil {
		return &model.Actor{Username: p.Username, AccountID: p.AccountID}
	}
	return &model.Actor{Username: a.Username, AvatarURL: a.AvatarURL, AccountID: p.AccountID}
}

// ── Media batches (create-then-upload for post media and attachments) ──

// StartPostMedia reserves a batch for the composer's images and returns its
// upload ticket (system-design.md §6.1).
func (s *Services) StartPostMedia(ctx context.Context, p *Principal, count int) (*model.MediaBatch, error) {
	if _, err := requireDesigner(p, "Enable a designer profile to post"); err != nil {
		return nil, err
	}
	if count < 1 || count > 10 {
		return nil, invalid("count must be 1-10")
	}
	return s.startBatch(ctx, p, "post_media", nil, count)
}

func (s *Services) startBatch(ctx context.Context, p *Principal, kind string, requestID *string, count int) (*model.MediaBatch, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if err := s.require(capability.UploadsImages); err != nil {
		return nil, err
	}
	var out *model.MediaBatch
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		if err := s.checkUploadsNotPaused(ctx, tx, p); err != nil {
			return err
		}
		if err := s.checkQuota(ctx, tx, p); err != nil {
			return err
		}
		id, err := repository.InsertMediaBatch(ctx, tx, p.AccountID, kind, requestID)
		if err != nil {
			return err
		}
		upload, err := s.issueTicket(ctx, tx, ticketRequest(p.AccountID, kind, id, count, s.Config.Limits.ImageMaxBytes))
		if err != nil {
			return err
		}
		out = &model.MediaBatch{ID: id, Kind: kind, Status: "awaiting_upload", Items: []model.MediaItem{}, Upload: upload}
		return nil
	})
	return out, err
}

// MediaBatch is polled by the client after its upload.
func (s *Services) MediaBatch(ctx context.Context, p *Principal, id string) (*model.MediaBatch, error) {
	var b *repository.BatchRow
	var decision *repository.Decision
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		if b, err = repository.GetMediaBatch(ctx, tx, id); err != nil {
			return err
		}
		if b.AccountID != p.AccountID {
			return repository.ErrNotFound
		}
		decision, err = repository.LatestDecision(ctx, tx, b.ID)
		return err
	})
	if err != nil {
		return nil, err
	}
	out := &model.MediaBatch{ID: b.ID, Kind: b.Kind, Status: b.Status, Items: []model.MediaItem{}, Moderation: s.batchModeration(decision, b.Status)}
	for _, m := range b.Items { // signed after the transaction closes
		url, err := s.Store.SignedURL(ctx, m.Key, time.Hour)
		if err != nil {
			return nil, err
		}
		out.Items = append(out.Items, model.MediaItem{ID: m.ID, URL: url, Width: m.Width, Height: m.Height})
	}
	return out, nil
}

// OnMediaUploaded stores a batch's images (media.uploaded).
func (s *Services) OnMediaUploaded(ctx context.Context, raw json.RawMessage) error {
	var msg struct {
		TicketID  string `json:"ticket_id"`
		AccountID string `json:"account_id"`
		Target    struct {
			Kind string `json:"kind"`
			ID   string `json:"id"`
		} `json:"target"`
		Images []imageRef `json:"images"`
		Video  *videoRef  `json:"video"`
	}
	if err := jsonUnmarshal(raw, &msg); err != nil {
		return err
	}
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		t, err := repository.UseTicket(ctx, tx, msg.TicketID)
		if errors.Is(err, repository.ErrNotFound) {
			return nil
		}
		if err != nil {
			return err
		}
		if t.TargetID != msg.Target.ID || t.AccountID != msg.AccountID || t.TargetKind != msg.Target.Kind {
			return nil
		}
		if msg.Video != nil {
			if !s.inTmp(msg.Video) {
				slog.Warn("upload dropped", "step", "media", "reason", "foreign_key", "ticket", msg.TicketID)
				return nil
			}
			var poster *string
			if msg.Video.Poster != nil {
				poster = &msg.Video.Poster.Key
			}
			_, err = repository.FillVideoBatch(ctx, tx, msg.Target.ID, msg.AccountID, msg.Target.Kind, msg.Video.Object.Key,
				msg.Video.Width, msg.Video.Height, msg.Video.Object.Size, msg.Video.DurationMS, poster)
			return err
		}
		for _, img := range msg.Images {
			if !s.objectInTmp(img.Object.Bucket, img.Object.Key) {
				slog.Warn("upload dropped", "step", "media", "reason", "foreign_key", "ticket", msg.TicketID)
				return nil
			}
		}
		rows := make([]repository.MediaRow, len(msg.Images))
		for i, img := range msg.Images {
			rows[i] = repository.MediaRow{AccountID: msg.AccountID, Kind: msg.Target.Kind, Key: img.Object.Key,
				Width: img.Width, Height: img.Height, Size: img.Object.Size}
		}
		_, err = repository.FillMediaBatch(ctx, tx, msg.Target.ID, rows)
		return err
	})
}

// tagAccounts tags the named accounts on a new post. A name nobody holds is
// refused; an account blocked either way is left out without a word.
func (s *Services) tagAccounts(ctx context.Context, tx pgx.Tx, p *Principal, postID string, usernames []string) error {
	var accounts []string
	seen := map[string]bool{}
	for _, name := range usernames {
		name = strings.TrimPrefix(strings.TrimSpace(name), "@")
		if name == "" {
			continue
		}
		id, err := repository.AccountByUsername(ctx, tx, name)
		if errors.Is(err, repository.ErrNotFound) {
			return invalid("No account is named @" + name)
		}
		if err != nil {
			return err
		}
		if id == p.AccountID || seen[id] {
			continue
		}
		seen[id] = true
		if err := hidden(repository.Blocked(ctx, tx, p.AccountID, id)); err != nil {
			continue
		}
		accounts = append(accounts, id)
	}
	return repository.TagPost(ctx, tx, postID, accounts)
}

// orForbidden is err when there is one, else a 403 with message.
func orForbidden(err error, message string) error {
	if err != nil {
		return err
	}
	return newErr(403, "forbidden", message)
}
