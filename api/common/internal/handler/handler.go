package handler

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"strings"

	"github.com/cuesoftinc/apparule/api/common/internal/capability"
	"github.com/cuesoftinc/apparule/api/common/internal/middleware"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/readcache"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/shipping"
)

type Handlers struct {
	S *service.Services
	// RealtimeGuard guards POST /internal/realtime/audience with api/realtime's
	// own account; nil leaves the route off.
	RealtimeGuard func(http.Handler) http.Handler
}

func principal(r *http.Request) *service.Principal { return middleware.PrincipalFrom(r.Context()) }

// ── Accounts ────────────────────────────────────────────────────────────

func (h *Handlers) Me(w http.ResponseWriter, r *http.Request) {
	a, err := h.S.Me(r.Context(), principal(r))
	h.respond(w, r, http.StatusOK, a, err)
}

func (h *Handlers) UpdateMe(w http.ResponseWriter, r *http.Request) {
	var raw map[string]json.RawMessage
	if !decode(w, r, &raw) {
		return
	}
	var in service.MePatch
	for k, v := range raw {
		var err error
		switch k {
		case "username":
			err = json.Unmarshal(v, &in.Username)
		case "display_name":
			err = json.Unmarshal(v, &in.DisplayName)
		case "bio":
			err = json.Unmarshal(v, &in.Bio)
		case "profile_location":
			if string(v) == "null" {
				in.ClearLocation = true
			} else {
				err = json.Unmarshal(v, &in.ProfileLocation)
			}
		case "notification_prefs":
			err = json.Unmarshal(v, &in.NotificationPrefs)
		case "privacy_prefs":
			err = json.Unmarshal(v, &in.PrivacyPrefs)
		case "measurement_template":
			in.TemplateSet = true
			err = json.Unmarshal(v, &in.MeasurementTemplate)
		case "measurement_unit":
			err = json.Unmarshal(v, &in.MeasurementUnit)
		case "body_choice":
			err = json.Unmarshal(v, &in.BodyChoice)
		case "body_step_skipped":
			err = json.Unmarshal(v, &in.BodyStepSkipped)
		case "avatar_media_id":
			in.AvatarSet = true
			err = json.Unmarshal(v, &in.AvatarMediaID)
		}
		if err != nil {
			writeError(w, http.StatusUnprocessableEntity, "validation_failed", "Invalid "+k, nil)
			return
		}
	}
	a, err := h.S.UpdateMe(r.Context(), principal(r), in)
	h.respond(w, r, http.StatusOK, a, err)
}

// SetLanguage is PATCH /me/language {language}: the interface language server text is written in.
func (h *Handlers) SetLanguage(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Language string `json:"language"`
	}
	if !decode(w, r, &in) {
		return
	}
	a, err := h.S.SetLanguage(r.Context(), principal(r), in.Language)
	h.respond(w, r, http.StatusOK, a, err)
}

func (h *Handlers) Consent(w http.ResponseWriter, r *http.Request) {
	c, err := h.S.Consent(r.Context(), principal(r))
	h.respond(w, r, http.StatusOK, c, err)
}

func (h *Handlers) RecordConsent(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Document, Version string
		// Granted is true when left out; false withdraws model_training.
		Granted *bool
	}
	if !decode(w, r, &in) {
		return
	}
	c, err := h.S.RecordConsentDecision(r.Context(), principal(r), in.Document, in.Version, in.Granted == nil || *in.Granted)
	h.respond(w, r, http.StatusCreated, c, err)
}

func (h *Handlers) ExportData(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.ExportData(r.Context(), principal(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) RequestDeletion(w http.ResponseWriter, r *http.Request) {
	a, err := h.S.DeleteAccount(r.Context(), principal(r))
	h.respond(w, r, http.StatusOK, a, err)
}

func (h *Handlers) SetDevice(w http.ResponseWriter, r *http.Request) {
	var in struct{ Token, Platform string }
	if !decode(w, r, &in) {
		return
	}
	noContent(w, r, h.S.SetDevice(r.Context(), principal(r), in.Token, in.Platform))
}

// RemoveDevice is DELETE /me/devices {token}: the push token travels in the
// body, never the path, so no request log records it.
func (h *Handlers) RemoveDevice(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Token string `json:"token"`
	}
	if !decode(w, r, &in) {
		return
	}
	noContent(w, r, h.S.RemoveDevice(r.Context(), principal(r), in.Token))
}

func (h *Handlers) EnableDesigner(w http.ResponseWriter, r *http.Request) {
	var in struct {
		DisplayName string `json:"display_name"`
		Bio         string `json:"bio"`
	}
	if !decode(w, r, &in) {
		return
	}
	d, err := h.S.EnableDesigner(r.Context(), principal(r), in.DisplayName, in.Bio)
	h.respond(w, r, http.StatusCreated, d, err)
}

func (h *Handlers) RequestInstance(w http.ResponseWriter, r *http.Request) {
	var in struct{ Notes string }
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.RequestInstance(r.Context(), principal(r), in.Notes)
	h.respond(w, r, http.StatusCreated, out, err)
}

func (h *Handlers) InstanceRequests(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.InstanceRequests(r.Context(), principal(r))
	if out == nil {
		out = []model.InstanceRequest{}
	}
	h.respond(w, r, http.StatusOK, map[string]any{"items": out, "next_cursor": nil}, err)
}

// ── The vault ───────────────────────────────────────────────────────────

func (h *Handlers) Sessions(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.Sessions(r.Context(), principal(r), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

// OrderMeasurements is GET /me/order-measurements: the values an order placed now would send, and the measures with none.
func (h *Handlers) OrderMeasurements(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.OrderMeasurements(r.Context(), principal(r))
	h.respond(w, r, http.StatusOK, out, err)
}

// CreateSession is POST /me/sessions: tape values (method manual, with an
// optional height and weight) are stored at once; a capture (input_height_cm) is created awaiting its
// photos, which go to api/uploads with the returned ticket (§6.1).
func (h *Handlers) CreateSession(w http.ResponseWriter, r *http.Request) {
	if strings.HasPrefix(r.Header.Get("Content-Type"), "multipart/") {
		writeError(w, http.StatusUnprocessableEntity, "validation_failed",
			"Create the session with JSON, then upload the photos to /api/v1/uploads with its ticket", nil)
		return
	}
	var in struct {
		Method        string                `json:"method"`
		InputHeightCM *float64              `json:"input_height_cm"`
		InputWeightKG *float64              `json:"input_weight_kg"`
		Measurements  []service.ManualInput `json:"measurements"`
	}
	if !decode(w, r, &in) {
		return
	}
	key := r.Header.Get("Idempotency-Key")
	if in.Method == "manual" || (in.InputHeightCM == nil && len(in.Measurements) > 0) {
		s, err := h.S.CreateManualSession(r.Context(), principal(r), in.Measurements, in.InputHeightCM, in.InputWeightKG, key)
		h.respond(w, r, http.StatusCreated, s, err)
		return
	}
	if in.InputHeightCM == nil {
		writeError(w, http.StatusUnprocessableEntity, "validation_failed", "input_height_cm (capture) or measurements (manual) is required", nil)
		return
	}
	s, err := h.S.CreateCapture(r.Context(), principal(r), *in.InputHeightCM, in.InputWeightKG, key)
	h.respond(w, r, http.StatusCreated, s, err)
}

func (h *Handlers) Session(w http.ResponseWriter, r *http.Request) {
	s, err := h.S.Session(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, s, err)
}

func (h *Handlers) DeleteSession(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.DeleteSession(r.Context(), principal(r), r.PathValue("id")))
}

func (h *Handlers) SaveSession(w http.ResponseWriter, r *http.Request) {
	s, err := h.S.SaveSession(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, s, err)
}

func (h *Handlers) RetakeTicket(w http.ResponseWriter, r *http.Request) {
	s, err := h.S.RetakeTicket(r.Context(), principal(r), r.PathValue("id"), r.PathValue("pose"))
	h.respond(w, r, http.StatusCreated, s, err)
}

func (h *Handlers) Corrections(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Measurements []service.ManualInput `json:"measurements"`
	}
	if !decode(w, r, &in) {
		return
	}
	s, err := h.S.AppendCorrections(r.Context(), principal(r), r.PathValue("id"), in.Measurements)
	h.respond(w, r, http.StatusOK, s, err)
}

func (h *Handlers) ExportSession(w http.ResponseWriter, r *http.Request) {
	var in struct{ Format, Unit string }
	if !decode(w, r, &in) {
		return
	}
	if in.Format == "" {
		in.Format = "csv"
	}
	out, err := h.S.ExportSession(r.Context(), principal(r), r.PathValue("id"), in.Format, in.Unit)
	h.respond(w, r, http.StatusCreated, out, err)
}

// ── Social ──────────────────────────────────────────────────────────────

func (h *Handlers) Feed(w http.ResponseWriter, r *http.Request) {
	pg := paging(r)
	q := r.URL.Query()
	ctx, note := readcache.WithNote(r.Context())
	out, err := h.S.Feed(ctx, principal(r), q.Get("tab"), q.Get("cursor"), pg.Limit)
	if state := note.State(); state != "" {
		w.Header().Set("X-Read-Cache", state)
	}
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) Explore(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	f := service.ExploreFilter(q.Get("q"), q.Get("tags"), q.Get("price_band"), q.Get("max_turnaround_days"), q.Get("near_me"))
	category, ok := service.ParseCategory(q.Get("category"))
	if !ok {
		writeError(w, http.StatusUnprocessableEntity, "validation_failed", "category must be women, men, ankara, aso_oke or lagos", nil)
		return
	}
	f.Category = category
	out, err := h.S.Explore(r.Context(), principal(r), f, q.Get("cursor"), paging(r).Limit)
	h.respond(w, r, http.StatusOK, out, err)
}

// anonymousSource is the caller's address bucket for the reads open without
// signing in.
func (h *Handlers) anonymousSource(r *http.Request) string {
	a := h.S.Config.Auth
	return callerSource(a.ClientAddressSecret, a.TrustedProxyHops, r)
}

// Post serves the share permalink's post: signing in is optional, and a reader
// who has not gets only what anyone may read.
func (h *Handlers) Post(w http.ResponseWriter, r *http.Request) {
	if principal(r) == nil {
		w.Header().Set("Cache-Control", "no-store")
		p, err := h.S.PublicPostOrReel(r.Context(), h.anonymousSource(r), r.PathValue("id"))
		h.respond(w, r, http.StatusOK, p, err)
		return
	}
	p, err := h.S.PostOrReel(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, p, err)
}

func (h *Handlers) CreatePost(w http.ResponseWriter, r *http.Request) {
	var in service.PostInput
	if !decode(w, r, &in) {
		return
	}
	if in.Kind == "reel" {
		reel, err := h.S.CreateReel(r.Context(), principal(r), in)
		h.respond(w, r, http.StatusAccepted, reel, err)
		return
	}
	if in.Kind != "" && in.Kind != "image" {
		writeError(w, http.StatusUnprocessableEntity, "validation_failed", "kind must be image or reel", nil)
		return
	}
	p, err := h.S.CreatePost(r.Context(), principal(r), in)
	h.respond(w, r, http.StatusCreated, p, err)
}

// TagSuggestions is POST /posts/tag-suggestions: the composer's suggested category and tags.
func (h *Handlers) TagSuggestions(w http.ResponseWriter, r *http.Request) {
	var in service.TagSuggestionInput
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.TagSuggestions(r.Context(), principal(r), in)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) UpdatePost(w http.ResponseWriter, r *http.Request) {
	var in service.PostPatch
	if !decode(w, r, &in) {
		return
	}
	p, err := h.S.UpdatePost(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusOK, p, err)
}

func (h *Handlers) DeletePost(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.DeletePost(r.Context(), principal(r), r.PathValue("id")))
}

func (h *Handlers) Like(on bool) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		noContent(w, r, h.S.SetLike(r.Context(), principal(r), r.PathValue("id"), on))
	}
}

func (h *Handlers) NotInterested(on bool) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		noContent(w, r, h.S.SetNotInterested(r.Context(), principal(r), r.PathValue("id"), on))
	}
}

func (h *Handlers) Save(on bool) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		noContent(w, r, h.S.SetSave(r.Context(), principal(r), r.PathValue("id"), on))
	}
}

func (h *Handlers) Comments(w http.ResponseWriter, r *http.Request) {
	if principal(r) == nil {
		w.Header().Set("Cache-Control", "no-store")
		out, err := h.S.PublicComments(r.Context(), h.anonymousSource(r), r.PathValue("id"), paging(r))
		h.respond(w, r, http.StatusOK, out, err)
		return
	}
	out, err := h.S.Comments(r.Context(), principal(r), r.PathValue("id"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) AddComment(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Body     string
		ParentID *string `json:"parent_id"`
	}
	if !decode(w, r, &in) {
		return
	}
	c, err := h.S.AddCommentKeyed(r.Context(), principal(r), r.PathValue("id"), in.Body, in.ParentID, idempotencyKey(r))
	h.respond(w, r, http.StatusCreated, c, err)
}

func (h *Handlers) CommentLike(on bool) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		c, err := h.S.SetCommentLike(r.Context(), principal(r), r.PathValue("id"), on)
		h.respond(w, r, http.StatusOK, c, err)
	}
}

func (h *Handlers) DeleteComment(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.DeleteComment(r.Context(), principal(r), r.PathValue("id")))
}

func (h *Handlers) Share(w http.ResponseWriter, r *http.Request) {
	n, err := h.S.AddShare(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, map[string]int{"share_count": n}, err)
}

func (h *Handlers) Follow(on bool) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		noContent(w, r, h.S.SetFollow(r.Context(), principal(r), r.PathValue("designer"), on))
	}
}

func (h *Handlers) Block(on bool) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		var from *service.BlockSource
		if on {
			var in service.BlockSource
			// The body is optional: a block without one names no source.
			if decodeQuiet(r, &in) {
				from = &in
			}
		}
		noContent(w, r, h.S.SetBlockFrom(r.Context(), principal(r), r.PathValue("account"), on, from))
	}
}

// Profile serves a profile: signing in is optional, and a reader who has not
// gets only what anyone may read.
func (h *Handlers) Profile(w http.ResponseWriter, r *http.Request) {
	if principal(r) == nil {
		w.Header().Set("Cache-Control", "no-store")
		p, err := h.S.PublicProfile(r.Context(), h.anonymousSource(r), r.PathValue("username"))
		h.respond(w, r, http.StatusOK, p, err)
		return
	}
	p, err := h.S.Profile(r.Context(), principal(r), r.PathValue("username"))
	h.respond(w, r, http.StatusOK, p, err)
}

// PublicIndex serves the addresses a crawler may list (the website's sitemap); it answers the same to everyone.
func (h *Handlers) PublicIndex(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.PublicIndex(r.Context(), h.anonymousSource(r))
	h.respond(w, r, http.StatusOK, out, err)
}

// ProfilePosts serves a profile's looks, with the same optional sign-in as Profile.
func (h *Handlers) ProfilePosts(w http.ResponseWriter, r *http.Request) {
	if principal(r) == nil {
		w.Header().Set("Cache-Control", "no-store")
		out, err := h.S.PublicProfilePosts(r.Context(), h.anonymousSource(r), r.PathValue("username"), paging(r))
		h.respond(w, r, http.StatusOK, out, err)
		return
	}
	out, err := h.S.ProfilePosts(r.Context(), principal(r), r.PathValue("username"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) Followers(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.Followers(r.Context(), principal(r), r.PathValue("username"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) Following(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.Following(r.Context(), principal(r), r.PathValue("username"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) Saved(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.SavedPosts(r.Context(), principal(r), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) SuggestedDesigners(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.SuggestedDesigners(r.Context(), principal(r), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) SearchDesigners(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.SearchDesigners(r.Context(), principal(r), r.URL.Query().Get("q"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

// ── Media (create-then-upload) ──────────────────────────────────────────

func (h *Handlers) StartPostMedia(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Kind  string `json:"kind"`
		Count int    `json:"count"`
	}
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.StartMedia(r.Context(), principal(r), in.Kind, in.Count)
	h.respond(w, r, http.StatusCreated, out, err)
}

// WarmUploadGate starts the upload gate ahead of an upload (it scales to zero); the apps call it without waiting.
func (h *Handlers) WarmUploadGate(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.WarmUploadGate(r.Context(), principal(r))
	h.respond(w, r, http.StatusAccepted, out, err)
}

func (h *Handlers) MediaBatch(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.MediaBatch(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) AskForReview(w http.ResponseWriter, r *http.Request) {
	var in struct {
		AppealToken string `json:"appeal_token"`
	}
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.AskForReview(r.Context(), principal(r), in.AppealToken)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) StartAttachment(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Count int `json:"count"`
	}
	if r.ContentLength != 0 && !decode(w, r, &in) {
		return
	}
	out, err := h.S.StartAttachment(r.Context(), principal(r), r.PathValue("id"), in.Count)
	h.respond(w, r, http.StatusCreated, out, err)
}

// ── Orders ──────────────────────────────────────────────────────────────

func (h *Handlers) Orders(w http.ResponseWriter, r *http.Request) {
	role := "customer"
	if r.URL.Query().Get("role") == "designer" {
		role = "designer"
	}
	out, err := h.S.Orders(r.Context(), principal(r), role, paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) Order(w http.ResponseWriter, r *http.Request) {
	o, err := h.S.Order(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, o, err)
}

func (h *Handlers) CreateRequest(w http.ResponseWriter, r *http.Request) {
	var in service.RequestInput
	if !decode(w, r, &in) {
		return
	}
	p := principal(r)
	o, err := service.Idempotent(r.Context(), h.S, p, "POST /posts/"+r.PathValue("id")+"/requests", r.Header.Get("Idempotency-Key"), in,
		func() (*model.Order, error) { return h.S.CreateRequest(r.Context(), p, r.PathValue("id"), in) })
	h.respond(w, r, http.StatusCreated, o, err)
}

func (h *Handlers) Cancel(w http.ResponseWriter, r *http.Request) {
	o, err := h.S.Cancel(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, o, err)
}

func (h *Handlers) Quote(w http.ResponseWriter, r *http.Request) {
	var in struct {
		QuoteCents int64  `json:"quote_cents"`
		DueAt      string `json:"due_at"`
		// Currency is optional: an order is quoted in its own currency, so a
		// different one is refused rather than ignored.
		Currency string `json:"currency"`
	}
	if !decodeStrict(w, r, &in) {
		return
	}
	if in.QuoteCents == 0 || in.DueAt == "" {
		writeError(w, http.StatusUnprocessableEntity, "validation_failed", "quote_cents and due_at are required", nil)
		return
	}
	o, err := h.S.Quote(r.Context(), principal(r), r.PathValue("id"), in.QuoteCents, in.DueAt, in.Currency)
	h.respond(w, r, http.StatusOK, o, err)
}

func (h *Handlers) Decline(w http.ResponseWriter, r *http.Request) {
	var in struct{ Reason string }
	if !decode(w, r, &in) {
		return
	}
	o, err := h.S.Decline(r.Context(), principal(r), r.PathValue("id"), in.Reason)
	h.respond(w, r, http.StatusOK, o, err)
}

func (h *Handlers) SetStatus(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Status   string  `json:"status"`
		Tracking *string `json:"tracking"`
		// Parcel is the piece as weighed at packing, for the label.
		Parcel *shipping.Parcel `json:"parcel"`
	}
	if !decode(w, r, &in) {
		return
	}
	o, err := h.S.SetStatus(r.Context(), principal(r), r.PathValue("id"), in.Status, in.Tracking, in.Parcel)
	h.respond(w, r, http.StatusOK, o, err)
}

func (h *Handlers) Pay(w http.ResponseWriter, r *http.Request) {
	p := principal(r)
	o, err := service.Idempotent(r.Context(), h.S, p, "POST /requests/"+r.PathValue("id")+"/pay", r.Header.Get("Idempotency-Key"), struct{}{},
		func() (*model.Order, error) { return h.S.Pay(r.Context(), p, r.PathValue("id")) })
	h.respond(w, r, http.StatusOK, o, err)
}

func (h *Handlers) VerifyPayment(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Reference string `json:"reference"`
		// Cancelled says the customer came back from the hosted page without paying.
		Cancelled bool `json:"cancelled"`
	}
	if !decodeStrict(w, r, &in) {
		return
	}
	status, err := h.S.VerifyPayment(r.Context(), principal(r), r.PathValue("id"), in.Reference, in.Cancelled)
	h.respond(w, r, http.StatusOK, map[string]string{"status": status}, err)
}

func (h *Handlers) ConfirmDelivery(w http.ResponseWriter, r *http.Request) {
	o, err := h.S.ConfirmDelivery(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, o, err)
}

func (h *Handlers) Dispute(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Reason string  `json:"reason"`
		Detail *string `json:"detail"`
	}
	if !decodeStrict(w, r, &in) {
		return
	}
	o, err := h.S.Dispute(r.Context(), principal(r), r.PathValue("id"), in.Reason, in.Detail)
	h.respond(w, r, http.StatusOK, o, err)
}

func (h *Handlers) Disputes(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.Disputes(r.Context(), principal(r), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) PausedDesigners(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.PausedDesigners(r.Context(), principal(r), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) ClearDesignerPause(w http.ResponseWriter, r *http.Request) {
	err := h.S.ClearDesignerPause(r.Context(), principal(r), r.PathValue("username"))
	h.respond(w, r, http.StatusOK, map[string]bool{"ok": true}, err)
}

func (h *Handlers) ResolveDispute(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Outcome     string `json:"outcome"`
		RefundCents int64  `json:"refund_cents"`
	}
	if !decodeStrict(w, r, &in) {
		return
	}
	o, err := h.S.ResolveDisputeWith(r.Context(), principal(r), r.PathValue("id"), in.Outcome, in.RefundCents)
	h.respond(w, r, http.StatusOK, o, err)
}

func (h *Handlers) Messages(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.Messages(r.Context(), principal(r), r.PathValue("id"), paging(r), r.URL.Query().Get("order") == "desc")
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) AddMessage(w http.ResponseWriter, r *http.Request) {
	var in service.ThreadInput
	if !decode(w, r, &in) {
		return
	}
	m, err := h.S.AddMessage(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusCreated, m, err)
}

// ── Designer money ──────────────────────────────────────────────────────

func (h *Handlers) Earnings(w http.ResponseWriter, r *http.Request) {
	e, err := h.S.Earnings(r.Context(), principal(r))
	h.respond(w, r, http.StatusOK, e, err)
}

func (h *Handlers) PayoutAccount(w http.ResponseWriter, r *http.Request) {
	a, err := h.S.PayoutAccount(r.Context(), principal(r))
	h.respond(w, r, http.StatusOK, a, err)
}

// StartConnectOnboarding is POST /designer/payout-account/connect: a one-time
// Stripe onboarding link for the designer's Connect account. The body is
// optional: return_url and refresh_url, pages of the web app.
func (h *Handlers) StartConnectOnboarding(w http.ResponseWriter, r *http.Request) {
	var in struct {
		ReturnURL  string `json:"return_url"`
		RefreshURL string `json:"refresh_url"`
	}
	body, _ := io.ReadAll(http.MaxBytesReader(w, r.Body, 1<<16))
	if len(bytes.TrimSpace(body)) > 0 {
		if err := json.Unmarshal(body, &in); err != nil {
			writeError(w, http.StatusBadRequest, "invalid_body", "Invalid body", nil)
			return
		}
	}
	out, err := h.S.StartConnectOnboarding(r.Context(), principal(r), in.ReturnURL, in.RefreshURL)
	h.respond(w, r, http.StatusOK, out, err)
}

// ConnectDashboard is POST /designer/payout-account/connect/dashboard: a
// one-time link into the designer's Stripe Express dashboard.
func (h *Handlers) ConnectDashboard(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.ConnectDashboardLink(r.Context(), principal(r))
	h.respond(w, r, http.StatusOK, out, err)
}

// SubmitPayoutAccount backs both B8 calls (resolve, attach): verification is
// asynchronous through commerce, so the answer is 202 with kyc_state
// pending, and GET /designer/payout-account shows the result.
func (h *Handlers) SubmitPayoutAccount(w http.ResponseWriter, r *http.Request) {
	var in struct {
		BankCode      string `json:"bank_code"`
		AccountNumber string `json:"account_number"`
	}
	if !decodeStrict(w, r, &in) {
		return
	}
	if in.BankCode == "" || in.AccountNumber == "" {
		writeError(w, http.StatusUnprocessableEntity, "validation_failed", "bank_code and account_number are required", nil)
		return
	}
	a, err := h.S.SubmitPayoutAccount(r.Context(), principal(r), in.BankCode, in.AccountNumber)
	h.respond(w, r, http.StatusAccepted, a, err)
}

// ── Notifications ───────────────────────────────────────────────────────

// Notifications is GET /api/v1/notifications; a store build's
// X-Apparule-Store reads the list without a prompt to pay for promotion.
func (h *Handlers) Notifications(w http.ResponseWriter, r *http.Request) {
	w.Header().Add("Vary", capability.StoreHeader)
	w.Header().Add("Vary", capability.HandlesHeader)
	out, err := h.S.Notifications(r.Context(), principal(r), paging(r), r.Header.Get(capability.StoreHeader), r.Header.Get(capability.HandlesHeader))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) MarkRead(w http.ResponseWriter, r *http.Request) {
	var in struct {
		IDs []string `json:"ids"`
	}
	body, _ := io.ReadAll(http.MaxBytesReader(w, r.Body, 1<<20))
	if len(body) > 0 {
		_ = json.Unmarshal(body, &in)
	}
	noContent(w, r, h.S.MarkNotificationsRead(r.Context(), principal(r), in.IDs))
}

// DismissNotification is DELETE /api/v1/notifications/{id}: own rows only, 204
// whether or not the row is still there.
func (h *Handlers) DismissNotification(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.DismissNotification(r.Context(), principal(r), r.PathValue("id")))
}

// ── Trust and safety ────────────────────────────────────────────────────

func (h *Handlers) FileReport(w http.ResponseWriter, r *http.Request) {
	var in struct {
		SubjectKind string  `json:"subject_kind"`
		SubjectID   string  `json:"subject_id"`
		Reason      string  `json:"reason"`
		Detail      *string `json:"detail"`
	}
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.FileReport(r.Context(), principal(r), in.SubjectKind, in.SubjectID, in.Reason, in.Detail)
	h.respond(w, r, http.StatusCreated, out, err)
}

func (h *Handlers) ModerationQueue(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.ModerationQueueOf(r.Context(), principal(r), r.URL.Query().Get("subject_kind"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) ActOnReport(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Action     string   `json:"action"`
		Days       int      `json:"days"`
		Account    string   `json:"account"`
		MessageIDs []string `json:"message_ids"`
	}
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.ActOnReportWith(r.Context(), principal(r), r.PathValue("id"),
		service.StaffAction{Action: in.Action, Days: in.Days, Account: in.Account, MessageIDs: in.MessageIDs})
	h.respond(w, r, http.StatusOK, out, err)
}

// ── Paystack webhooks (S-12) ────────────────────────────────────────────

// PaymentsWebhook answers 200 once the event is stored; Paystack retries
// anything else.
func (h *Handlers) PaymentsWebhook(w http.ResponseWriter, r *http.Request) {
	body, err := io.ReadAll(http.MaxBytesReader(w, r.Body, 1<<20))
	if err != nil {
		writeError(w, http.StatusBadRequest, "invalid_body", "Body too large", nil)
		return
	}
	if sig := r.Header.Get("Stripe-Signature"); sig != "" {
		err = h.S.ReceiveStripeWebhook(r.Context(), body, sig)
	} else {
		err = h.S.ReceivePaystackWebhook(r.Context(), body, r.Header.Get("Paystack-Signature"), r.Header.Get("X-Paystack-Signature"))
	}
	if errors.Is(err, service.ErrBadSignature) {
		slog.Warn("webhook rejected", "step", "webhook", "reason", "signature")
		writeError(w, http.StatusUnauthorized, "invalid_signature", "Signature mismatch", nil)
		return
	}
	if err != nil {
		fail(w, r, err)
		return
	}
	w.WriteHeader(http.StatusOK)
}
