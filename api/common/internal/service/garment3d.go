package service

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"math"
	"net/http"
	"path"
	"sort"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/capability"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/tryon"
)

// ── Post to 3D and Try On (rulings R4, R10, R11; docs/api.md §2.12) ──────

// garmentImages is how many of a post's pictures the worker is sent.
const garmentImages = 4

// garmentBackfillBatch and garmentBackfillMax bound one backfill pass.
const (
	garmentBackfillBatch = 100
	garmentBackfillMax   = 1000
)

var garmentWearers = map[string]bool{"female": true, "male": true}

// garmentRequest is tryon.garment_requested (contract/tryon.garment_requested.schema.json).
func garmentRequest(jobID string, postID, sketchID *string, source string, images []string, wearerHint *string, title string) map[string]any {
	return map[string]any{
		"job_id": jobID, "post_id": postID, "sketch_id": sketchID, "source": source,
		"images": images, "wearer_hint": wearerHint, "title": title,
	}
}

// garmentContext is what a post says about what it sells besides its caption (its style tags and its pictures' descriptions), for the
// worker to read the category from; garmentInputHash identifies the inputs a garment was read from (pictures, caption, tags, descriptions),
// so a redraw of an unchanged post keeps its category and a changed one starts over.
func garmentContext(tags, alts []string) string {
	words := strings.TrimSpace(strings.Join(tags, ", ") + ". " + strings.Join(alts, ". "))
	if utf8.RuneCountInString(words) > 600 {
		words = string([]rune(words)[:600])
	}
	return words
}

func garmentInputHash(caption string, keys, tags, alts []string) string {
	h := sha256.New()
	for _, part := range [][]string{{caption}, keys, tags, alts} {
		for _, p := range part {
			h.Write([]byte(p))
			h.Write([]byte{0})
		}
		h.Write([]byte{1})
	}
	return hex.EncodeToString(h.Sum(nil))
}

// garmentRequestFor is the request of a post: its caption's title, the words around it and, when a redraw's inputs are unchanged, the category it already has.
func garmentRequestFor(jobID, postID, caption string, keys []string, category *string, tags, alts []string) map[string]any {
	req := garmentRequest(jobID, &postID, nil, "post", keys, nil, captionTitle(caption))
	req["context"] = garmentContext(tags, alts)
	req["category"] = category
	return req
}

// queueGarment3D queues a published photo post for conversion to 3D, once:
// a post that already has a garment row is left alone. It runs inside the
// transaction that publishes (or backfills) the post.
func queueGarment3D(ctx context.Context, tx pgx.Tx, postID, caption string, keys []string, bulk bool) error {
	if len(keys) == 0 {
		return nil
	}
	if _, ok, err := repository.GarmentEligiblePost(ctx, tx, postID); err != nil || !ok {
		return err
	}
	if len(keys) > garmentImages {
		keys = keys[:garmentImages]
	}
	tags, alts, err := repository.PostGarmentContext(ctx, tx, postID)
	if err != nil {
		return err
	}
	jobID := uuid.NewString()
	first, err := repository.QueueGarment3D(ctx, tx, postID, jobID, garmentInputHash(caption, keys, tags, alts))
	if err != nil || !first {
		return err
	}
	req := garmentRequestFor(jobID, postID, caption, keys, nil, tags, alts)
	if err := withGarmentLength(ctx, tx, postID, req); err != nil {
		return err
	}
	return enqueueGarment(ctx, tx, jobID, req, bulk)
}

// enqueueGarment sends a garment request. A request a person caused (a listing published, a length changed) goes out at once and first; one of a
// bulk job (the backfill and its redraws) is marked, and the publisher holds it behind them and releases it a few at a time.
func enqueueGarment(ctx context.Context, tx pgx.Tx, jobID string, req map[string]any, bulk bool) error {
	if bulk {
		return repository.EnqueueBulkRequest(ctx, tx, kafka.EventTryOnGarmentRequested, jobID, jobID, req)
	}
	return repository.EnqueueRequest(ctx, tx, kafka.EventTryOnGarmentRequested, jobID, jobID, req)
}

// withGarmentLength adds the length the post's seller gave (null when none) to a post's request, so every job for the post, first, redraw
// or backfill, tells the reader the same length.
func withGarmentLength(ctx context.Context, tx pgx.Tx, postID string, req map[string]any) error {
	length, err := repository.PostGarmentLength(ctx, tx, postID)
	if err != nil {
		return err
	}
	req["garment_length_cm"] = length
	return nil
}

// requeueGarment3D gives a post whose garment request was never answered a new job and sends the request again.
func requeueGarment3D(ctx context.Context, tx pgx.Tx, postID, caption string, keys, statuses []string, bulk bool) (bool, error) {
	if len(keys) == 0 {
		return false, nil
	}
	if _, ok, err := repository.GarmentEligiblePost(ctx, tx, postID); err != nil || !ok {
		return false, err
	}
	if len(keys) > garmentImages {
		keys = keys[:garmentImages]
	}
	tags, alts, err := repository.PostGarmentContext(ctx, tx, postID)
	if err != nil {
		return false, err
	}
	jobID := uuid.NewString()
	again, kept, err := repository.RequeueGarment3D(ctx, tx, postID, jobID, statuses, garmentInputHash(caption, keys, tags, alts))
	if err != nil || !again {
		return false, err
	}
	req := garmentRequestFor(jobID, postID, caption, keys, kept, tags, alts)
	if err := withGarmentLength(ctx, tx, postID, req); err != nil {
		return false, err
	}
	return true, enqueueGarment(ctx, tx, jobID, req, bulk)
}

// garmentRedrawsPerHour is how many length edits a post takes an hour.
const garmentRedrawsPerHour = 3

// redrawForLength gives a post's 3D garment a new reading when its seller's length changed from before: a post with no garment row is
// queued, one with a row (ready, failed or still open) gets a new job that carries the length.
func (s *Services) redrawForLength(ctx context.Context, tx pgx.Tx, postID string, before *float64) error {
	after, err := repository.PostGarmentLength(ctx, tx, postID)
	if err != nil {
		return err
	}
	if (before == nil) == (after == nil) && (before == nil || *before == *after) {
		return nil
	}
	caption, ok, err := repository.GarmentEligiblePost(ctx, tx, postID)
	if err != nil || !ok {
		return err
	}
	keys, err := repository.PostImageKeys(ctx, tx, postID, garmentImages)
	if err != nil {
		return err
	}
	if row, err := repository.GetGarment3D(ctx, tx, postID); err != nil || row == nil {
		if err != nil {
			return err
		}
		return queueGarment3D(ctx, tx, postID, caption, keys, false)
	}
	// A garment whose job is still queued or processing is left alone: the seller's length is stored, and the next redraw carries it.
	_, err = requeueGarment3D(ctx, tx, postID, caption, keys, []string{"ready", "failed"}, false)
	return err
}

// Garment3DBackfill queues every published photo post that has no garment
// row yet (job garment3d_backfill); a pass is bounded, so a long backlog
// takes several passes and an empty one changes nothing. With
// GARMENT3D_BACKFILL_REQUEUE=queued it also sends again the request of every
// post whose garment is still queued or processing, for requests the worker
// dropped (it skips garment requests while no drape job is configured),
// =failed adds the posts whose garment failed, and =ready adds the ready
// ones too: a redrape of every post after a fix to the garment pipeline. A
// ready garment's Try On is off while its new job runs.
func (s *Services) Garment3DBackfill(ctx context.Context) error {
	queued := 0
	for queued < garmentBackfillMax {
		n := 0
		err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
			posts, err := repository.PostsWithoutGarment3D(ctx, tx, garmentBackfillBatch)
			if err != nil {
				return err
			}
			for _, p := range posts {
				keys, err := repository.PostImageKeys(ctx, tx, p.ID, garmentImages)
				if err != nil {
					return err
				}
				if err := queueGarment3D(ctx, tx, p.ID, p.Caption, keys, true); err != nil {
					return err
				}
				n++
			}
			return nil
		})
		if err != nil {
			return err
		}
		queued += n
		if n < garmentBackfillBatch {
			break
		}
	}
	requeued := 0
	if mode := s.Config.TryOn.RequeueGarments; mode != "" {
		statuses := []string{"queued", "processing"}
		if mode == "failed" || mode == "ready" {
			statuses = append(statuses, "failed")
		}
		if mode == "ready" {
			statuses = append(statuses, "ready")
		}
		// Rows touched by this run are newer than its start, so a pass never takes one twice.
		started := time.Now()
		for requeued < garmentBackfillMax {
			n := 0
			err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
				posts, err := repository.PostsWithOpenGarment3D(ctx, tx, statuses, started, garmentBackfillBatch)
				if err != nil {
					return err
				}
				for _, p := range posts {
					keys, err := repository.PostImageKeys(ctx, tx, p.ID, garmentImages)
					if err != nil {
						return err
					}
					again, err := requeueGarment3D(ctx, tx, p.ID, p.Caption, keys, statuses, true)
					if err != nil {
						return err
					}
					if again {
						n++
					}
				}
				return nil
			})
			if err != nil {
				return err
			}
			requeued += n
			if n < garmentBackfillBatch {
				break
			}
		}
	}
	slog.InfoContext(ctx, "garment backfill", "step", "sweep", "queued", queued, "requeued", requeued)
	return nil
}

// garmentKeyOwned is true for a key a worker result may name: inside this
// environment's prefix and free of path tricks.
func (s *Services) garmentKeyOwned(key *string) bool {
	if key == nil || *key == "" || strings.Contains(*key, "..") {
		return false
	}
	return strings.HasPrefix(*key, s.Store.Prefix()+"/")
}

// garmentResultMsg is tryon.garment_result.
type garmentResultMsg struct {
	JobID      string  `json:"job_id"`
	PostID     *string `json:"post_id"`
	SketchID   *string `json:"sketch_id"`
	Status     string  `json:"status"`
	GLBKey     *string `json:"glb_key"`
	PreviewKey *string `json:"preview_key"`
	DesignKey  *string `json:"design_key"`
	Wearer     *string `json:"wearer"`
	BaseColour *string `json:"base_colour"`
	// HemCut is true when the reader saw the photo cut off the hem (absent on older results).
	HemCut   bool    `json:"hem_cut"`
	Category *string `json:"category"`
	Reason   *string `json:"reason"`
}

// OnGarmentResult applies the worker's verdict (tryon.garment_result): the
// first result per request wins, and a result whose job is not the row's
// current one (a sketch attached since, a repeat) changes nothing. A ready
// garment turns Try On on at once; no review sits in between (R10).
func (s *Services) OnGarmentResult(ctx context.Context, raw json.RawMessage) error {
	var msg garmentResultMsg
	if err := json.Unmarshal(raw, &msg); err != nil {
		return err
	}
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		if first, err := s.firstResult(ctx, tx, kafka.EventTryOnGarmentResult); err != nil || !first {
			return err
		}
		ready := msg.Status == "ready"
		reason := msg.Reason
		if ready && (!s.garmentKeyOwned(msg.GLBKey) || (msg.PreviewKey != nil && !s.garmentKeyOwned(msg.PreviewKey)) || msg.Wearer == nil || !garmentWearers[*msg.Wearer]) {
			slog.WarnContext(ctx, "garment result refused", "step", "tryon", "reason", "foreign_key", "job", msg.JobID)
			ready, reason = false, strRef("result_rejected")
		}
		if !ready {
			msg.GLBKey, msg.PreviewKey, msg.Wearer, msg.BaseColour, msg.Category = nil, nil, nil, nil, nil
			if reason == nil {
				reason = strRef("conversion_failed")
			}
		}
		switch {
		case msg.PostID != nil:
			if _, err := repository.FinishGarment3D(ctx, tx, msg.JobID, *msg.PostID, ready, msg.GLBKey, msg.PreviewKey, msg.Wearer, msg.BaseColour, reason, validCategory(msg.Category)); err != nil {
				return err
			}
			return repository.SetGarment3DHemCut(ctx, tx, msg.JobID, *msg.PostID, ready && msg.HemCut)
		case msg.SketchID != nil:
			_, err := repository.FinishSketch(ctx, tx, msg.JobID, *msg.SketchID, ready, msg.GLBKey, msg.PreviewKey, msg.Wearer, msg.BaseColour, reason)
			return err
		}
		return nil
	})
}

// OnGarmentResultFailed fails the job whose result could not be stored.
func (s *Services) OnGarmentResultFailed(ctx context.Context, raw json.RawMessage, _ error) error {
	var msg struct {
		JobID string `json:"job_id"`
	}
	if err := json.Unmarshal(raw, &msg); err != nil {
		return err
	}
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		return repository.FailGarment3DJob(ctx, tx, msg.JobID, "result_not_applied")
	})
}

func strRef(v string) *string { return &v }

// validCategory is a worker's category when it is one the column holds, else nil.
func validCategory(c *string) *string {
	if c != nil && (*c == "top" || *c == "bottom" || *c == "outfit") {
		return c
	}
	return nil
}

// garment3DView is a garment row as the caller reads it: the model and its
// preview are signed for an hour once the garment is ready, never before.
func (s *Services) garment3DView(ctx context.Context, g *repository.Garment3DRow) *model.Garment3D {
	out := repository.Garment3DView(g)
	if out == nil || g.Status != "ready" {
		return out
	}
	sign := s.mediaURL(ctx)
	out.GLBURL = signedOrNil(sign, g.GLBKey)
	out.PreviewURL = signedOrNil(sign, g.PreviewKey)
	return out
}

func signedOrNil(sign func(string) string, key *string) *string {
	if key == nil {
		return nil
	}
	if u := sign(*key); u != "" {
		return &u
	}
	return nil
}

// ── Fit (R11): the shopper's own body wearing the garment ────────────────

func tryOnUnavailable() *Error { return CapabilityUnavailable(capability.TryOn3D) }

// fitVersion names how the fitted body is composed; a new one leaves every
// fit made before it behind. 1 is the Measure body (its sculpted head, skin and
// hair); before it the fitted body was flat with no face. 2 wears the Measure
// base tee and shorts where the garment leaves the body bare, and the item as pictured.
const fitVersion = "own-body-2"

// measuresHash names a set of measurements, the garment, the wearer and the
// hair and skin tone the body wears: a changed body, garment, wearer, hairstyle or skin tone is a new fit.
func measuresHash(measures map[string]float64, garmentKey, wearer string, look model.BodyLook) string {
	names := make([]string, 0, len(measures))
	for n := range measures {
		names = append(names, n)
	}
	sort.Strings(names)
	h := sha256.New()
	for _, n := range names {
		fmt.Fprintf(h, "%s=%.1f\n", n, measures[n])
	}
	fmt.Fprintf(h, "version=%s\n", fitVersion)
	fmt.Fprintf(h, "garment=%s\nwearer=%s\nhair=%s\nhair_colour=%s\nskin_tone=%s\n", garmentKey, wearer, look.Hair, look.HairColour, look.SkinTone)
	return hex.EncodeToString(h.Sum(nil))
}

// shopperWearer is the body a Try On draws: always the shopper's own, the one Measure shows (the account's choice, else the template), never the garment's.
func shopperWearer(choice, template, sessionTemplate *string) string {
	sex := bodySexOf(choice, template, sessionTemplate)
	return wearerFromTemplate(&sex)
}

// wearerFromTemplate is the wearer a measurement template implies.
func wearerFromTemplate(template *string) string {
	if template != nil && *template == "men" {
		return "male"
	}
	return "female"
}

// FitTryOn is POST /posts/{id}/try-on/fit: the caller's latest measurements
// fitted to the post's ready 3D garment. A fit made before for the same
// measurements is returned from the cache; otherwise the worker is asked,
// and answers ready or processing (the app asks again). While it is
// processing the fit is watched, so a shopper who leaves Try On is told when
// it is ready (FinishTryOnWatches); a fit the app receives itself marks the
// watch done with no notice.
func (s *Services) FitTryOn(ctx context.Context, p *Principal, postID string) (*model.TryOnFit, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if err := s.require(capability.TryOn3D); err != nil {
		return nil, err
	}
	if s.TryOnFitter == nil {
		return nil, tryOnUnavailable()
	}
	if err := s.take(ctx, p, ratelimit.Rule{Name: "tryon_fit", Max: 30, Window: time.Minute}); err != nil {
		return nil, err
	}
	key, hash, err := s.fitFor(ctx, p, postID, "")
	if err != nil {
		return nil, err
	}
	if err := s.as(ctx, p, func(tx pgx.Tx) error {
		if key == "" {
			return repository.WatchTryOn(ctx, tx, p.AccountID, postID, hash)
		}
		_, err := repository.DoneTryOnWatch(ctx, tx, p.AccountID, postID)
		return err
	}); err != nil {
		return nil, err
	}
	if key == "" {
		return &model.TryOnFit{Status: "processing"}, nil
	}
	return s.fitReady(ctx, key), nil
}

// fitFor is the stored key of p's fit of the post, asking the worker for it when none is cached ("" while the worker
// is still making it), and the fit's measures hash.
// want, when set, is the measures hash a watch asked about: a different one now (the shopper changed their measures or
// look) is refused before any fit is started, so the sweep never makes or announces a fit nobody asked for.
func (s *Services) fitFor(ctx context.Context, p *Principal, postID, want string) (key, hash string, err error) {
	var (
		garment  *repository.Garment3DRow
		measures = map[string]float64{}
		wearer   string
		look     model.BodyLook
		cached   string
	)
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		if _, err := repository.GetPost(ctx, tx, p.AccountID, postID, nil); err != nil {
			return err
		}
		var err error
		if garment, err = repository.GetGarment3D(ctx, tx, postID); err != nil {
			return err
		}
		if garment == nil || garment.Status != "ready" || garment.GLBKey == nil {
			return newErr(http.StatusNotFound, "garment_not_ready", "This look has no 3D garment yet")
		}
		session, girths, err := bodySession(ctx, tx, p.SelfCustomerID, true)
		if err != nil {
			return err
		}
		if session == nil {
			return noMeasurements()
		}
		measures["height"] = math.Round(*session.InputHeightCM*10) / 10
		measures["bust"], measures["waist"], measures["hips"] = girths["bust"], girths["waist"], girths["hip"]
		template, row, err := repository.CustomerBodyLook(ctx, tx, p.SelfCustomerID)
		if err != nil {
			return err
		}
		wearer = shopperWearer(row.Choice, template, session.Template)
		look = bodyLookOf(bodySexOf(row.Choice, template, session.Template), row)
		hash = measuresHash(measures, *garment.GLBKey, wearer, look)
		cached, err = repository.GetGarmentFit(ctx, tx, postID, p.AccountID, hash)
		return err
	})
	if err != nil {
		return "", "", err
	}
	if want != "" && hash != want {
		return "", hash, conflict("measures_changed", "The measures changed since this fit was asked for")
	}
	if cached != "" {
		return cached, hash, nil
	}
	res, err := s.TryOnFitter.Fit(ctx, tryon.FitRequest{PostID: postID, GarmentGLBKey: *garment.GLBKey, Wearer: wearer, Measures: measures, Look: &tryon.Look{Hair: look.Hair, HairColour: look.HairColour, SkinTone: look.SkinTone}, MeasuresHash: hash})
	if err != nil {
		slog.WarnContext(ctx, "try on fit failed", "step", "tryon", "post", postID, "error", err)
		if errors.Is(err, tryon.ErrRefused) {
			return "", hash, tryOnFitRefused()
		}
		return "", hash, tryOnBusy()
	}
	if res.Status != "ready" {
		return "", hash, nil
	}
	if res.GLBKey == "" || strings.Contains(res.GLBKey, "..") {
		return "", hash, tryOnBusy()
	}
	if err := s.as(ctx, p, func(tx pgx.Tx) error {
		return repository.PutGarmentFit(ctx, tx, postID, p.AccountID, hash, res.GLBKey)
	}); err != nil {
		return "", hash, err
	}
	return res.GLBKey, hash, nil
}

// tryOnFitRefused answers the app as tryOnBusy does (it retries the same way), with its own code so a watch ends on it.
func tryOnFitRefused() *Error {
	return &Error{Status: http.StatusServiceUnavailable, Code: "tryon_fit_refused", Message: "Try On is busy; try again in a moment"}
}

func tryOnBusy() *Error {
	return &Error{Status: http.StatusServiceUnavailable, Code: "tryon_unavailable", Message: "Try On is busy; try again in a moment"}
}

func noMeasurements() *Error {
	return conflict("no_measurements", "Measure yourself first so the dress can be fitted to you")
}

func (s *Services) fitReady(ctx context.Context, key string) *model.TryOnFit {
	u := s.mediaURL(ctx)(key)
	out := &model.TryOnFit{Status: "ready", BodyIncluded: true}
	if u != "" {
		out.GLBURL = &u
	}
	return out
}

// ── Designer sketches ────────────────────────────────────────────────────

// SketchInput is POST /designer/garment-sketches. ImageKey names the sketch
// upload (kind sketch): the media id its batch returned, or its stored key.
type SketchInput struct {
	ImageKey   string `json:"image_key"`
	MediaID    string `json:"media_id"`
	Title      string `json:"title"`
	WearerHint string `json:"wearer_hint"`
}

const sketchesPerDay = 20

// sketchMedia finds the caller's unused sketch upload.
func sketchMedia(ctx context.Context, tx pgx.Tx, p *Principal, ref string) (*repository.MediaRow, error) {
	bad := invalid("image_key must be a sketch you uploaded for this")
	if ref == "" {
		return nil, bad
	}
	var rows []repository.MediaRow
	var err error
	if _, perr := uuid.Parse(ref); perr == nil {
		rows, err = repository.GetMedia(ctx, tx, []string{ref})
	} else {
		rows, err = repository.GetMediaByKey(ctx, tx, p.AccountID, ref)
	}
	if err != nil {
		return nil, err
	}
	if len(rows) != 1 || rows[0].AccountID != p.AccountID || rows[0].Kind != "sketch" || rows[0].Stage != "tmp" {
		return nil, bad
	}
	return &rows[0], nil
}

// CreateGarmentSketch stores a designer's uploaded sketch and sends it to be
// made into a 3D garment (R4: sketch to 3D).
func (s *Services) CreateGarmentSketch(ctx context.Context, p *Principal, in SketchInput) (*model.GarmentSketch, error) {
	designerID, err := requireDesigner(p, "Enable a designer profile to sketch")
	if err != nil {
		return nil, err
	}
	if err := active(p); err != nil {
		return nil, err
	}
	title := strings.TrimSpace(in.Title)
	if utf8.RuneCountInString(title) > 80 {
		return nil, tryOnInvalid("title", "Keep the title to 80 characters")
	}
	var hint *string
	if in.WearerHint != "" {
		if !garmentWearers[in.WearerHint] {
			return nil, tryOnInvalid("wearer_hint", "wearer_hint is female or male")
		}
		hint = &in.WearerHint
	}
	if err := s.take(ctx, p, ratelimit.Rule{Name: "social", Max: int64(s.Config.Limits.SocialPerMin), Window: time.Minute}); err != nil {
		return nil, err
	}
	ref := in.MediaID
	if ref == "" {
		ref = in.ImageKey
	}
	var media *repository.MediaRow
	if err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		if n, err := repository.CountSketchesToday(ctx, tx, designerID); err != nil {
			return err
		} else if n >= sketchesPerDay {
			return rateLimited(time.Hour, "You've sent the most sketches for today")
		}
		media, err = sketchMedia(ctx, tx, p, ref)
		return err
	}); err != nil {
		return nil, err
	}
	sketchID, jobID := uuid.NewString(), uuid.NewString()
	dst := path.Join(s.Store.Prefix(), "media", "sketch", sketchID, "source.jpg")
	if err := s.Store.Copy(ctx, media.Key, dst); err != nil {
		return nil, err
	}
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		var stage string
		if err := tx.QueryRow(ctx, `SELECT stage FROM media WHERE id = $1 FOR UPDATE`, media.ID).Scan(&stage); err != nil {
			return err
		}
		if stage != "tmp" {
			return invalid("image_key must be a sketch you uploaded for this")
		}
		if err := repository.InsertSketch(ctx, tx, sketchID, designerID, title, dst, hint, jobID); err != nil {
			return err
		}
		if err := repository.ConfirmMedia(ctx, tx, media.ID, dst); err != nil {
			return err
		}
		return repository.EnqueueRequest(ctx, tx, kafka.EventTryOnGarmentRequested, jobID, jobID,
			garmentRequest(jobID, nil, &sketchID, "sketch", []string{dst}, hint, title))
	})
	if err != nil {
		s.dropUnreferenced(ctx, dst)
		return nil, err
	}
	_ = s.Store.Delete(ctx, media.Key)
	var row *repository.SketchRow
	err = s.as(ctx, p, func(tx pgx.Tx) (err error) {
		row, err = repository.GetSketch(ctx, tx, designerID, sketchID)
		return err
	})
	if err != nil {
		return nil, err
	}
	return s.sketchView(ctx, *row), nil
}

// GarmentSketches lists the caller's sketches, newest first.
func (s *Services) GarmentSketches(ctx context.Context, p *Principal) (*model.Page[model.GarmentSketch], error) {
	designerID, err := requireDesigner(p, "Enable a designer profile to sketch")
	if err != nil {
		return nil, err
	}
	var rows []repository.SketchRow
	if err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		rows, err = repository.SketchesOf(ctx, tx, designerID, 100)
		return err
	}); err != nil {
		return nil, err
	}
	out := &model.Page[model.GarmentSketch]{Items: make([]model.GarmentSketch, 0, len(rows))}
	for _, r := range rows {
		out.Items = append(out.Items, *s.sketchView(ctx, r))
	}
	return out, nil
}

// sketchView is a sketch as its designer reads it: files signed once ready.
func (s *Services) sketchView(ctx context.Context, r repository.SketchRow) *model.GarmentSketch {
	v := &model.GarmentSketch{ID: r.ID, Title: r.Title, WearerHint: r.WearerHint, Status: r.Status, Reason: r.Reason,
		BaseColour: r.BaseColour, CreatedAt: r.CreatedAt}
	if r.Status == "ready" {
		sign := s.mediaURL(ctx)
		v.GLBURL, v.PreviewURL = signedOrNil(sign, r.GLBKey), signedOrNil(sign, r.PreviewKey)
	}
	return v
}

// AttachGarment3D makes a ready sketch the 3D garment of the caller's own
// post, in place of the one made from its pictures.
func (s *Services) AttachGarment3D(ctx context.Context, p *Principal, postID, sketchID string) (*model.Garment3D, error) {
	designerID, err := requireDesigner(p, "Enable a designer profile first")
	if err != nil {
		return nil, err
	}
	if err := active(p); err != nil {
		return nil, err
	}
	if _, err := uuid.Parse(sketchID); err != nil {
		return nil, tryOnInvalid("sketch_id", "sketch_id must be one of your sketches")
	}
	var row *repository.Garment3DRow
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		author, err := repository.GetPostAuthor(ctx, tx, p.AccountID, postID)
		if err != nil {
			return err
		}
		if author.DesignerID != designerID {
			return ErrNotFound
		}
		sketch, err := repository.GetSketch(ctx, tx, designerID, sketchID)
		if errors.Is(err, repository.ErrNotFound) {
			return tryOnInvalid("sketch_id", "sketch_id must be one of your sketches")
		}
		if err != nil {
			return err
		}
		if sketch.Status != "ready" || sketch.GLBKey == nil {
			return conflict("sketch_not_ready", "That sketch is not a 3D garment yet")
		}
		if err := repository.AttachSketchGarment(ctx, tx, postID, sketch); err != nil {
			return err
		}
		row, err = repository.GetGarment3D(ctx, tx, postID)
		return err
	})
	if err != nil {
		return nil, err
	}
	return s.garment3DView(ctx, row), nil
}
