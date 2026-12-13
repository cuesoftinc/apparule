package service

import (
	"context"
	"errors"
	"hash/fnv"
	"net/http"
	"sort"
	"strings"
	"sync"
	"time"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/capability"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// ── Access: free or ticketed ────────────────────────────────────────────

// TicketGate answers whether an account may enter a ticketed room. The ticket
// tables belong to the organisers' work; the default gate reads them when they
// exist and refuses everyone when they do not.
type TicketGate interface {
	Holds(ctx context.Context, tx pgx.Tx, accountID, eventID string) (bool, error)
}

type sqlTicketGate struct{}

func (sqlTicketGate) Holds(ctx context.Context, tx pgx.Tx, accountID, eventID string) (bool, error) {
	return repository.HoldsEventTicket(ctx, tx, accountID, eventID)
}

func (s *Services) ticketGate() TicketGate {
	if s.LiveTickets != nil {
		return s.LiveTickets
	}
	return sqlTicketGate{}
}

func ticketRequired(eventID *string) *Error {
	extra := map[string]any{}
	if eventID != nil {
		extra["event_id"] = *eventID
	}
	return forbiddenReason("ticket_required", "This show needs a ticket", extra)
}

// liveAdmit lets the host, staff, the event's host, ticket holders and verified
// press with an approved pass into a ticketed room; a free room admits everyone.
func (s *Services) liveAdmit(ctx context.Context, tx pgx.Tx, p *Principal, row *repository.LiveRow, host bool) error {
	if host || p.IsStaff {
		return nil
	}
	facts, err := repository.LiveScaleOf(ctx, tx, []string{row.ID})
	if err != nil {
		return err
	}
	if facts[row.ID].Access != "ticketed" {
		return nil
	}
	if row.EventID == nil {
		return ticketRequired(nil)
	}
	if e, err := repository.EventByID(ctx, tx, "", *row.EventID, false); err == nil && ownsEvent(e, p) {
		return nil
	}
	held, err := s.ticketGate().Holds(ctx, tx, p.AccountID, *row.EventID)
	if err != nil {
		return err
	}
	if !held {
		if ok, err := repository.PressAdmitted(ctx, tx, p.AccountID, *row.EventID); err != nil {
			return err
		} else if ok {
			return nil
		}
		return ticketRequired(row.EventID)
	}
	return nil
}

// liveForViewer is liveFor for the routes that carry the show itself: its
// playback, chat and reactions.
func (s *Services) liveForViewer(ctx context.Context, tx pgx.Tx, p *Principal, id string) (*repository.LiveRow, bool, error) {
	row, host, err := s.liveFor(ctx, tx, p, id)
	if err != nil {
		return nil, false, err
	}
	return row, host, s.liveAdmit(ctx, tx, p, row, host)
}

// LiveSettingsInput is PATCH /live/{id}/settings; a field left out is kept.
type LiveSettingsInput struct {
	Access         *string `json:"access"`
	AutoHighlights *bool   `json:"auto_highlights"`
}

// LiveSettings lets the host choose free or ticketed access and automatic
// highlights before the stream goes live.
func (s *Services) LiveSettings(ctx context.Context, p *Principal, id string, in LiveSettingsInput) (*model.LiveStream, error) {
	if in.Access != nil && *in.Access != "free" && *in.Access != "ticketed" {
		return nil, invalid("access must be free or ticketed")
	}
	if err := active(p); err != nil {
		return nil, err
	}
	var row *repository.LiveRow
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		var err error
		if row, err = s.liveHost(ctx, tx, p, id, true); err != nil {
			return err
		}
		if row.Status == "ended" || row.Status == "cut" {
			return liveEnded()
		}
		facts, err := repository.LiveScaleOf(ctx, tx, []string{row.ID})
		if err != nil {
			return err
		}
		f := facts[row.ID]
		if in.Access != nil && *in.Access != f.Access {
			if row.Status == "live" {
				return conflict("live_in_progress", "Access can't change while the stream is live")
			}
			if *in.Access == "ticketed" {
				if row.EventID == nil {
					return invalid("A ticketed show must belong to one of your events")
				}
				if n, err := repository.EventTierCount(ctx, tx, *row.EventID); err != nil {
					return err
				} else if n == 0 {
					return conflict("no_ticket_tiers", "Add a ticket tier to the event before selling the show")
				}
			}
			f.Access = *in.Access
		}
		if in.AutoHighlights != nil {
			f.AutoHighlights = *in.AutoHighlights
		}
		if err := repository.LiveSetScale(ctx, tx, row.ID, f.Access, f.AutoHighlights); err != nil {
			return err
		}
		row, err = repository.LiveByID(ctx, tx, p.AccountID, id, false)
		return err
	})
	if err != nil {
		return nil, err
	}
	return s.liveOne(ctx, p, row), nil
}

// decorateScale adds the scale columns and the room's load to streams that
// liveOut built.
func (s *Services) decorateScale(ctx context.Context, p *Principal, out []model.LiveStream) {
	if len(out) == 0 {
		return
	}
	ids := make([]string, len(out))
	for i := range out {
		ids[i] = out[i].ID
	}
	var facts map[string]repository.LiveScaleFacts
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) { facts, err = repository.LiveScaleOf(ctx, tx, ids); return err }); err != nil {
		return
	}
	for i := range out {
		f := facts[out[i].ID]
		out[i].LiveScale = model.LiveScale{Access: f.Access, AutoHighlights: f.AutoHighlights, PlaybackKind: f.PlaybackKind, CurrentLookID: f.CurrentLookID,
			Load: s.loadPolicy().level(out[i].Viewers, out[i].CommentsSlowModeS)}
	}
}

// ── Load limits and graceful degradation ────────────────────────────────

// LiveLoadPolicy is where a room starts to degrade. The video itself comes from
// the provider's CDN and does not degrade; what does is everything that writes
// per viewer: chat, reactions and joins.
type LiveLoadPolicy struct {
	// Busy, Heavy and Overflow are the viewer counts that start each level.
	Busy, Heavy, Overflow int
	// JoinsPerSecond is how many joins one instance admits per room each second.
	JoinsPerSecond int
}

func (l LiveLoadPolicy) withDefaults() LiveLoadPolicy {
	if l.Busy <= 0 {
		l.Busy = 5000
	}
	if l.Heavy <= 0 {
		l.Heavy = 25000
	}
	if l.Overflow <= 0 {
		l.Overflow = 100000
	}
	if l.JoinsPerSecond <= 0 {
		l.JoinsPerSecond = 400
	}
	return l
}

func (s *Services) loadPolicy() LiveLoadPolicy { return s.LiveLoad.withDefaults() }

// level is the room's state at this many viewers: slow mode rises, chat narrows
// to followers and then to the host, and clients poll and tap less often.
func (l LiveLoadPolicy) level(viewers, hostSlow int) model.LiveLoad {
	l = l.withDefaults()
	out := model.LiveLoad{Level: "normal", Chat: "open", PollCommentsMS: 3000, SlowModeS: hostSlow}
	floor := func(n int) {
		if out.SlowModeS < n {
			out.SlowModeS = n
		}
	}
	switch {
	case viewers >= l.Overflow:
		out.Level, out.Chat, out.PollCommentsMS, out.ReactionBatchMS = "overflow", "closed", 15000, 4000
		floor(30)
	case viewers >= l.Heavy:
		out.Level, out.Chat, out.PollCommentsMS, out.ReactionBatchMS = "heavy", "followers", 8000, 2000
		floor(20)
	case viewers >= l.Busy:
		out.Level, out.PollCommentsMS, out.ReactionBatchMS = "busy", 5000, 1000
		floor(8)
	}
	return out
}

func (s *Services) roomLoad(ctx context.Context, row *repository.LiveRow) model.LiveLoad {
	n, _ := s.presence().Count(ctx, row.ID)
	return s.loadPolicy().level(n, row.CommentsSlowModeS)
}

// joinBuckets spreads a surge of joins: each room refills JoinsPerSecond tokens
// a second, and a viewer past the bucket is told to come back in a few seconds.
type joinBuckets struct {
	mu sync.Mutex
	b  map[string]*joinBucket
}

type joinBucket struct {
	tokens float64
	at     time.Time
}

func (j *joinBuckets) take(stream string, rate float64, now time.Time) bool {
	j.mu.Lock()
	defer j.mu.Unlock()
	if j.b == nil {
		j.b = map[string]*joinBucket{}
	}
	b := j.b[stream]
	if b == nil {
		b = &joinBucket{tokens: rate, at: now}
		j.b[stream] = b
	}
	b.tokens = min(rate, b.tokens+now.Sub(b.at).Seconds()*rate)
	b.at = now
	if b.tokens < 1 {
		return false
	}
	b.tokens--
	return true
}

func (j *joinBuckets) forget(stream string) {
	j.mu.Lock()
	delete(j.b, stream)
	j.mu.Unlock()
}

// admitJoin takes a token for the room; a refused viewer gets a Retry-After
// of 1 to 8 seconds that depends on the account, so the retries do not arrive together.
func (s *Services) admitJoin(row *repository.LiveRow, p *Principal, load model.LiveLoad) error {
	rate := float64(s.loadPolicy().JoinsPerSecond)
	if load.Level == "overflow" {
		rate /= 2
	}
	if s.joins.take(row.ID, rate, s.Now()) {
		return nil
	}
	h := fnv.New32a()
	_, _ = h.Write([]byte(p.AccountID))
	return rateLimited(time.Duration(1+h.Sum32()%8)*time.Second, "The room is filling up; try again in a moment")
}

// ── Chat moderation ─────────────────────────────────────────────────────

// chatRefusal applies the mute and the room's load to a viewer who posts.
func (s *Services) chatRefusal(ctx context.Context, tx pgx.Tx, p *Principal, row *repository.LiveRow, host bool) error {
	if host {
		return nil
	}
	if muted, err := repository.LiveIsMuted(ctx, tx, row.ID, p.AccountID); err != nil {
		return err
	} else if muted {
		return forbiddenReason("muted", "The host muted you in this room", nil)
	}
	load := s.roomLoad(ctx, row)
	switch load.Chat {
	case "closed":
		return conflict("chat_degraded", "Chat is closed while the room is this full")
	case "followers":
		if row.Followed || p.IsStaff {
			return nil
		}
		if held := row.EventID != nil; held {
			if ok, err := s.ticketGate().Holds(ctx, tx, p.AccountID, *row.EventID); err != nil {
				return err
			} else if ok {
				return nil
			}
		}
		return conflict("chat_degraded", "Chat is limited to followers while the room is this full")
	}
	return nil
}

// HideLiveComment is POST /live/{id}/comments/{cid}/hide: the host removes a comment from the room.
func (s *Services) HideLiveComment(ctx context.Context, p *Principal, id, commentID string) error {
	if !validUUID(commentID) {
		return invalid("comment id is invalid")
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := s.liveHost(ctx, tx, p, id, false)
		if err != nil {
			return err
		}
		if row.Status == "ended" || row.Status == "cut" {
			return liveEnded()
		}
		ok, err := repository.LiveHideComment(ctx, tx, row.ID, commentID)
		if err == nil && !ok {
			return repository.ErrNotFound
		}
		return err
	})
}

// MuteLiveViewer is POST /live/{id}/mutes: the viewer can't post in this room
// and the comments they wrote there are hidden.
func (s *Services) MuteLiveViewer(ctx context.Context, p *Principal, id, accountID string) error {
	if !validUUID(accountID) {
		return invalid("account_id is invalid")
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := s.liveHost(ctx, tx, p, id, false)
		if err != nil {
			return err
		}
		if row.Status == "ended" || row.Status == "cut" {
			return liveEnded()
		}
		if accountID == row.HostAccountID {
			return invalid("You can't mute yourself")
		}
		if err := repository.LiveMuteViewer(ctx, tx, row.ID, accountID, p.AccountID); err != nil {
			return err
		}
		_, err = tx.Exec(ctx, `UPDATE live_comment SET hidden_by_moderation = true, pinned = false WHERE stream_id = $1 AND author_id = $2`, row.ID, accountID)
		return err
	})
}

// UnmuteLiveViewer is DELETE /live/{id}/mutes/{account}.
func (s *Services) UnmuteLiveViewer(ctx context.Context, p *Principal, id, accountID string) error {
	if !validUUID(accountID) {
		return invalid("account is invalid")
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := s.liveHost(ctx, tx, p, id, false)
		if err != nil {
			return err
		}
		return repository.LiveUnmuteViewer(ctx, tx, row.ID, accountID)
	})
}

// ── Shop the runway ─────────────────────────────────────────────────────

const liveMaxLooks = 40

// SetLiveLooks is PUT /live/{id}/looks: the running order. A look is the host's
// own, or a designer's of the event's accepted line-up.
func (s *Services) SetLiveLooks(ctx context.Context, p *Principal, id string, postIDs []string) ([]model.LiveLook, error) {
	if len(postIDs) > liveMaxLooks {
		return nil, invalid("A show lists at most 40 looks")
	}
	seen := map[string]bool{}
	for _, pid := range postIDs {
		if !validUUID(pid) || seen[pid] {
			return nil, invalid("post_ids must be distinct post ids")
		}
		seen[pid] = true
	}
	if err := active(p); err != nil {
		return nil, err
	}
	var out []model.LiveLook
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := s.liveHost(ctx, tx, p, id, true)
		if err != nil {
			return err
		}
		if row.Status == "ended" || row.Status == "cut" {
			return liveEnded()
		}
		for _, pid := range postIDs {
			designer, err := repository.PostDesigner(ctx, tx, pid)
			if errors.Is(err, repository.ErrNotFound) {
				return invalid("Every look must be a look you may show")
			}
			if err != nil {
				return err
			}
			if designer == row.HostDesignerID && designer != "" {
				continue
			}
			in := false
			if row.EventID != nil {
				if in, err = repository.DesignerInLineup(ctx, tx, *row.EventID, designer); err != nil {
					return err
				}
			}
			if !in {
				return invalid("Every look must be a look you may show")
			}
		}
		if err := repository.LiveReplaceLooks(ctx, tx, row.ID, postIDs); err != nil {
			return err
		}
		out, err = repository.LiveLooksOf(ctx, tx, row.ID)
		return err
	})
	if err != nil {
		return nil, err
	}
	s.signLooks(ctx, out)
	return out, nil
}

func (s *Services) signLooks(ctx context.Context, looks []model.LiveLook) {
	for i := range looks {
		looks[i].CoverURL = s.thumb(ctx, looks[i].CoverKey)
	}
}

// LiveLooks is GET /live/{id}/looks: the running order, for anyone the room admits.
func (s *Services) LiveLooks(ctx context.Context, p *Principal, id string) ([]model.LiveLook, error) {
	var out []model.LiveLook
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		row, _, err := s.liveForViewer(ctx, tx, p, id)
		if err != nil {
			return err
		}
		out, err = repository.LiveLooksOf(ctx, tx, row.ID)
		return err
	})
	if err != nil {
		return nil, err
	}
	s.signLooks(ctx, out)
	return out, nil
}

// ShowLiveLook is POST /live/{id}/looks/{look}/show: this look is on the runway now.
func (s *Services) ShowLiveLook(ctx context.Context, p *Principal, id, lookID string) error {
	if !validUUID(lookID) {
		return repository.ErrNotFound
	}
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := s.liveHost(ctx, tx, p, id, true)
		if err != nil {
			return err
		}
		switch row.Status {
		case "live":
		case "ended", "cut":
			return liveEnded()
		default:
			return streamNotReady("The live hasn't started")
		}
		ok, err := repository.LiveShowLook(ctx, tx, row.ID, lookID)
		if err == nil && !ok {
			return repository.ErrNotFound
		}
		return err
	})
	if err == nil {
		_ = s.presence().Publish(ctx, id, map[string]any{"t": "live.look", "live_id": id, "look_id": lookID})
	}
	return err
}

// ── Highlights ──────────────────────────────────────────────────────────

const (
	highlightMinS  = 3
	highlightMaxS  = 90
	autoHighlights = 3
)

type clipRequest struct {
	StreamID    string `json:"stream_id"`
	Action      string `json:"action"`
	HighlightID string `json:"highlight_id"`
	StartS      int    `json:"start_s"`
	EndS        int    `json:"end_s"`
}

func askClip(ctx context.Context, tx pgx.Tx, streamID, highlightID string, startS, endS int) error {
	return repository.EnqueueRequest(ctx, tx, kafka.EventLiveRequested, streamID, highlightID+":clip", clipRequest{
		StreamID: streamID, Action: "clip", HighlightID: highlightID, StartS: startS, EndS: endS})
}

// streamLengthS is how far into the stream the recording runs now.
func (s *Services) streamLengthS(row *repository.LiveRow) int {
	if row.RecordingDuration != nil && *row.RecordingDuration > 0 {
		return *row.RecordingDuration
	}
	if row.StartedAt == nil {
		return 0
	}
	end := s.Now()
	if row.EndedAt != nil {
		end = *row.EndedAt
	}
	return max(0, int(end.Sub(*row.StartedAt).Seconds()))
}

// CreateHighlight is POST /live/{id}/highlights: the host clips [start_s, end_s]
// of the stream, from a live one or an ended one.
func (s *Services) CreateHighlight(ctx context.Context, p *Principal, id string, startS, endS int, caption string) (*model.LiveHighlight, error) {
	caption = strings.TrimSpace(caption)
	if utf8.RuneCountInString(caption) > 500 {
		return nil, invalid("Caption is at most 500 characters")
	}
	if startS < 0 || endS-startS < highlightMinS || endS-startS > highlightMaxS {
		return nil, invalid("A highlight runs 3 to 90 seconds")
	}
	if err := active(p); err != nil {
		return nil, err
	}
	var out *repository.LiveHighlightRow
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := s.liveHost(ctx, tx, p, id, true)
		if err != nil {
			return err
		}
		switch {
		case row.Status == "cut":
			return conflict("recording_unavailable", "This recording isn't available")
		case row.Status != "live" && row.Status != "ended":
			return conflict("live_not_started", "The live hasn't started")
		case endS > s.streamLengthS(row)+2:
			return invalid("The highlight runs past the end of the stream")
		}
		hid, created, err := repository.LiveInsertHighlight(ctx, tx, repository.NewHighlight{StreamID: row.ID, Source: "host", StartS: startS, EndS: endS, Caption: caption})
		if err != nil {
			return err
		}
		if created {
			if err := askClip(ctx, tx, row.ID, hid, startS, endS); err != nil {
				return err
			}
		}
		out, err = repository.LiveHighlightByID(ctx, tx, hid, false)
		return err
	})
	if err != nil {
		return nil, err
	}
	return &out.LiveHighlight, nil
}

// LiveHighlights is GET /live/{id}/highlights (host only).
func (s *Services) LiveHighlights(ctx context.Context, p *Principal, id string) ([]model.LiveHighlight, error) {
	out := []model.LiveHighlight{}
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := s.liveHost(ctx, tx, p, id, false)
		if err != nil {
			return err
		}
		rows, err := repository.LiveHighlightsOf(ctx, tx, row.ID)
		for _, r := range rows {
			out = append(out, r.LiveHighlight)
		}
		return err
	})
	return out, err
}

// DiscardHighlight is DELETE /live/{id}/highlights/{hid}.
func (s *Services) DiscardHighlight(ctx context.Context, p *Principal, id, hid string) error {
	if !validUUID(hid) {
		return repository.ErrNotFound
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := s.liveHost(ctx, tx, p, id, false)
		if err != nil {
			return err
		}
		h, err := repository.LiveHighlightByID(ctx, tx, hid, true)
		if err != nil {
			return err
		}
		if h.StreamID != row.ID {
			return repository.ErrNotFound
		}
		if h.Status == "posted" || h.Status == "posting" {
			return conflict("highlight_posted", "A posted highlight is a reel; delete the reel instead")
		}
		return repository.LiveHighlightDiscard(ctx, tx, hid)
	})
}

// PostHighlight is POST /live/{id}/highlights/{hid}/post: a ready clip becomes a reel.
func (s *Services) PostHighlight(ctx context.Context, p *Principal, id, hid, caption string) (*model.LiveHighlight, error) {
	caption = strings.TrimSpace(caption)
	if utf8.RuneCountInString(caption) > 500 {
		return nil, invalid("Caption is at most 500 characters")
	}
	if !validUUID(hid) {
		return nil, repository.ErrNotFound
	}
	if err := active(p); err != nil {
		return nil, err
	}
	if err := s.require(capability.Reels); err != nil {
		return nil, err
	}
	var out *repository.LiveHighlightRow
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := s.liveHost(ctx, tx, p, id, true)
		if err != nil {
			return err
		}
		h, err := repository.LiveHighlightByID(ctx, tx, hid, true)
		if err != nil {
			return err
		}
		if h.StreamID != row.ID {
			return repository.ErrNotFound
		}
		switch h.Status {
		case "posted":
			out = h
			return nil
		case "ready":
		default:
			return conflict("highlight_not_ready", "The clip isn't ready yet")
		}
		if caption == "" {
			caption = h.Caption
		}
		if caption == "" {
			caption = row.Title
		}
		if err := s.postClip(ctx, tx, row, h, p.AccountID, caption); err != nil {
			return err
		}
		out, err = repository.LiveHighlightByID(ctx, tx, hid, false)
		return err
	})
	if err != nil {
		return nil, err
	}
	return &out.LiveHighlight, nil
}

// postClip writes the reel post of a ready clip and asks for its transcode.
func (s *Services) postClip(ctx context.Context, tx pgx.Tx, row *repository.LiveRow, h *repository.LiveHighlightRow, ownerID, caption string) error {
	dur := (h.EndS - h.StartS) * 1000
	author, err := s.creatorOf(ctx, tx, row)
	if err != nil {
		return err
	}
	post, job, requestID, err := repository.LiveInsertHighlightReel(ctx, tx, author, ownerID, caption, dur, *h.ClipKey)
	if err != nil {
		return err
	}
	if err := repository.LiveHighlightPosted(ctx, tx, h.ID, post); err != nil {
		return err
	}
	return repository.EnqueueRequest(ctx, tx, kafka.EventMediaTranscodeRequested, job, requestID, map[string]any{
		"job_id": job, "post_id": post, "owner_id": ownerID, "purpose": "reel",
		"source": map[string]any{
			"object": map[string]any{"bucket": s.Store.Bucket(), "key": *h.ClipKey, "content_type": "video/mp4"},
			"width":  1080, "height": 1920, "duration_ms": dur,
		},
		"output_prefix": s.Store.Prefix() + "/media/video/" + post + "/",
	})
}

// onClipReady stores the clip the provider cut; an automatic highlight of a
// free stream posts at once, any other waits for the host.
func (s *Services) onClipReady(ctx context.Context, tx pgx.Tx, row *repository.LiveRow, m *liveStateMsg) error {
	if m.Recording == nil || !validUUID(m.HighlightID) || !s.liveObjectOwned(row.ID, m.Recording.Bucket, m.Recording.Key) {
		return nil
	}
	h, err := repository.LiveHighlightByID(ctx, tx, m.HighlightID, true)
	if errors.Is(err, repository.ErrNotFound) || (err == nil && h.StreamID != row.ID) {
		return nil
	}
	if err != nil {
		return err
	}
	if ok, err := repository.LiveHighlightReady(ctx, tx, h.ID, m.Recording.Key); err != nil || !ok {
		return err
	}
	h.ClipKey, h.Status = &m.Recording.Key, "ready"
	facts, err := repository.LiveScaleOf(ctx, tx, []string{row.ID})
	if err != nil {
		return err
	}
	if h.Source != "auto" || facts[row.ID].Access != "free" || s.require(capability.Reels) != nil {
		return nil
	}
	caption := h.Caption
	if caption == "" {
		caption = row.Title
	}
	return s.postClip(ctx, tx, row, h, row.HostAccountID, caption)
}

// Highlight is a window of a stream and how strongly the room reacted in it.
type Highlight struct{ StartS, EndS, Score int }

// PickHighlights picks the strongest minutes of the pulses: reactions and
// comments count most, a rising audience a little. Windows start 15 seconds
// before the minute and never overlap; a stream with no activity has none.
func PickHighlights(pulses []repository.LivePulse, lengthS, n int) []Highlight {
	type scored struct{ minute, score int }
	var list []scored
	prev := 0
	for _, p := range pulses {
		score := p.Reactions*2 + p.Comments*3 + max(0, p.Viewers-prev)/10
		prev = p.Viewers
		if p.Reactions+p.Comments > 0 {
			list = append(list, scored{p.Minute, score})
		}
	}
	sort.Slice(list, func(i, j int) bool {
		if list[i].score != list[j].score {
			return list[i].score > list[j].score
		}
		return list[i].minute < list[j].minute
	})
	var out []Highlight
	for _, c := range list {
		start := max(0, c.minute*60-15)
		end := min(start+45, lengthS)
		if end-start < 10 {
			continue
		}
		overlaps := false
		for _, h := range out {
			if start < h.EndS && h.StartS < end {
				overlaps = true
			}
		}
		if overlaps {
			continue
		}
		out = append(out, Highlight{start, end, c.score})
		if len(out) == n {
			break
		}
	}
	return out
}

// afterRecording asks for the automatic highlights of a stream whose recording just arrived.
func (s *Services) afterRecording(ctx context.Context, tx pgx.Tx, row *repository.LiveRow, lengthS int) error {
	facts, err := repository.LiveScaleOf(ctx, tx, []string{row.ID})
	if err != nil || !facts[row.ID].AutoHighlights || row.Status != "ended" {
		return err
	}
	pulses, err := repository.LivePulses(ctx, tx, row.ID)
	if err != nil {
		return err
	}
	for _, h := range PickHighlights(pulses, lengthS, autoHighlights) {
		hid, created, err := repository.LiveInsertHighlight(ctx, tx, repository.NewHighlight{StreamID: row.ID, Source: "auto", StartS: h.StartS, EndS: h.EndS, Score: h.Score})
		if err != nil {
			return err
		}
		if created {
			if err := askClip(ctx, tx, row.ID, hid, h.StartS, h.EndS); err != nil {
				return err
			}
		}
	}
	return nil
}

// livePulse writes the minute a live stream is in: viewers now, the reactions
// and comments since the last minute.
func (s *Services) livePulse(ctx context.Context, tx pgx.Tx, id string) error {
	row, err := repository.LiveByID(ctx, tx, "", id, false)
	if err != nil || row.StartedAt == nil || row.Status != "live" {
		return err
	}
	now := s.Now()
	viewers, _ := s.presence().Count(ctx, id)
	total := 0
	if totals, err := s.presence().Reactions(ctx, id); err == nil {
		for _, n := range totals {
			total += n
		}
	}
	var before int
	if err := tx.QueryRow(ctx, `SELECT coalesce(sum(reactions), 0) FROM live_pulse WHERE stream_id = $1`, id).Scan(&before); err != nil {
		return err
	}
	comments, err := repository.LiveCommentsSince(ctx, tx, id, now.Add(-time.Minute))
	if err != nil {
		return err
	}
	return repository.LiveWritePulse(ctx, tx, id, repository.LivePulse{
		Minute: max(0, int(now.Sub(*row.StartedAt).Minutes())), Viewers: viewers, Reactions: max(0, total-before), Comments: comments})
}

// forbid keeps the net/http import honest for status checks in tests.
var _ = http.StatusForbidden

// creatorOf is the profile a stream's reels are authored under: the designer
// host's, or the organiser host's own account, which gets one on its first reel.
func (s *Services) creatorOf(ctx context.Context, tx pgx.Tx, row *repository.LiveRow) (string, error) {
	if row.HostDesignerID != "" {
		return row.HostDesignerID, nil
	}
	return repository.EnsureCreatorProfile(ctx, tx, row.HostAccountID)
}
