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
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/capability"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

// ── Try On pictures (R59; docs/api.md §2.12) ─────────────────────────────

const (
	// renderStale is how long a render may stay open before it reads as failed and may be asked for again.
	renderStale = 15 * time.Minute
	// renderPerDay, renderPerPostHour and renderPerPortraitHour are the limits when the config sets none.
	renderPerDay          = 20
	renderPerPostHour     = 5
	renderPerPortraitHour = 3
	// reviewRenderFactor widens every render limit for the store review account.
	reviewRenderFactor = 5
)

// renderToneHex is the colour each garment tone is drawn in (the garment-* design tokens).
var renderToneHex = map[string]string{"indigo": "#8E9AB5", "rose": "#D9A7A8", "sage": "#9DB1A0", "ivory": "#EDE3D3"}

// RenderInput is POST /posts/{id}/try-on/render: the fabric and colour the
// shopper picked from the look's own options, either of them absent.
type RenderInput struct {
	FabricID *string `json:"fabric_id"`
	ColourID *string `json:"colour_id"`
}

// renderPerson is who the picture is made on: the shopper's own front photo,
// or their 3D body drawn from Measures, which the worker has photographed as a
// real person of that build and look before it is dressed.
type renderPerson struct {
	Kind     string
	Key      string
	Version  string
	Measures map[string]any
	// Look is the body look a body picture is drawn with; nil for a photo.
	Look   map[string]any
	Wearer string
	// bodyChosen is whether the account chose its body (Settings > Body or
	// onboarding); a portrait is never asked for before it has.
	bodyChosen bool
}

// noPerson is the refusal for a shopper there is nobody to draw. next is what is missing:
// "capture_photo" (no photo and no measurements) or "choose_look" (measurements, but no body look).
func noPerson(next string) *Error {
	msg := "Take your photo in Measure so the look can be shown on you"
	if next == "choose_look" {
		msg = "Choose your body look so the look can be shown on you"
	}
	e := conflict("no_person", msg)
	e.Details = map[string]any{"next": next}
	return e
}

// noPersonNext names what a shopper with nobody to draw still lacks: the body look when
// their latest session already carries the measurements, else a photo or measurements.
func (s *Services) noPersonNext(ctx context.Context, tx pgx.Tx, p *Principal) (string, error) {
	session, _, err := bodySession(ctx, tx, p.SelfCustomerID, true)
	if err != nil {
		return "", err
	}
	if session != nil {
		return "choose_look", nil
	}
	return "capture_photo", nil
}

// bodyRenderVersion is how a picture of a body is made; a new one leaves
// every body picture made before it behind. 2 dresses a photographed stand-in
// of the body (FASHN model-create); before it the drawn mannequin itself was
// dressed, which was never photo-real.
const bodyRenderVersion = "v2"

// renderVariantHash names one picture: the person source and its version,
// the garment and the fabric and colour; any change is a new picture.
func renderVariantHash(person *renderPerson, postID, garmentKey string, fabricID, colourID *string) string {
	version := "v1"
	if person.Kind == "body" {
		version = bodyRenderVersion
	}
	h := sha256.New()
	fmt.Fprintf(h, "%s\nperson=%s\nkey=%s\nversion=%s\nlook=%s\npost=%s\ngarment=%s\nfabric=%s\ncolour=%s\n",
		version, person.Kind, person.Key, person.Version, lookID(person.Look), postID, garmentKey, deref(fabricID), deref(colourID))
	return hex.EncodeToString(h.Sum(nil))
}

// lookID names a body look for the variant hash; empty for a photo.
func lookID(look map[string]any) string {
	if look == nil {
		return ""
	}
	return fmt.Sprintf("%v|%v|%v|%v", look["sex"], look["hair"], look["hair_colour"], look["skin_tone"])
}

func blankToNil(v *string) *string {
	if v == nil || strings.TrimSpace(*v) == "" {
		return nil
	}
	t := strings.TrimSpace(*v)
	return &t
}

// renderChoice checks the picked fabric and colour against what the look
// offers and returns the colour's hex, null when none is picked.
func renderChoice(g *model.TryOnGarment, in RenderInput) (*string, error) {
	var options model.TryOnGarment
	if g != nil {
		options = *g
	}
	if in.FabricID != nil && !offers(options.Fabrics, *in.FabricID, func(f model.TryOnFabric) string { return f.ID }) {
		return nil, tryOnInvalid("fabric_id", "Pick one of the look's fabrics")
	}
	if in.ColourID == nil {
		return nil, nil
	}
	for _, c := range options.Colours {
		if c.ID == *in.ColourID {
			hex, ok := renderToneHex[c.Tone]
			if !ok {
				return nil, nil
			}
			return &hex, nil
		}
	}
	return nil, tryOnInvalid("colour_id", "Pick one of the look's colours")
}

// latestFront is the caller's latest complete vault session and its confirmed
// front photo; the session is nil when there is none and the photo is nil
// when the session has none.
func latestFront(ctx context.Context, tx pgx.Tx, p *Principal) (*repository.SessionRow, *repository.Asset, error) {
	sessionID, err := repository.LatestCompleteSession(ctx, tx, p.SelfCustomerID)
	if errors.Is(err, repository.ErrNotFound) {
		return nil, nil, nil
	}
	if err != nil {
		return nil, nil, err
	}
	session, err := repository.GetSession(ctx, tx, sessionID)
	if err != nil {
		return nil, nil, err
	}
	assets, err := repository.ListAssets(ctx, tx, session.ID)
	if err != nil {
		return nil, nil, err
	}
	if a, ok := assets["front"]; ok && a.Stage == "confirmed" {
		return session, &a, nil
	}
	return session, nil, nil
}

// currentRender is r when it still shows the caller as they are now: a picture
// made from a body is dropped once the look or measures changed, and one made from a photo once the latest front photo is another one (or
// gone), or the garment, fabric or colour moved on; nil otherwise.
func (s *Services) currentRender(ctx context.Context, tx pgx.Tx, p *Principal, postID string, r *repository.TryOnRenderRow, garment *repository.Garment3DRow) (*repository.TryOnRenderRow, error) {
	if r == nil {
		return nil, nil
	}
	if r.PersonKind == "body" {
		// A picture of the body is dropped when the shopper's look, sex or measures moved on, or a photo became the person to use.
		if garment == nil || garment.GLBKey == nil {
			return nil, nil
		}
		person, err := s.choosePerson(ctx, tx, p, garment)
		if err != nil || person == nil || person.Kind != "body" {
			return nil, err
		}
		if renderVariantHash(person, postID, *garment.GLBKey, r.FabricID, r.ColourID) != r.VariantHash {
			return nil, nil
		}
		return r, nil
	}
	if r.PersonKind != "photo" {
		return r, nil
	}
	_, front, err := latestFront(ctx, tx, p)
	if err != nil || front == nil || garment == nil || garment.GLBKey == nil {
		return nil, err
	}
	person := &renderPerson{Kind: "photo", Key: front.Key, Version: front.ID}
	if renderVariantHash(person, postID, *garment.GLBKey, r.FabricID, r.ColourID) != r.VariantHash {
		return nil, nil
	}
	return r, nil
}

// choosePerson chooses who the picture is made on: the shopper's own front
// photo from their latest saved session when they agreed to it going to a
// try-on provider, else their body when a recent
// session carries a height, bust, waist and hips; nil when neither.
func (s *Services) choosePerson(ctx context.Context, tx pgx.Tx, p *Principal, garment *repository.Garment3DRow) (*renderPerson, error) {
	session, front, err := latestFront(ctx, tx, p)
	if err != nil {
		return nil, err
	}
	template, row, err := repository.CustomerBodyLook(ctx, tx, p.SelfCustomerID)
	if err != nil {
		return nil, err
	}
	consented, _, err := repository.TryOnPhotoConsent(ctx, tx, p.AccountID)
	if err != nil {
		return nil, err
	}
	if consented && front != nil {
		return &renderPerson{Kind: "photo", Key: front.Key, Version: front.ID, Wearer: shopperWearer(row.Choice, template, session.Template)}, nil
	}
	// Without a usable photo the body stands in only for a shopper who chose its look,
	// built from the same session as Measure's body (a newer partial one does not hide it).
	measured, girths, err := bodySession(ctx, tx, p.SelfCustomerID, true)
	if err != nil || measured == nil {
		return nil, err
	}
	sex := bodySexOf(row.Choice, template, measured.Template)
	if row.SkinTone == nil || sex == "neutral" {
		return nil, nil
	}
	look := bodyLookOf(sex, row)
	height := math.Round(*measured.InputHeightCM*10) / 10
	return &renderPerson{Kind: "body", Key: bodyKey(height, girths), Wearer: shopperWearer(row.Choice, template, measured.Template), Measures: map[string]any{
		"height": height, "bust": girths["bust"], "waist": girths["waist"], "hips": girths["hip"]},
		Look: map[string]any{"sex": wearerFromTemplate(&sex), "hair": look.Hair, "hair_colour": look.HairColour, "skin_tone": look.SkinTone}}, nil
}

// The reasons a 429 on a render names in its details (error.details.reason).
const (
	RenderDayLimit          = "render_day_limit"
	RenderPostHourLimit     = "render_post_hour_limit"
	RenderPortraitHourLimit = "render_portrait_hour_limit"
)

// renderLimits are the pictures one account may ask for in 24 hours (Try On
// pictures and portraits together), for one post in an hour and portraits in
// an hour.
func (s *Services) renderLimits() (day, postHour, portraitHour int) {
	day, postHour, portraitHour = renderPerDay, renderPerPostHour, renderPerPortraitHour
	if s.Config != nil {
		if v := s.Config.TryOn.RendersPerDay; v > 0 {
			day = v
		}
		if v := s.Config.TryOn.RendersPerPostHour; v > 0 {
			postHour = v
		}
		if v := s.Config.TryOn.RendersPerPortraitHour; v > 0 {
			portraitHour = v
		}
	}
	return day, postHour, portraitHour
}

// checkRenderLimits refuses a render once the account is over the day limit
// or the hour limit of what it asks for: one post, or portraits (postID "").
func (s *Services) checkRenderLimits(ctx context.Context, tx pgx.Tx, p *Principal, postID string) error {
	day, postHour, portraitHour := s.renderLimits()
	if p.ReviewAccount {
		// The store reviewer's account is shared by every device and reviewer: its limits are wider.
		day, postHour, portraitHour = day*reviewRenderFactor, postHour*reviewRenderFactor, portraitHour*reviewRenderFactor
	}
	hour := struct {
		post, purpose string
		max           int
		msg           string
		reason        string
	}{postID, "", postHour, "You've asked for the most pictures of this look for now", RenderPostHourLimit}
	if postID == "" {
		hour.purpose, hour.max, hour.msg, hour.reason = "portrait", portraitHour, "You've asked for the most portraits for now", RenderPortraitHourLimit
	}
	for _, l := range []struct {
		post, purpose string
		window        time.Duration
		max           int
		msg           string
		reason        string
	}{
		{"", "", 24 * time.Hour, day, "You've asked for the most Try On pictures for today", RenderDayLimit},
		{hour.post, hour.purpose, time.Hour, hour.max, hour.msg, hour.reason},
	} {
		n, wait, err := repository.CountTryOnRenders(ctx, tx, p.AccountID, l.post, l.purpose, l.window)
		if err != nil {
			return err
		}
		if n >= l.max {
			e := rateLimited(wait, l.msg)
			// Which limit it was and when it lifts, so the app can say the real reason (a 24-hour cap is not a few minutes).
			e.Details = map[string]any{"reason": l.reason, "limit": l.max, "window_seconds": int(l.window / time.Second), "reset_at": s.Now().Add(wait).UTC().Format(time.RFC3339)}
			return e
		}
	}
	return nil
}

// queueRender answers from the caller's picture of a variant when it is
// ready or still fresh, and otherwise queues it (after the limits) and sends
// the request built for its job; it returns the row as it stands. postID ""
// is a portrait.
func (s *Services) queueRender(ctx context.Context, tx pgx.Tx, p *Principal, postID, hash string, person *renderPerson, in RenderInput, request func(jobID string) map[string]any) (*repository.TryOnRenderRow, error) {
	row, err := repository.GetTryOnRender(ctx, tx, p.AccountID, postID, hash)
	if err != nil {
		return nil, err
	}
	if row != nil && (row.Status == "ready" || (row.Status != "failed" && time.Since(row.RequestedAt) < renderStale)) {
		return row, nil
	}
	if err := s.checkRenderLimits(ctx, tx, p, postID); err != nil {
		return nil, err
	}
	jobID := uuid.NewString()
	queued, err := repository.QueueTryOnRender(ctx, tx, p.AccountID, postID, hash, jobID, person.Kind, in.FabricID, in.ColourID, renderStale)
	if err != nil {
		return nil, err
	}
	if queued {
		if err := repository.LogTryOnRender(ctx, tx, p.AccountID, postID); err != nil {
			return nil, err
		}
		if err := repository.EnqueueRequest(ctx, tx, kafka.EventTryOnRenderRequested, jobID, jobID, request(jobID)); err != nil {
			return nil, err
		}
	}
	return repository.GetTryOnRender(ctx, tx, p.AccountID, postID, hash)
}

// RenderTryOn is POST /posts/{id}/try-on/render: a picture of the caller
// wearing the look. A picture made before for the same person, garment,
// fabric and colour is returned (ready) or awaited (rendering); otherwise the
// worker is asked and the answer is rendering, to be read from GET
// /posts/{id}/try-on or by asking again.
func (s *Services) RenderTryOn(ctx context.Context, p *Principal, postID string, in RenderInput) (*model.TryOnRender, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if err := s.require(capability.TryOnRender); err != nil {
		return nil, err
	}
	if _, err := uuid.Parse(postID); err != nil {
		return nil, ErrNotFound
	}
	in.FabricID, in.ColourID = blankToNil(in.FabricID), blankToNil(in.ColourID)
	var row *repository.TryOnRenderRow
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		if _, err := repository.GetPost(ctx, tx, p.AccountID, postID, nil); err != nil {
			return err
		}
		facts, err := repository.GetTryOnFacts(ctx, tx, p.AccountID, postID)
		if err != nil {
			return err
		}
		garment := facts.Garment3D
		if garment == nil || garment.Status != "ready" || garment.GLBKey == nil {
			return newErr(http.StatusNotFound, "garment_not_ready", "This look has no 3D garment yet")
		}
		image, err := repository.PostRenderImageKey(ctx, tx, postID)
		if err != nil {
			return err
		}
		if image == "" {
			return newErr(http.StatusNotFound, "garment_not_ready", "This look has no picture to dress you in")
		}
		colourHex, err := renderChoice(facts.Garment, in)
		if err != nil {
			return err
		}
		person, err := s.choosePerson(ctx, tx, p, garment)
		if err != nil {
			return err
		}
		if person == nil {
			next, err := s.noPersonNext(ctx, tx, p)
			if err != nil {
				return err
			}
			return noPerson(next)
		}
		hash := renderVariantHash(person, postID, *garment.GLBKey, in.FabricID, in.ColourID)
		row, err = s.queueRender(ctx, tx, p, postID, hash, person, in, func(jobID string) map[string]any {
			return renderRequest(jobID, p.AccountID, postID, person, image, *garment.GLBKey, in, colourHex)
		})
		return err
	})
	if err != nil {
		return nil, err
	}
	return s.renderView(ctx, row), nil
}

// renderRequest is tryon.render_requested for a Try On picture (contract/tryon.render_requested.schema.json).
func renderRequest(jobID, accountID, postID string, person *renderPerson, image, glb string, in RenderInput, colourHex *string) map[string]any {
	var measures, look any
	if person.Measures != nil {
		measures, look = person.Measures, person.Look
	}
	return map[string]any{
		"job_id": jobID, "purpose": "try_on", "post_id": postID, "account_id": accountID,
		"person":            map[string]any{"kind": person.Kind, "key": person.Key},
		"garment_image_key": image, "garment_glb_key": glb,
		"fabric_id": in.FabricID, "colour_id": in.ColourID, "colour_hex": colourHex,
		"measures": measures, "look": look, "wearer": person.Wearer,
	}
}

// portraitRequest is tryon.render_requested for a portrait: the photo alone,
// the worker dresses it in its own base clothing for the wearer.
func portraitRequest(jobID, accountID string, person *renderPerson) map[string]any {
	return map[string]any{
		"job_id": jobID, "purpose": "portrait", "post_id": nil, "account_id": accountID,
		"person":            map[string]any{"kind": "photo", "key": person.Key},
		"garment_image_key": nil, "garment_glb_key": nil,
		"fabric_id": nil, "colour_id": nil, "colour_hex": nil, "measures": nil, "look": nil, "wearer": person.Wearer,
	}
}

// renderView is a picture as its owner reads it: the file is signed for an
// hour once it is ready, never before and never for anyone else.
func (s *Services) renderView(ctx context.Context, r *repository.TryOnRenderRow) *model.TryOnRender {
	if r == nil {
		return nil
	}
	v := &model.TryOnRender{PersonKind: r.PersonKind}
	switch {
	case r.Status == "ready":
		v.Status = "ready"
		if r.ImageKey != nil {
			if u, err := s.Store.SignedURL(ctx, *r.ImageKey, mediaTTL); err != nil {
				slog.WarnContext(ctx, "try on picture not signed", "step", "tryon", "render", r.ID, "error", err)
			} else {
				v.ImageURL = &u
			}
		}
	case r.Status == "failed":
		v.Status, v.Reason = "failed", r.Reason
	case time.Since(r.RequestedAt) >= renderStale:
		v.Status, v.Reason = "failed", strRef("timed_out")
	default:
		v.Status = "rendering"
	}
	return v
}

// dropRenderFiles deletes the stored pictures of rows that are gone.
func (s *Services) dropRenderFiles(ctx context.Context, keys []string) {
	ctx = context.WithoutCancel(ctx)
	failed := 0
	for _, k := range keys {
		if err := s.Store.Delete(ctx, k); err != nil {
			failed++
		}
	}
	if failed > 0 {
		slog.WarnContext(ctx, "try on pictures not deleted", "step", "tryon", "failed", failed)
	}
}

// StandInPrefix is where the tryon worker keeps the photographed stand-ins of
// an account's body (`standin-<digest>.png`, api/tryon/worker/render_handler.py):
// no row names them, so every delete of body, Try On or consent data lists them here.
func StandInPrefix(store storage.Store, accountID string) string {
	return store.Prefix() + "/media/tryon-render/" + accountID + "/standin-"
}

// dropStandIns deletes every photographed stand-in of the account's body; the
// next picture of a body photographs it again.
func (s *Services) dropStandIns(ctx context.Context, accountID string) {
	ctx = context.WithoutCancel(ctx)
	list, err := s.Store.List(ctx, StandInPrefix(s.Store, accountID))
	if err != nil {
		slog.WarnContext(ctx, "try on stand-ins not listed", "step", "tryon", "error", err)
		return
	}
	for _, o := range list {
		if err := s.Store.Delete(ctx, o.Key); err != nil && !errors.Is(err, storage.ErrMissing) {
			slog.WarnContext(ctx, "try on stand-in not deleted", "step", "tryon", "error", err)
		}
	}
}

// DeleteTryOnRender is DELETE /posts/{id}/try-on/render: the caller's own
// pictures of the post, rows and files; another account's are never touched.
func (s *Services) DeleteTryOnRender(ctx context.Context, p *Principal, postID string) error {
	if _, err := uuid.Parse(postID); err != nil {
		return ErrNotFound
	}
	var keys []string
	if err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		keys, err = repository.DeleteTryOnRenders(ctx, tx, p.AccountID, postID, "try_on", false)
		return err
	}); err != nil {
		return err
	}
	s.dropRenderFiles(ctx, keys)
	s.dropStandIns(ctx, p.AccountID)
	return nil
}

// TryOnConsent is GET /me/try-on-consent.
func (s *Services) TryOnConsent(ctx context.Context, p *Principal) (*model.TryOnConsent, error) {
	var out model.TryOnConsent
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		out.TryOnPhotoConsent, out.UpdatedAt, err = repository.TryOnPhotoConsent(ctx, tx, p.AccountID)
		return err
	})
	return &out, err
}

// SetTryOnConsent is PUT /me/try-on-consent. The app words the consent: the
// photo is sent to a try-on provider; it covers Try On pictures and portraits.
// Withdrawing it deletes every picture made from the caller's photo, files included.
func (s *Services) SetTryOnConsent(ctx context.Context, p *Principal, on bool) (*model.TryOnConsent, error) {
	if on {
		if err := active(p); err != nil {
			return nil, err
		}
	}
	var out model.TryOnConsent
	var keys []string
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		if out.UpdatedAt, err = repository.SetTryOnPhotoConsent(ctx, tx, p.AccountID, on); err != nil {
			return err
		}
		out.TryOnPhotoConsent = on
		if !on {
			keys, err = repository.DeleteTryOnRenders(ctx, tx, p.AccountID, "", "", true)
		}
		return err
	})
	if err != nil {
		return nil, err
	}
	s.dropRenderFiles(ctx, keys)
	if !on {
		s.dropStandIns(ctx, p.AccountID)
	}
	return &out, nil
}

// renderResultMsg is tryon.render_result.
type renderResultMsg struct {
	JobID     string  `json:"job_id"`
	PostID    *string `json:"post_id"`
	AccountID string  `json:"account_id"`
	Status    string  `json:"status"`
	ImageKey  *string `json:"image_key"`
	Reason    *string `json:"reason"`
}

// OnTryOnRenderResult applies the worker's verdict (tryon.render_result): the
// first result per request wins, a result for a job that is not the row's
// current one changes nothing, and a picture named outside this environment's
// files fails the render. A picture nobody holds any more (its post or its
// owner's row is gone) is deleted when it sits in the account's own media/tryon-render/ folder.
func (s *Services) OnTryOnRenderResult(ctx context.Context, raw json.RawMessage) error {
	var msg renderResultMsg
	if err := json.Unmarshal(raw, &msg); err != nil {
		return err
	}
	var orphan []string
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		if first, err := s.firstResult(ctx, tx, kafka.EventTryOnRenderResult); err != nil || !first {
			return err
		}
		ready, reason := msg.Status == "ready", msg.Reason
		if ready && !s.garmentKeyOwned(msg.ImageKey) {
			slog.WarnContext(ctx, "render result refused", "step", "tryon", "reason", "foreign_key", "job", msg.JobID)
			ready, reason = false, strRef("result_rejected")
		}
		image := msg.ImageKey
		if !ready {
			image = nil
			if reason == nil {
				reason = strRef("render_failed")
			}
		}
		applied, err := repository.FinishTryOnRender(ctx, tx, msg.JobID, msg.AccountID, deref(msg.PostID), ready, image, reason)
		if err != nil || applied || image == nil || !strings.HasPrefix(*image, s.Store.Prefix()+"/media/tryon-render/"+msg.AccountID+"/") {
			return err
		}
		held, err := repository.TryOnRenderKeyHeld(ctx, tx, *image)
		if err == nil && !held {
			orphan = append(orphan, *image)
		}
		return err
	})
	if err == nil {
		s.dropRenderFiles(ctx, orphan)
	}
	return err
}

// OnTryOnRenderResultFailed fails the job whose result could not be stored.
func (s *Services) OnTryOnRenderResultFailed(ctx context.Context, raw json.RawMessage, _ error) error {
	var msg struct {
		JobID string `json:"job_id"`
	}
	if err := json.Unmarshal(raw, &msg); err != nil {
		return err
	}
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		return repository.FailTryOnRenderJob(ctx, tx, msg.JobID, "result_not_applied")
	})
}

// ── The Measure tab's portrait (R60) ─────────────────────────────────────

// bodyChoiceRequired is the refusal of a portrait for an account that never
// chose its body: the clothing follows the body, so the app asks first.
func bodyChoiceRequired() *Error {
	return conflict("body_choice_required", "Choose which body to show first")
}

func consentRequired(what string) *Error {
	e := conflict("consent_required", "Allow your photo to be sent to a try-on provider first")
	e.Details = map[string]any{"consent": what}
	return e
}

// portraitSource is the caller's own front photo from their latest saved
// session, with the wearer the vault profile implies. A portrait never falls
// back to the body: no photo is no_person.
func (s *Services) portraitSource(ctx context.Context, tx pgx.Tx, p *Principal) (*renderPerson, error) {
	session, front, err := latestFront(ctx, tx, p)
	if err != nil {
		return nil, err
	}
	if session == nil || front == nil {
		return nil, noPerson("capture_photo")
	}
	template, row, err := repository.CustomerBodyLook(ctx, tx, p.SelfCustomerID)
	if err != nil {
		return nil, err
	}
	chosen := row.Choice != nil && validBodyChoice(*row.Choice)
	return &renderPerson{Kind: "photo", Key: front.Key, Version: front.ID, Wearer: portraitWearer(row.Choice, template, session.Template), bodyChosen: chosen}, nil
}

// portraitAsPhotographed is the portrait wearer of the Unisex body: no stock
// set is swapped in, the worker keeps the shopper's own photo as taken (owner
// ruling 14 Dec, N215).
const portraitAsPhotographed = "unisex"

// portraitWearer is the base clothing a portrait is dressed in: the account's
// body choice first (Settings > Body), then the customer's and the session's
// template, as the 3D body reads them. The Unisex body, chosen, wears no set;
// an account that never chose and has no template keeps the women's set.
func portraitWearer(choice, template, sessionTemplate *string) string {
	if choice != nil && *choice == "neutral" {
		return portraitAsPhotographed
	}
	sex := bodySexOf(choice, template, sessionTemplate)
	return wearerFromTemplate(&sex)
}

// portraitPerson is portraitSource once the caller has agreed to the photo
// going to a try-on provider (else consent_required) and, when the client can
// ask (askBody), has chosen their body (else body_choice_required: the
// clothing is never guessed). A client that cannot ask, an app built before
// the question, keeps the older answer: the wearer read from the measurement
// set, else the women's set.
func (s *Services) portraitPerson(ctx context.Context, tx pgx.Tx, p *Principal, askBody bool) (*renderPerson, error) {
	person, err := s.portraitSource(ctx, tx, p)
	if err != nil {
		return nil, err
	}
	consented, _, err := repository.TryOnPhotoConsent(ctx, tx, p.AccountID)
	if err != nil {
		return nil, err
	}
	if !consented {
		return nil, consentRequired("try_on_photo")
	}
	if askBody && !person.bodyChosen {
		return nil, bodyChoiceRequired()
	}
	return person, nil
}

// portraitClothing is the version of the stock base clothing the worker dresses
// each wearer in (api/tryon assets/base-clothing): bumping one makes every
// portrait of that wearer stale, so it is drawn again in the new clothing. In
// 2 each set is laid out as one outfit, top above bottom: the folded tee beside
// loose shorts (male) and the bodysuit beside leggings (female) were drawn as
// dresses.
var portraitClothing = map[string]string{"female": "2", "male": "2"}

// portraitVariantHash names one portrait: the photo and its version, the
// wearer the base clothing is picked for, and that clothing's version.
func portraitVariantHash(person *renderPerson) string {
	h := sha256.New()
	fmt.Fprintf(h, "v1\nportrait\nkey=%s\nversion=%s\nwearer=%s\n", person.Key, person.Version, person.Wearer)
	if v := portraitClothing[person.Wearer]; v != "" {
		fmt.Fprintf(h, "clothing=%s\n", v)
	}
	return hex.EncodeToString(h.Sum(nil))
}

// RenderPortrait is POST /me/measure/portrait: a picture of the caller in
// stock base clothing for the Measure tab's body panel, made from their own
// front photo with the same render service and privacy rules as Try On.
// askBody is whether the client asks which body to show (X-Apparule-Handles).
func (s *Services) RenderPortrait(ctx context.Context, p *Principal, askBody bool) (*model.TryOnRender, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if err := s.require(capability.TryOnRender); err != nil {
		return nil, err
	}
	var row *repository.TryOnRenderRow
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		person, err := s.portraitPerson(ctx, tx, p, askBody)
		if err != nil {
			return err
		}
		row, err = s.queueRender(ctx, tx, p, "", portraitVariantHash(person), person, RenderInput{}, func(jobID string) map[string]any {
			return portraitRequest(jobID, p.AccountID, person)
		})
		return err
	})
	if err != nil {
		return nil, err
	}
	return s.renderView(ctx, row), nil
}

// Portrait is GET /me/measure/portrait: the caller's portrait of their
// current front photo (and wearer), nil before they asked for one and after
// they measured again, when the older picture shows a photo that is no longer
// the latest.
func (s *Services) Portrait(ctx context.Context, p *Principal) (*model.TryOnRender, error) {
	var row *repository.TryOnRenderRow
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		person, err := s.portraitSource(ctx, tx, p)
		var apiErr *Error
		if errors.As(err, &apiErr) {
			return nil
		}
		if err != nil {
			return err
		}
		row, err = repository.GetTryOnRender(ctx, tx, p.AccountID, "", portraitVariantHash(person))
		return err
	})
	if err != nil {
		return nil, err
	}
	return s.renderView(ctx, row), nil
}

// DeletePortrait is DELETE /me/measure/portrait: the caller's portraits, rows and files.
func (s *Services) DeletePortrait(ctx context.Context, p *Principal) error {
	var keys []string
	if err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		keys, err = repository.DeleteTryOnRenders(ctx, tx, p.AccountID, "", "portrait", false)
		return err
	}); err != nil {
		return err
	}
	s.dropRenderFiles(ctx, keys)
	return nil
}
