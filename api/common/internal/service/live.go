package service

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"net/url"
	"regexp"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/capability"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// Live limits (D73).
const (
	liveMaxSeconds      = 4 * 3600 // LIVE_MAX_SECONDS
	liveIdleSeconds     = 300      // LIVE_IDLE_END_SECONDS
	liveFrameSeconds    = 10       // LIVE_FRAME_SECONDS
	liveChannelLead     = 30 * time.Minute
	liveScheduleHorizon = time.Hour
	liveMaxAhead        = 30 * 24 * time.Hour
	liveCreatesPerDay   = 10
	liveCommentsPerMin  = 20
	liveCommentLimit    = 200
	liveListCap         = 50
	liveFollowerPush    = 5000
	liveCommentKeep     = 7 * 24 * time.Hour
)

func validUUID(id string) bool {
	_, err := uuid.Parse(id)
	return err == nil && len(id) == 36
}

// forbiddenReason is the 403 of a D65 or D72 rule (api.md §2.5).
func forbiddenReason(reason, message string, extra map[string]any) *Error {
	d := map[string]any{"reason": reason}
	for k, v := range extra {
		d[k] = v
	}
	return &Error{Status: http.StatusForbidden, Code: "forbidden", Message: message, Details: d}
}

func liveEnded() *Error { return newErr(http.StatusGone, "live_ended", "This live has ended") }

func streamNotReady(message string) *Error {
	return conflict("stream_not_ready", message)
}

func ingestAAD(id string) []byte { return []byte("live:" + id) }

// ── Reading a stream ────────────────────────────────────────────────────

// liveFor loads a stream and applies who may know it exists: a blocked pair, a
// suspended host and a stream still preparing are not found for anyone but the
// host and staff.
func (s *Services) liveFor(ctx context.Context, tx pgx.Tx, p *Principal, id string) (row *repository.LiveRow, host bool, err error) {
	if !validUUID(id) {
		return nil, false, repository.ErrNotFound
	}
	row, err = repository.LiveByID(ctx, tx, p.AccountID, id, false)
	if err != nil {
		return nil, false, err
	}
	host = row.HostAccountID == p.AccountID
	if host || p.IsStaff {
		return row, host, nil
	}
	if row.HostSuspended || row.Status == "preparing" {
		return nil, false, repository.ErrNotFound
	}
	if err := hidden(repository.Blocked(ctx, tx, p.AccountID, row.HostAccountID)); err != nil {
		return nil, false, err
	}
	return row, false, nil
}

// liveHost is liveFor for a route only the host may use; anyone else gets not_found.
func (s *Services) liveHost(ctx context.Context, tx pgx.Tx, p *Principal, id string, lock bool) (*repository.LiveRow, error) {
	if !validUUID(id) {
		return nil, repository.ErrNotFound
	}
	row, err := repository.LiveByID(ctx, tx, p.AccountID, id, lock)
	if err != nil {
		return nil, err
	}
	if row.HostAccountID != p.AccountID {
		return nil, repository.ErrNotFound
	}
	return row, nil
}

// manifestURL signs a stored object key; a stored URL (a MediaMTX path or a CDN prefix) is used as is.
func (s *Services) manifestURL(ctx context.Context, manifest string) string {
	if strings.HasPrefix(manifest, "http://") || strings.HasPrefix(manifest, "https://") {
		return manifest
	}
	if u, ok := s.hlsURL(manifest); ok {
		return u
	}
	return s.mediaURL(ctx)(manifest)
}

// liveOut turns rows into the response after the transaction closed: it
// signs the cover and reads the viewer count. The playback manifest goes only
// to the host and to staff; a viewer is handed it by POST /live/{id}/join.
func (s *Services) liveOut(ctx context.Context, p *Principal, rows ...*repository.LiveRow) []model.LiveStream {
	out := make([]model.LiveStream, len(rows))
	for i, r := range rows {
		l := r.LiveStream
		l.CoverURL = s.thumb(ctx, l.CoverKey)
		l.Playback = nil
		if r.Status == "live" {
			if n, err := s.presence().Count(ctx, r.ID); err == nil {
				l.Viewers = n
			}
			if totals, err := s.presence().Reactions(ctx, r.ID); err == nil && len(totals) > 0 {
				l.Reactions = totals
			}
			if r.HostAccountID == p.AccountID || p.IsStaff {
				l.Playback = s.playbackOf(ctx, r)
			}
		}
		out[i] = l
	}
	s.decorateScale(ctx, p, out)
	return out
}

// playbackOf signs the manifest of a stream that is live and has one.
func (s *Services) playbackOf(ctx context.Context, r *repository.LiveRow) *model.LivePlayback {
	if r.Status != "live" || r.Manifest == nil || *r.Manifest == "" {
		return nil
	}
	manifest := s.manifestURL(ctx, *r.Manifest)
	return &model.LivePlayback{ManifestURL: s.signedLiveManifest(manifest), Unavailable: testStreamURL(manifest)}
}

// testStreamURL is whether the manifest sits on a host under the reserved .example name, which only the fake
// provider's test streams use and which no player can reach.
func testStreamURL(manifest string) bool {
	u, err := url.Parse(manifest)
	if err != nil {
		return false
	}
	return strings.HasSuffix(strings.TrimSuffix(strings.ToLower(u.Hostname()), "."), ".example")
}

// liveTokenTTL outlives the longest show (the 4 hour cap) so a viewer who joined late keeps playing.
const liveTokenTTL = 5 * time.Hour

// signedLiveManifest gives a viewer's manifest a playback token where Cloudflare signed playback is set up.
func (s *Services) signedLiveManifest(manifest string) string {
	if s.LiveSigner == nil {
		return manifest
	}
	return s.LiveSigner.SignManifest(manifest, s.Now(), liveTokenTTL)
}

func (s *Services) liveOne(ctx context.Context, p *Principal, r *repository.LiveRow) *model.LiveStream {
	out := s.liveOut(ctx, p, r)
	return &out[0]
}

// Live is GET /live/{id}: a joiner of an ended or cut stream gets 410; the host reads the summary instead.
func (s *Services) Live(ctx context.Context, p *Principal, id string) (*model.LiveStream, error) {
	var row *repository.LiveRow
	var host bool
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		row, host, err = s.liveFor(ctx, tx, p, id)
		return err
	})
	if err != nil {
		return nil, err
	}
	if (row.Status == "ended" || row.Status == "cut") && !host && !p.IsStaff {
		return nil, liveEnded()
	}
	_ = s.presence().Touch(ctx, row.ID, p.AccountID)
	return s.liveOne(ctx, p, row), nil
}

// LiveList is GET /live. The first page carries the streams live now (followed
// hosts first) and the upcoming ones; the cursor pages the replays.
func (s *Services) LiveList(ctx context.Context, p *Principal, pg Paging) (*model.LiveList, error) {
	var now, upcoming []*repository.LiveRow
	var replays []model.ReplayReel
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		if pg.Offset == 0 {
			rows, err := repository.LiveNow(ctx, tx, p.AccountID, liveListCap)
			if err != nil {
				return err
			}
			for i := range rows {
				now = append(now, &rows[i])
			}
			up, err := repository.LiveUpcoming(ctx, tx, p.AccountID, s.Now(), liveListCap)
			if err != nil {
				return err
			}
			for i := range up {
				upcoming = append(upcoming, &up[i])
			}
		}
		var err error
		replays, err = repository.LiveReplays(ctx, tx, p.AccountID, pg.Offset, pg.Limit+1)
		return err
	})
	if err != nil {
		return nil, err
	}
	out := &model.LiveList{Now: s.liveOut(ctx, p, now...), Upcoming: s.liveOut(ctx, p, upcoming...), Replays: []model.ReplayReel{}}
	for i := range upcoming { // an upcoming stream has no playback or viewers
		out.Upcoming[i].Viewers = 0
	}
	pageOf := page(replays, pg)
	out.Replays, out.NextCursor = pageOf.Items, pageOf.NextCursor
	for i := range out.Replays {
		s.replayOut(ctx, &out.Replays[i])
	}
	return out, nil
}

// replayOut signs a replay's poster and manifest.
func (s *Services) replayOut(ctx context.Context, r *model.ReplayReel) {
	r.Playback.PosterURL = s.thumb(ctx, r.Playback.PosterKey)
	if r.Playback.State == "ready" && r.Playback.HLSPrefix != nil && *r.Playback.HLSPrefix != "" {
		u := s.manifestURL(ctx, *r.Playback.HLSPrefix)
		r.Playback.ManifestURL = &u
	}
}

// ── Creating and running a stream ───────────────────────────────────────

type LiveInput struct {
	Title        string     `json:"title"`
	EventID      *string    `json:"event_id"`
	ScheduledAt  *time.Time `json:"scheduled_at"`
	CoverMediaID *string    `json:"cover_media_id"`
	LookPostID   *string    `json:"look_post_id"`
	// AllowComments is true unless the host sends false.
	AllowComments *bool `json:"allow_comments"`
}

type liveRequest struct {
	StreamID     string `json:"stream_id"`
	Action       string `json:"action"`
	HostID       string `json:"host_id,omitempty"`
	MaxSeconds   int    `json:"max_seconds,omitempty"`
	IdleEndSecs  int    `json:"idle_end_seconds,omitempty"`
	FrameSeconds int    `json:"frame_seconds,omitempty"`
	Reason       string `json:"reason,omitempty"`
}

// hostKey is the id the provider knows the host by: the designer, or the organiser's account.
func hostKey(row *repository.LiveRow) string {
	if row.HostDesignerID != "" {
		return row.HostDesignerID
	}
	return row.HostAccountID
}

// askProvider queues a live.requested for api/media in the caller's transaction.
func askProvider(ctx context.Context, tx pgx.Tx, row *repository.LiveRow, action, reason, requestID string) error {
	req := liveRequest{StreamID: row.ID, Action: action, Reason: reason}
	if action == "create" {
		req.HostID, req.MaxSeconds, req.IdleEndSecs, req.FrameSeconds = hostKey(row), liveMaxSeconds, liveIdleSeconds, liveFrameSeconds
	}
	return repository.EnqueueRequest(ctx, tx, kafka.EventLiveRequested, row.ID, requestID, req)
}

func (s *Services) CreateLive(ctx context.Context, p *Principal, key string, in LiveInput) (*model.LiveStream, error) {
	if err := s.require(capability.Live); err != nil {
		return nil, err
	}
	return Idempotent(ctx, s, p, "live.create", key, in, func() (*model.LiveStream, error) { return s.createLive(ctx, p, in) })
}

// checkLiveHost applies D65, D72 and D85: a designer or organiser of 18 and
// over, no live suspension, and fewer than two cuts in 90 days.
func (s *Services) checkLiveHost(ctx context.Context, tx pgx.Tx, p *Principal) error {
	if p.DesignerID == nil && !p.IsOrganiser() {
		return forbiddenReason("host_required", "Live is for designer and organiser accounts", nil)
	}
	if p.IsStaff {
		return nil
	}
	return s.liveHostRefusal(ctx, tx, p.AccountID)
}

// liveHostRefusal reads the account's own facts and refuses a host who is
// suspended, under 18, paused or struck twice; staff host without a band.
// Starting, opening a channel and the reaper ask it as well as creating does.
func (s *Services) liveHostRefusal(ctx context.Context, tx pgx.Tx, accountID string) error {
	f, err := repository.LiveHostFactsOf(ctx, tx, accountID)
	if err != nil {
		return err
	}
	if f.Staff {
		return nil
	}
	switch {
	case f.Suspended:
		return forbiddenReason("suspended", "This account is suspended", nil)
	case f.Deleting:
		return forbiddenReason("account_disabled", "This account is being deleted", nil)
	case f.AgeBand != "18_plus":
		return forbiddenReason("age_band", "Live is for accounts aged 18 and over", nil)
	case f.SuspendedUntil != nil && f.SuspendedUntil.After(s.Now()):
		return forbiddenReason("strike", "Live hosting is paused", map[string]any{"until": f.SuspendedUntil.UTC().Format(time.RFC3339)})
	case f.Strikes90 >= 2:
		return forbiddenReason("strike", "Live hosting is paused until staff review your account", nil)
	}
	return nil
}

func (s *Services) createLive(ctx context.Context, p *Principal, in LiveInput) (*model.LiveStream, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	title := strings.TrimSpace(in.Title)
	if n := utf8.RuneCountInString(title); n < 1 || n > 80 {
		return nil, invalid("Title must be 1-80 characters")
	}
	now := s.Now()
	status := "preparing"
	if in.ScheduledAt != nil {
		if !in.ScheduledAt.After(now) || in.ScheduledAt.After(now.Add(liveMaxAhead)) {
			return nil, invalid("scheduled_at must be within the next 30 days")
		}
		if in.ScheduledAt.After(now.Add(liveScheduleHorizon)) {
			status = "scheduled"
		}
	}
	if in.EventID != nil && !validUUID(*in.EventID) {
		return nil, invalid("event_id must be one of your events")
	}
	if in.CoverMediaID != nil && !validUUID(*in.CoverMediaID) {
		return nil, invalid("cover_media_id must be an image you uploaded")
	}
	if in.LookPostID != nil && !validUUID(*in.LookPostID) {
		return nil, invalid("look_post_id must be one of your looks")
	}
	// Reads that can refuse come before the cover is copied.
	err := s.as(ctx, p, func(tx pgx.Tx) error { return s.checkLiveCreate(ctx, tx, p, in, status) })
	if err != nil {
		return nil, err
	}
	var cover *coverMove
	if in.CoverMediaID != nil {
		if cover, err = s.prepareCover(ctx, p, *in.CoverMediaID, "live_cover"); err != nil {
			return nil, err
		}
	}
	var row *repository.LiveRow
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		if err := s.checkLiveCreate(ctx, tx, p, in, status); err != nil {
			return err
		}
		if cover != nil {
			if err := cover.confirm(ctx, tx); err != nil {
				return err
			}
		}
		if in.LookPostID != nil {
			if p.DesignerID == nil {
				return invalid("look_post_id must be one of your looks")
			}
			if own, err := repository.OwnLook(ctx, tx, *p.DesignerID, *in.LookPostID); err != nil {
				return err
			} else if !own {
				return invalid("look_post_id must be one of your looks")
			}
		}
		nl := repository.NewLive{Title: title, EventID: in.EventID,
			CoverMediaID: in.CoverMediaID, ScheduledAt: in.ScheduledAt, Status: status, LookPostID: in.LookPostID,
			CommentsOff: in.AllowComments != nil && !*in.AllowComments}
		if p.DesignerID != nil {
			nl.HostDesignerID = *p.DesignerID
		} else {
			nl.HostOrganiserID = p.AccountID
		}
		id, err := repository.InsertLive(ctx, tx, nl)
		if errors.Is(err, repository.ErrConflict) {
			return conflict("live_already_active", "You already have a live stream open")
		}
		if err != nil {
			return err
		}
		if row, err = repository.LiveByID(ctx, tx, p.AccountID, id, false); err != nil {
			return err
		}
		if in.EventID != nil {
			if err := repository.EventSetLive(ctx, tx, *in.EventID, id); err != nil {
				return err
			}
		}
		if status == "preparing" {
			return askProvider(ctx, tx, row, "create", "", id+":create")
		}
		return nil
	})
	if err != nil {
		if cover != nil {
			s.dropUnreferenced(ctx, cover.dst)
		}
		return nil, err
	}
	if cover != nil {
		cover.finish(ctx, s)
		row.CoverKey = &cover.dst
	}
	return s.liveOne(ctx, p, row), nil
}

// checkLiveCreate holds the rules of POST /live that read the database.
func (s *Services) checkLiveCreate(ctx context.Context, tx pgx.Tx, p *Principal, in LiveInput, status string) error {
	if err := s.checkLiveHost(ctx, tx, p); err != nil {
		return err
	}
	n, err := repository.CountLiveCreatedSince(ctx, tx, p.AccountID, s.Now().Add(-24*time.Hour))
	if err != nil {
		return err
	}
	if n >= liveCreatesPerDay {
		return rateLimited(time.Hour, "You've started the most live streams for today")
	}
	if status == "preparing" {
		if open, err := repository.LiveOpenFor(ctx, tx, p.AccountID); err == nil {
			e := conflict("live_already_active", "You already have a live stream open")
			e.Details = map[string]any{"stream_id": open}
			return e
		} else if !errors.Is(err, repository.ErrNotFound) {
			return err
		}
	}
	if in.EventID != nil {
		e, err := repository.EventByID(ctx, tx, "", *in.EventID, false)
		if errors.Is(err, repository.ErrNotFound) {
			return invalid("event_id must be one of your events")
		}
		if err != nil {
			return err
		}
		if !ownsEvent(e, p) || e.Status == "cancelled" {
			return invalid("event_id must be one of your events")
		}
		if e.Live != nil && e.Live.Status != "ended" && e.Live.Status != "cut" {
			return invalid("That event already has a live stream")
		}
	}
	return nil
}

// LiveIngest is POST /live/{id}/ingest: the encoder address and key once. A
// nil result means api/media is still opening the channel (202).
func (s *Services) LiveIngest(ctx context.Context, p *Principal, id string) (*model.LiveIngest, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if err := s.require(capability.Live); err != nil {
		return nil, err
	}
	out, opening, err := s.liveIngestOnce(ctx, p, id)
	if err == nil && out == nil && opening && s.SettleLive != nil {
		// The provider's answer waits on the results lane: apply it now and read once more.
		s.SettleLive(ctx)
		out, _, err = s.liveIngestOnce(ctx, p, id)
	}
	return out, err
}

// liveIngestOnce reads the encoder address once; opening is true when the channel is still opening.
func (s *Services) liveIngestOnce(ctx context.Context, p *Principal, id string) (out *model.LiveIngest, opening bool, err error) {
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := s.liveHost(ctx, tx, p, id, true)
		if err != nil {
			return err
		}
		if row.Status != "ended" && row.Status != "cut" {
			if err := s.checkLiveHost(ctx, tx, p); err != nil {
				return err
			}
		}
		switch {
		case row.Status == "ended" || row.Status == "cut":
			return liveEnded()
		case row.Status == "scheduled":
			return streamNotReady("The channel opens 30 minutes before the start")
		case row.IngestSealed != nil:
			plain, err := auth.OpenSessionToken(s.Config.Auth.SessionSecret, row.IngestSealed, ingestAAD(row.ID))
			if err != nil {
				return err
			}
			parts := strings.SplitN(plain, "\n", 4)
			out = &model.LiveIngest{URL: parts[0], StreamKey: parts[1]}
			if len(parts) > 2 {
				out.SRTURL = parts[2]
			}
			if len(parts) > 3 {
				out.WebRTCURL = parts[3]
			}
			return repository.LiveClearIngest(ctx, tx, row.ID)
		case row.StreamKeyHash == nil:
			opening = true // the channel is still opening
			return nil
		default:
			// The key was read: asking again makes a new one and the old one stops working.
			if err := repository.LiveInvalidateKey(ctx, tx, row.ID); err != nil {
				return err
			}
			return askProvider(ctx, tx, row, "rotate_key", "", fmt.Sprintf("%s:rotate:%d", row.ID, s.Now().UnixNano()))
		}
	})
	return out, opening, err
}

// StartLive is POST /live/{id}/start.
func (s *Services) StartLive(ctx context.Context, p *Principal, id string) (*model.LiveStream, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if err := s.require(capability.Live); err != nil {
		return nil, err
	}
	row, started, err := s.startLiveOnce(ctx, p, id)
	if s.SettleLive != nil && isEncoderWait(err) {
		// The encoder's connection waits on the results lane: apply it now and try once more.
		s.SettleLive(ctx)
		row, started, err = s.startLiveOnce(ctx, p, id)
	}
	if err != nil {
		return nil, err
	}
	if started {
		s.pingState(ctx, row)
	}
	return s.liveOne(ctx, p, row), nil
}

// isEncoderWait is whether start was refused only because no encoder is connected yet.
func isEncoderWait(err error) bool {
	var e *Error
	return errors.As(err, &e) && e.Code == "stream_not_ready" && e.Message == encoderWaitMessage
}

const encoderWaitMessage = "Connect your encoder first"

func (s *Services) startLiveOnce(ctx context.Context, p *Principal, id string) (row *repository.LiveRow, started bool, err error) {
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		var err error
		if row, err = s.liveHost(ctx, tx, p, id, true); err != nil {
			return err
		}
		if row.Status == "preparing" || row.Status == "scheduled" {
			if err := s.checkLiveHost(ctx, tx, p); err != nil {
				return err
			}
		}
		switch row.Status {
		case "live":
			return nil
		case "ended", "cut":
			return liveEnded()
		case "scheduled":
			return streamNotReady("The channel opens 30 minutes before the start")
		}
		if !row.EncoderConnected() {
			return streamNotReady(encoderWaitMessage)
		}
		if err := repository.LiveSetStarted(ctx, tx, row.ID); err != nil {
			return err
		}
		if err := askProvider(ctx, tx, row, "start", "", row.ID+":start"); err != nil {
			return err
		}
		started = true
		if row, err = repository.LiveByID(ctx, tx, p.AccountID, id, false); err != nil {
			return err
		}
		return s.announceLive(ctx, tx, row)
	})
	return row, started, err
}

// announceLive pushes to the host's followers (at most once an hour per host)
// and to the people who asked to be reminded of the event the stream belongs to.
func (s *Services) announceLive(ctx context.Context, tx pgx.Tx, row *repository.LiveRow) error {
	host, err := repository.LoadAccountNotify(ctx, tx, row.HostAccountID)
	if err != nil {
		return err
	}
	actor := &model.Actor{Username: host.Username, AvatarURL: host.AvatarURL, AccountID: row.HostAccountID}
	text := say("n.live_started", "host", host.DisplayName, "title", row.Title)
	ok, err := false, error(nil)
	if row.HostDesignerID != "" {
		ok, err = repository.LiveClaimFollowerPush(ctx, tx, row.ID, row.HostDesignerID)
	}
	if err != nil {
		return err
	} else if ok {
		accounts, err := repository.LiveFollowerAccounts(ctx, tx, row.HostDesignerID, row.HostAccountID, liveFollowerPush)
		if err != nil {
			return err
		}
		for _, a := range accounts {
			if err := notify(ctx, tx, note{To: a, Kind: "live_started", PayloadRef: row.ID, RefKind: "live", Msg: text, Actor: actor}); err != nil {
				return err
			}
		}
	}
	if row.EventID == nil {
		return nil
	}
	e, err := repository.EventByID(ctx, tx, "", *row.EventID, false)
	if err != nil || e.Status != "published" {
		return err
	}
	accounts, err := repository.EventRsvpAccounts(ctx, tx, e.ID, true)
	if err != nil {
		return err
	}
	for _, a := range accounts {
		first, err := repository.EventReminderClaim(ctx, tx, e.ID, a, "live")
		if err != nil {
			return err
		}
		if first {
			if err := notify(ctx, tx, note{To: a, Kind: "event_reminder", PayloadRef: e.ID, RefKind: "event", Msg: say("n.event_live_now", "event", e.Title), Params: eventParams(e.Title, "today"), Actor: actor}); err != nil {
				return err
			}
		}
	}
	return nil
}

// EndLive is POST /live/{id}/end.
func (s *Services) EndLive(ctx context.Context, p *Principal, id string) (*model.LiveStream, error) {
	peak, unique := s.liveCounts(ctx, id)
	var row *repository.LiveRow
	var ended bool
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		var err error
		if row, err = s.liveHost(ctx, tx, p, id, true); err != nil {
			return err
		}
		if ended, err = s.endLive(ctx, tx, row, "host", "host", peak, unique); err != nil {
			return err
		}
		row, err = repository.LiveByID(ctx, tx, p.AccountID, id, false)
		return err
	})
	if err != nil {
		return nil, err
	}
	if ended {
		s.afterEnd(ctx, row)
	}
	return s.liveOne(ctx, p, row), nil
}

// liveCounts reads the room's counters; an unreadable room counts as zero.
func (s *Services) liveCounts(ctx context.Context, id string) (peak, unique int) {
	if !validUUID(id) {
		return 0, 0
	}
	peak, _ = s.presence().Count(ctx, id)
	unique, _ = s.presence().Unique(ctx, id)
	return peak, unique
}

// endLive ends an open stream in the caller's transaction and asks the
// provider to stop its channel when it has one.
func (s *Services) endLive(ctx context.Context, tx pgx.Tx, row *repository.LiveRow, storedReason, askReason string, peak, unique int) (bool, error) {
	ok, err := repository.LiveEnd(ctx, tx, row.ID, storedReason, peak, unique)
	if err != nil || !ok {
		return false, err
	}
	if row.Status != "scheduled" {
		if err := askProvider(ctx, tx, row, "end", askReason, row.ID+":end"); err != nil {
			return false, err
		}
	}
	return true, nil
}

func (s *Services) afterEnd(ctx context.Context, row *repository.LiveRow) {
	s.pingState(ctx, row)
	if totals, err := s.presence().Reactions(ctx, row.ID); err == nil {
		sum := 0
		for _, n := range totals {
			sum += n
		}
		if sum > 0 {
			_ = s.DB.AsSystem(ctx, func(tx pgx.Tx) error { return repository.LiveSetHearts(ctx, tx, row.ID, sum) })
		}
	}
	_ = s.presence().Forget(ctx, row.ID)
}

func (s *Services) pingState(ctx context.Context, row *repository.LiveRow) {
	viewers, _ := s.presence().Count(ctx, row.ID)
	_ = s.presence().Publish(ctx, row.ID, map[string]any{"t": "live.state", "live_id": row.ID, "status": row.Status, "viewers": viewers})
}

// JoinLive is POST /live/{id}/join: the viewer counts once and is handed the
// playback manifest, which no read of the stream gives a viewer.
func (s *Services) JoinLive(ctx context.Context, p *Principal, id string) (*model.LiveJoin, error) {
	var row *repository.LiveRow
	var host bool
	if err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		row, host, err = s.liveForViewer(ctx, tx, p, id)
		return err
	}); err != nil {
		return nil, err
	}
	switch {
	case row.Status == "ended" || row.Status == "cut":
		return nil, liveEnded()
	case row.Status != "live":
		return nil, repository.ErrNotFound
	case host:
		return &model.LiveJoin{Playback: s.playbackOf(ctx, row), Load: s.roomLoad(ctx, row)}, nil
	}
	load := s.roomLoad(ctx, row)
	if err := s.admitJoin(row, p, load); err != nil {
		return nil, err
	}
	first, err := s.presence().Join(ctx, row.ID, p.AccountID)
	if err != nil {
		return nil, err
	}
	if first {
		// The host's count moves now, not at the next comment: sockets coalesce the pings to one a second.
		s.pingState(ctx, row)
	}
	return &model.LiveJoin{Playback: s.playbackOf(ctx, row), Load: load}, nil
}

// ── Comments ────────────────────────────────────────────────────────────

// LiveComments is GET /live/{id}/comments?after=: oldest first. next_cursor is
// the id to pass as `after` on the next poll.
func (s *Services) LiveComments(ctx context.Context, p *Principal, id, after string, limit int) (model.Page[model.LiveComment], error) {
	out := model.Page[model.LiveComment]{Items: []model.LiveComment{}}
	if after != "" && !validUUID(after) {
		return out, invalid("after must be a comment id")
	}
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		row, host, err := s.liveForViewer(ctx, tx, p, id)
		if err != nil {
			return err
		}
		if (row.Status == "ended" || row.Status == "cut") && !host && !p.IsStaff {
			return liveEnded()
		}
		items, err := repository.LiveComments(ctx, tx, p.AccountID, row.ID, after, limit)
		if err != nil {
			return err
		}
		out.Items = items
		return nil
	})
	switch {
	case len(out.Items) > 0:
		last := out.Items[len(out.Items)-1].ID
		out.NextCursor = &last
	case after != "":
		out.NextCursor = &after
	}
	return out, err
}

// paymentHosts are the off-platform payment and messaging links a live room refuses, matched anywhere in the folded, lower-case text of a comment.
var paymentHosts = []string{
	"paypal.me", "paypal.com/paypalme", "cash.app", "venmo.com", "wise.com/pay", "flutterwave.com/pay",
	"paystack.com/pay", "pay.link", "buy.stripe.com", "bit.ly", "wa.me", "t.me",
}

// commentRefused applies the room's text filter: off-platform payment links are refused. Every host is looked for in
// the whole folded text (foldedText, the normaliser messages use), so look-alike letters, invisible characters,
// other scripts' dots, a host that is not first in a link, a trailing dot, a backslash or a confused scheme cannot hide
// one. A host inside a longer word is refused too: a miss costs more than a refused comment.
func commentRefused(body string) bool {
	text := foldedText(body)
	for _, host := range paymentHosts {
		if strings.Contains(text, host) || strings.Contains(hostTail.ReplaceAllString(strings.ReplaceAll(text, `\`, "/"), "$1"), host) {
			return true
		}
	}
	return false
}

// hostTail is the trailing dots of a host (paystack.com./pay), which a browser resolves as the host without them.
var hostTail = regexp.MustCompile(`\.+([/?#:\s]|$)`)

// PostLiveComment is POST /live/{id}/comments.
func (s *Services) PostLiveComment(ctx context.Context, p *Principal, id, body string) (*model.LiveComment, error) {
	body = strings.TrimSpace(body)
	if n := utf8.RuneCountInString(body); n < 1 || n > liveCommentLimit {
		return nil, invalid("Comment must be 1-200 characters")
	}
	if err := active(p); err != nil {
		return nil, err
	}
	if commentRefused(body) {
		return nil, &Error{Status: http.StatusUnprocessableEntity, Code: "validation_failed", Message: "That message can't be posted", Details: map[string]any{"reason": "text_policy"}}
	}
	var out *model.LiveComment
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		row, host, err := s.liveForViewer(ctx, tx, p, id)
		if err != nil {
			return err
		}
		switch row.Status {
		case "ended", "cut":
			return liveEnded()
		case "live":
		default:
			return streamNotReady("The live hasn't started")
		}
		if !host && !row.CommentsEnabled {
			return conflict("comments_off", "The host turned comments off")
		}
		if err := s.chatRefusal(ctx, tx, p, row, host); err != nil {
			return err
		}
		if !host {
			if age, err := repository.LiveCommentAge(ctx, tx, row.ID, p.AccountID); err != nil {
				return err
			} else if wait := float64(s.roomLoad(ctx, row).SlowModeS) - deref0(age, 1e9); wait > 0 {
				return rateLimited(time.Duration(wait*float64(time.Second))+time.Second/2, "Slow mode is on; wait a moment")
			}
		}
		if n, err := repository.LiveCommentsLastMinute(ctx, tx, row.ID, p.AccountID); err != nil {
			return err
		} else if n >= liveCommentsPerMin {
			return rateLimited(time.Minute, "You're commenting too fast")
		}
		cid, _, err := repository.InsertLiveComment(ctx, tx, row.ID, p.AccountID, body)
		if err != nil {
			return err
		}
		out, err = repository.LiveCommentByID(ctx, tx, cid)
		return err
	})
	if err != nil {
		return nil, err
	}
	_ = s.presence().Publish(ctx, id, map[string]any{"t": "live.comments", "live_id": id})
	return out, nil
}

func deref0(v *float64, def float64) float64 {
	if v == nil {
		return def
	}
	return *v
}

// liveReactionKinds are the three reactions the room offers.
var liveReactionKinds = map[string]bool{"heart": true, "applause": true, "fire": true}

// LiveReact is POST /live/{id}/reactions: count reactions of one kind (1 to 20
// per call) added to a live room's totals, which viewers read with the stream.
func (s *Services) LiveReact(ctx context.Context, p *Principal, id, kind string, count int) error {
	if !liveReactionKinds[kind] {
		return invalid("kind must be heart, applause or fire")
	}
	if count < 1 || count > 20 {
		return invalid("count must be 1-20")
	}
	if err := active(p); err != nil {
		return err
	}
	if err := s.as(ctx, p, func(tx pgx.Tx) error {
		row, _, err := s.liveForViewer(ctx, tx, p, id)
		if err != nil {
			return err
		}
		switch row.Status {
		case "ended", "cut":
			return liveEnded()
		case "live":
			return nil
		}
		return streamNotReady("The live hasn't started")
	}); err != nil {
		return err
	}
	return s.presence().React(ctx, id, kind, count)
}

// PinLiveComment is POST /live/{id}/pin.
func (s *Services) PinLiveComment(ctx context.Context, p *Principal, id, commentID string) error {
	if !validUUID(commentID) {
		return invalid("comment_id must be a comment id")
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := s.liveHost(ctx, tx, p, id, false)
		if err != nil {
			return err
		}
		if row.Status == "ended" || row.Status == "cut" {
			return liveEnded()
		}
		return repository.LivePin(ctx, tx, row.ID, commentID)
	})
}

// SetSlowMode is POST /live/{id}/slow-mode.
func (s *Services) SetSlowMode(ctx context.Context, p *Principal, id string, seconds int) error {
	if seconds < 0 || seconds > 30 {
		return invalid("seconds must be 0-30")
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := s.liveHost(ctx, tx, p, id, false)
		if err != nil {
			return err
		}
		if row.Status == "ended" || row.Status == "cut" {
			return liveEnded()
		}
		return repository.LiveSetSlowMode(ctx, tx, row.ID, seconds)
	})
}

// ── Summary and replay ──────────────────────────────────────────────────

func replayState(row *repository.LiveRow, postState string, hidden bool) model.LiveReplay {
	switch {
	case row.ReplayPostID != nil && postState == "ready":
		return model.LiveReplay{State: "published", PostID: row.ReplayPostID, Hidden: hidden}
	case row.ReplayPostID != nil:
		return model.LiveReplay{State: "processing", PostID: row.ReplayPostID}
	case row.RecordingKey != nil:
		return model.LiveReplay{State: "ready"}
	}
	return model.LiveReplay{State: "none"}
}

// LiveSummary is GET /live/{id}/summary (host only). A cut shows no reason.
func (s *Services) LiveSummary(ctx context.Context, p *Principal, id string) (*model.LiveSummary, error) {
	var out *model.LiveSummary
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := s.liveHost(ctx, tx, p, id, false)
		if err != nil {
			return err
		}
		if row.Status != "ended" && row.Status != "cut" {
			return conflict("live_not_ended", "The live hasn't ended")
		}
		state, hidden := "", false
		if row.ReplayPostID != nil {
			if state, hidden, err = repository.LiveReplayState(ctx, tx, *row.ReplayPostID); err != nil {
				return err
			}
		}
		started := row.CreatedAt
		if row.StartedAt != nil {
			started = *row.StartedAt
		}
		ended := *row.EndedAt
		if started.After(ended) {
			started = ended
		}
		followers := 0
		if row.HostDesignerID != "" {
			if followers, err = repository.LiveNewFollowers(ctx, tx, row.HostDesignerID, started, ended); err != nil {
				return err
			}
		}
		out = &model.LiveSummary{Status: row.Status, StartedAt: started, EndedAt: ended, DurationS: int(ended.Sub(started).Seconds()), NewFollowers: followers,
			PeakViewers: row.Peak, UniqueViewer: row.Unique, CommentCount: row.CommentCount, HeartCount: row.HeartCount, Replay: replayState(row, state, hidden)}
		if row.StartedAt == nil {
			out.DurationS = 0
		}
		return nil
	})
	return out, err
}

// Replay widths are not on live.state recording_ready; the transcoder probes the file.
const replayWidth, replayHeight = 1920, 1080

// PublishReplay is POST /live/{id}/replay: the recording becomes a replay
// post (kind replay) after transcode and gate. Asking again returns the same post.
func (s *Services) PublishReplay(ctx context.Context, p *Principal, id, caption string) (*model.ReplayReel, error) {
	caption = strings.TrimSpace(caption)
	if utf8.RuneCountInString(caption) > 500 {
		return nil, invalid("Caption is at most 500 characters")
	}
	if err := active(p); err != nil {
		return nil, err
	}
	if err := s.require(capability.Reels); err != nil {
		return nil, err
	}
	var postID string
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := s.liveHost(ctx, tx, p, id, true)
		if err != nil {
			return err
		}
		switch {
		case row.Status != "ended" && row.Status != "cut":
			return conflict("live_not_ended", "The live hasn't ended")
		case row.ReplayPostID != nil:
			postID = *row.ReplayPostID
			return nil
		case row.Status == "cut" || row.RecordingKey == nil:
			return conflict("recording_unavailable", "This recording isn't available")
		}
		if caption == "" {
			caption = row.Title
		}
		dur := 1000
		if row.RecordingDuration != nil && *row.RecordingDuration > 0 {
			dur = *row.RecordingDuration * 1000
		} else if row.StartedAt != nil && row.EndedAt != nil {
			dur = max(1000, int(row.EndedAt.Sub(*row.StartedAt).Milliseconds()))
		}
		author, err := s.creatorOf(ctx, tx, row)
		if err != nil {
			return err
		}
		post, job, requestID, err := repository.LiveInsertReplayPost(ctx, tx, repository.NewReplay{DesignerID: author, Caption: caption, DurationMS: dur},
			p.AccountID, *row.RecordingKey)
		if err != nil {
			return err
		}
		if err := repository.LiveSetReplay(ctx, tx, row.ID, post); err != nil {
			return err
		}
		postID = post
		return repository.EnqueueRequest(ctx, tx, kafka.EventMediaTranscodeRequested, job, requestID, map[string]any{
			"job_id": job, "post_id": post, "owner_id": p.AccountID, "purpose": "replay",
			"source": map[string]any{
				"object": map[string]any{"bucket": s.Store.Bucket(), "key": *row.RecordingKey, "content_type": "video/mp4"},
				"width":  replayWidth, "height": replayHeight, "duration_ms": dur,
			},
			"output_prefix": fmt.Sprintf("%s/media/video/%s/", s.Store.Prefix(), post),
		})
	})
	if err != nil {
		return nil, err
	}
	var out *model.ReplayReel
	if err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		out, err = repository.LiveReplayByID(ctx, tx, p.AccountID, postID)
		return err
	}); err != nil {
		return nil, err
	}
	s.replayOut(ctx, out)
	return out, nil
}

// ── Staff cut and provider results ──────────────────────────────────────

// liveOutageWaivers is how many moderation_unreachable cuts a host can have had in the last 24 hours before the next one
// counts as a strike: the first two are taken as our outage.
const liveOutageWaivers = 2

// CutLive is POST /moderation/live/{id}/cut: end the stream now; the reason is internal (D85).
func (s *Services) CutLive(ctx context.Context, p *Principal, id, reason string) error {
	if err := requireStaff(p); err != nil {
		return err
	}
	if !validUUID(id) {
		return repository.ErrNotFound
	}
	reason = strings.TrimSpace(reason)
	if reason == "" {
		reason = "staff"
	}
	// Staff cut for their own reasons or an unsafe frame they saw. The reasons that mean "our check failed" or "the host's
	// picture could not be read" are the platform's own and are never staff's to name.
	if reason != "staff" && reason != "unsafe_frame" {
		return invalid("reason must be staff or unsafe_frame")
	}
	peak, unique := s.liveCounts(ctx, id)
	var row *repository.LiveRow
	var drop *string
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		var err error
		if row, err = repository.LiveByID(ctx, tx, "", id, true); err != nil {
			return err
		}
		if err := refuseOwnCase(p, row.HostAccountID); err != nil {
			return err
		}
		drop, err = s.cutLive(ctx, tx, row, reason, true, peak, unique)
		return err
	})
	if err != nil {
		return err
	}
	s.afterCut(ctx, row, drop)
	return nil
}

// cutLive cuts an open stream in the caller's transaction: the host gets a
// strike and a 7-day hosting pause (not when the frame check itself was
// unreachable, up to liveOutageWaivers such cuts a day); a second cut within 90
// days goes to staff review; the recording is dropped unless a report holds it. It returns the
// recording key to delete once the transaction commits.
func (s *Services) cutLive(ctx context.Context, tx pgx.Tx, row *repository.LiveRow, reason string, askMedia bool, peak, unique int) (*string, error) {
	ok, err := repository.LiveCut(ctx, tx, row.ID, reason, peak, unique)
	if err != nil || !ok {
		return nil, err
	}
	if askMedia && row.Status != "scheduled" {
		if err := askProvider(ctx, tx, row, "end", "staff", row.ID+":cut"); err != nil {
			return nil, err
		}
	}
	// A cut because the frame check could not run (moderation_unreachable) is our outage, not the host's doing: the
	// stream still stops (fail closed) and staff still get the report below, but the host takes no strike and no pause.
	// One host cut for "outages" again and again is not believable as ours (and could be provoking one), so from the
	// third such cut in 24 hours the strike is recorded as for any cut. A picture that cannot be read (frame_unreadable)
	// is the host's and never waived.
	waived := false
	if reason == "moderation_unreachable" {
		earlier, err := repository.LiveOutageCutsOfHost(ctx, tx, row.HostAccountID, row.ID)
		if err != nil {
			return nil, err
		}
		waived = earlier < liveOutageWaivers
	}
	cuts := 0
	if !waived {
		if cuts, err = repository.LiveRecordCut(ctx, tx, row.HostAccountID, row.ID, reason); err != nil {
			return nil, err
		}
	}
	if !askMedia && (reason == "unsafe_frame" || reason == "moderation_unreachable" || reason == "frame_unreadable") {
		// api/media cut it on what the gate saw (or could not see): staff review it with the last frames.
		if err := repository.LiveInsertCutReport(ctx, tx, row.ID, row.HostAccountID,
			"Live: "+row.Title+" was cut on a frame check ("+reason+")", row.Host.Username); err != nil {
			return nil, err
		}
	}
	if err := s.endHostStreams(ctx, tx, row.HostAccountID); err != nil {
		return nil, err
	}
	if cuts >= 2 {
		if err := repository.LiveInsertSystemReport(ctx, tx, "account", row.HostAccountID, "other",
			"Second live cut within 90 days: review for suspension", row.Host.Username); err != nil {
			return nil, err
		}
	}
	held, err := repository.LiveHasOpenReport(ctx, tx, row.ID)
	if err != nil || held || row.RecordingKey == nil {
		return nil, err
	}
	if err := repository.LiveClearRecording(ctx, tx, row.ID); err != nil {
		return nil, err
	}
	return row.RecordingKey, nil
}

// SuspendAccount suspends an account and ends every stream its host has open or
// scheduled: a suspended host airs nothing, whichever route suspended them.
func (s *Services) SuspendAccount(ctx context.Context, tx pgx.Tx, accountID string) error {
	if err := repository.SuspendAccount(ctx, tx, accountID); err != nil {
		return err
	}
	return s.endHostStreams(ctx, tx, accountID)
}

// EndHostStreams ends the streams of a host who leaves (an account being deleted).
func (s *Services) EndHostStreams(ctx context.Context, tx pgx.Tx, accountID string) error {
	return s.endHostStreams(ctx, tx, accountID)
}

// endHostStreams ends every other stream a host has open or scheduled, asking
// the provider to close the channels of those that had one: a host who was cut
// or suspended airs nothing else.
func (s *Services) endHostStreams(ctx context.Context, tx pgx.Tx, hostAccountID string) error {
	list, err := repository.LiveOpenOfHost(ctx, tx, hostAccountID)
	if err != nil {
		return err
	}
	for _, id := range list {
		row, err := repository.LiveByID(ctx, tx, "", id, true)
		if err != nil {
			return err
		}
		if _, err := s.endLive(ctx, tx, row, "cut", "staff", 0, 0); err != nil {
			return err
		}
	}
	return nil
}

func (s *Services) afterCut(ctx context.Context, row *repository.LiveRow, drop *string) {
	row.Status = "cut"
	s.afterEnd(ctx, row)
	if drop != nil {
		if err := s.Store.Delete(ctx, *drop); err != nil {
			slog.WarnContext(ctx, "cut recording not deleted", "stream", row.ID, "error", err)
		}
	}
}

type liveStateMsg struct {
	StreamID         string `json:"stream_id"`
	State            string `json:"state"`
	At               string `json:"at"`
	Provider         string `json:"provider"`
	ProviderChannel  string `json:"provider_channel"`
	PlaybackManifest string `json:"playback_manifest"`
	Reason           string `json:"reason"`
	DurationS        *int   `json:"duration_s"`
	PlaybackKind     string `json:"playback_kind"`
	HighlightID      string `json:"highlight_id"`
	Ingest           *struct {
		URL       string `json:"url"`
		StreamKey string `json:"stream_key"`
		SRTURL    string `json:"srt_url"`
		WebRTCURL string `json:"webrtc_url"`
	} `json:"ingest"`
	Recording *struct {
		Bucket string `json:"bucket"`
		Key    string `json:"key"`
	} `json:"recording"`
}

// liveObjectOwned is true for a key in the store's own bucket under
// <store prefix>/live/<stream>/: all a stream's provider may have written.
func (s *Services) liveObjectOwned(streamID, bucket, key string) bool {
	return bucket == s.Store.Bucket() && strings.HasPrefix(key, fmt.Sprintf("%s/live/%s/", s.Store.Prefix(), streamID)) &&
		!strings.Contains(key, "..")
}

// liveManifestOwned is true for a playback manifest that is a plain http(s)
// address with no credentials, or an object key under the stream's own prefix
// (a key is signed on read, so it must never name another object).
func (s *Services) liveManifestOwned(streamID, manifest string) bool {
	if strings.HasPrefix(manifest, "http://") || strings.HasPrefix(manifest, "https://") {
		u, err := url.Parse(manifest)
		return err == nil && u.Host != "" && u.User == nil && !strings.Contains(u.Path, "..")
	}
	return manifest != "" && s.liveObjectOwned(streamID, s.Store.Bucket(), manifest)
}

// OnLiveState applies what api/media reports about a channel (live.state).
// The first channel_ready per request seals the key; the other states only move
// a stream forward, so a redelivery changes nothing.
func (s *Services) OnLiveState(ctx context.Context, raw json.RawMessage) error {
	var m liveStateMsg
	if err := jsonUnmarshal(raw, &m); err != nil {
		return err
	}
	at, err := time.Parse(time.RFC3339Nano, m.At)
	if err != nil {
		return err
	}
	if !validUUID(m.StreamID) {
		return nil
	}
	peak, unique := s.liveCounts(ctx, m.StreamID)
	var row *repository.LiveRow
	var drop *string
	var ended, cut bool
	err = s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		var err error
		if row, err = repository.LiveByID(ctx, tx, "", m.StreamID, true); errors.Is(err, repository.ErrNotFound) {
			row = nil
			return nil
		} else if err != nil {
			return err
		}
		switch m.State {
		case "channel_ready":
			if m.Ingest == nil || (row.Status != "scheduled" && row.Status != "preparing" && row.Status != "live") {
				return nil
			}
			if !s.liveManifestOwned(row.ID, m.PlaybackManifest) {
				slog.WarnContext(ctx, "live channel ready with a manifest outside the stream's prefix", "stream", row.ID)
				ended, err = s.endLive(ctx, tx, row, "provider_error", "reaper", peak, unique)
				return err
			}
			if first, err := s.firstResult(ctx, tx, kafka.EventLiveState); err != nil || !first {
				return err
			}
			sealed, err := auth.SealSessionToken(s.Config.Auth.SessionSecret,
				m.Ingest.URL+"\n"+m.Ingest.StreamKey+"\n"+m.Ingest.SRTURL+"\n"+m.Ingest.WebRTCURL, ingestAAD(row.ID))
			if err != nil {
				return err
			}
			sum := sha256.Sum256([]byte(m.Ingest.StreamKey))
			if m.PlaybackKind == "ll_hls" {
				if err := repository.LiveSetPlaybackKind(ctx, tx, row.ID, "ll_hls"); err != nil {
					return err
				}
			}
			return repository.LiveSealIngest(ctx, tx, row.ID, m.Provider, m.ProviderChannel, m.PlaybackManifest, m.Ingest.URL, hex.EncodeToString(sum[:]), sealed)
		case "ingest_connected":
			return repository.LiveIngestConnected(ctx, tx, row.ID, at)
		case "ingest_lost":
			return repository.LiveIngestLost(ctx, tx, row.ID, at)
		case "ended", "failed":
			reason := m.Reason
			if reason != "host" && reason != "idle" && reason != "cap" {
				reason = "provider_error"
			}
			ended, err = repository.LiveEnd(ctx, tx, row.ID, reason, peak, unique)
			return err
		case "cut":
			drop, err = s.cutLive(ctx, tx, row, m.Reason, false, peak, unique)
			cut = err == nil
			return err
		case "recording_ready":
			if m.Recording != nil && !s.liveObjectOwned(row.ID, m.Recording.Bucket, m.Recording.Key) {
				slog.WarnContext(ctx, "live recording outside the stream's prefix ignored", "stream", row.ID)
				return nil
			}
			if m.Recording == nil || row.Status == "cut" || row.Status == "preparing" || row.Status == "scheduled" {
				if m.Recording != nil && row.Status == "cut" {
					if held, err := repository.LiveHasOpenReport(ctx, tx, row.ID); err != nil || !held {
						drop = &m.Recording.Key
						return err
					}
				}
				return nil
			}
			if err := repository.LiveSetRecording(ctx, tx, row.ID, m.Recording.Key, m.DurationS); err != nil {
				return err
			}
			length := 0
			if m.DurationS != nil {
				length = *m.DurationS
			}
			return s.afterRecording(ctx, tx, row, length)
		case "clip_ready":
			return s.onClipReady(ctx, tx, row, &m)
		case "clip_failed":
			if validUUID(m.HighlightID) {
				return repository.LiveHighlightFailed(ctx, tx, m.HighlightID)
			}
		}
		return nil
	})
	if err != nil || row == nil {
		return err
	}
	switch {
	case cut:
		s.afterCut(ctx, row, drop)
		if m.Reason == "unsafe_frame" || m.Reason == "moderation_unreachable" || m.Reason == "frame_unreadable" {
			s.holdCutFrames(ctx, row.ID)
		}
	case ended:
		row.Status = "ended"
		s.afterEnd(ctx, row)
	case drop != nil:
		_ = s.Store.Delete(ctx, *drop)
	}
	return nil
}

// ── Sweeps ──────────────────────────────────────────────────────────────

// LiveSample is the live_sample job, every minute while a stream is open: it wakes the live provider and has it sample a
// window of every stream whose encoder is sending (flows/trust-safety.md §5). The provider sleeps between requests, so the
// sampling is a request it answers, never a loop it keeps; a minute with no stream open does not wake it. An error is the
// job's, so a provider that cannot be reached shows as a failing sweep.
func (s *Services) LiveSample(ctx context.Context) error {
	if s.LiveSweep == nil {
		return nil
	}
	open := false
	if err := s.DB.SystemPipeline(ctx, func(pl *repository.Pipeline) error {
		return pl.Send(ctx, func(b *pgx.Batch) { repository.QueueLiveAnyOpen(b, &open, s.Now()) })
	}); err != nil {
		return fmt.Errorf("live open check: %w", err)
	}
	if !open {
		return nil
	}
	return s.LiveSweep(ctx)
}

// LiveReaper is the live_reaper job (system-design.md §6.7), every minute:
// open the channel of a stream 30 minutes before it starts, end a stream that
// was never started (30 minutes), over the cap (4 hours) or without an
// encoder (5 minutes), store the peak and unique viewers, and drop the live
// comments of streams ended over 7 days ago that no report holds.
func (s *Services) LiveReaper(ctx context.Context) error {
	now := s.Now()
	// Most minutes no stream is open: the purge and that check are one round trip, and the steps below (three
	// each, per list) are skipped. The purge holds nothing the steps read.
	var errs []error
	open := false
	if err := s.DB.SystemPipeline(ctx, func(pl *repository.Pipeline) error {
		return pl.Send(ctx, func(b *pgx.Batch) {
			repository.QueueLivePurgeComments(b, liveCommentKeep, 5000)
			repository.QueueLiveAnyOpen(b, &open, now)
		})
	}); err != nil {
		errs = append(errs, fmt.Errorf("purge comments: %w", err))
		open = true // unknown: run the steps
	}
	if !open {
		return nil
	}
	each := func(step string, list func(tx pgx.Tx) ([]string, error), work func(tx pgx.Tx, id string) error) {
		var idList []string
		if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) { idList, err = list(tx); return err }); err != nil {
			errs = append(errs, fmt.Errorf("%s: %w", step, err))
			return
		}
		for _, id := range idList {
			if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error { return work(tx, id) }); err != nil {
				errs = append(errs, fmt.Errorf("%s %s: %w", step, id, err))
			}
		}
	}
	each("open channel", func(tx pgx.Tx) ([]string, error) { return repository.LiveStaleScheduled(ctx, tx, now) },
		func(tx pgx.Tx, id string) error {
			row, err := repository.LiveByID(ctx, tx, "", id, true)
			if err != nil {
				return err
			}
			if err := s.liveHostRefusal(ctx, tx, row.HostAccountID); err != nil {
				var refused *Error
				if !errors.As(err, &refused) {
					return err
				}
				// The host may no longer go live: the stream ends instead of opening a channel.
				_, err := s.endLive(ctx, tx, row, "cut", "staff", 0, 0)
				return err
			}
			ok, err := repository.LiveOpenChannel(ctx, tx, id)
			if errors.Is(err, repository.ErrConflict) || !ok {
				return nil // the host has another stream open; try again next minute
			}
			return askProvider(ctx, tx, row, "create", "", id+":create")
		})
	endWith := func(step string, list func(tx pgx.Tx) ([]string, error), stored, asked string) {
		var drops []*repository.LiveRow
		each(step, list, func(tx pgx.Tx, id string) error {
			row, err := repository.LiveByID(ctx, tx, "", id, true)
			if err != nil {
				return err
			}
			peak, unique := s.liveCounts(ctx, id)
			ended, err := s.endLive(ctx, tx, row, stored, asked, peak, unique)
			if ended {
				drops = append(drops, row)
			}
			return err
		})
		for _, r := range drops {
			s.afterEnd(ctx, r)
		}
	}
	endWith("never started", func(tx pgx.Tx) ([]string, error) { return repository.LiveExpiredPreparing(ctx, tx, now) }, "idle", "reaper")
	endWith("over cap", func(tx pgx.Tx) ([]string, error) {
		return repository.LiveOverCap(ctx, tx, now, liveMaxSeconds*time.Second)
	}, "cap", "cap")
	endWith("no encoder", func(tx pgx.Tx) ([]string, error) {
		return repository.LiveIdle(ctx, tx, now, liveIdleSeconds*time.Second)
	}, "idle", "idle")
	each("flush counts", func(tx pgx.Tx) ([]string, error) { return repository.LiveOpenIDs(ctx, tx) },
		func(tx pgx.Tx, id string) error {
			peak, unique := s.liveCounts(ctx, id)
			if err := s.livePulse(ctx, tx, id); err != nil {
				return err
			}
			return repository.LiveFlushCounts(ctx, tx, id, peak, unique)
		})
	return errors.Join(errs...)
}

// ReplayHiddenInput is the body of PUT /posts/{id}/hidden.
type ReplayHiddenInput struct {
	Hidden bool `json:"hidden"`
}

// SetReplayHidden is PUT /posts/{id}/hidden: the host hides a replay from viewers or shows it
// again, without deleting it. Asking twice leaves it as asked.
func (s *Services) SetReplayHidden(ctx context.Context, p *Principal, postID string, in ReplayHiddenInput) (map[string]any, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if !validUUID(postID) {
		return nil, repository.ErrNotFound
	}
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		ok, err := repository.SetReplayHidden(ctx, tx, p.AccountID, postID, in.Hidden)
		if err == nil && !ok {
			err = repository.ErrNotFound
		}
		return err
	})
	return map[string]any{"post_id": postID, "hidden": in.Hidden}, err
}
