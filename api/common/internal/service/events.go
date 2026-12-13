package service

import (
	"context"
	"errors"
	"fmt"
	"net/url"
	"regexp"
	"slices"
	"strings"
	"time"
	_ "time/tzdata" // the runtime image has no zoneinfo
	"unicode"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

const eventCreatesPerDay = 10

var eventKinds = map[string]bool{"runway_show": true, "fashion_week": true, "launch": true, "popup": true, "workshop": true}

// ── Covers ──────────────────────────────────────────────────────────────

// coverMove is an uploaded cover on its way from tmp/ to media/. The object
// copy holds no connection; the media row is confirmed in the transaction
// that saves the row pointing at it.
type coverMove struct{ mediaID, src, dst, refused string }

const coverRefused = "cover_media_id must be an image you uploaded for this"

// prepareCover checks the media is the caller's, of the right kind and still
// in tmp/, then copies the object.
func (s *Services) prepareCover(ctx context.Context, p *Principal, mediaID, kind string) (*coverMove, error) {
	var m *repository.MediaRow
	if err := s.as(ctx, p, func(tx pgx.Tx) (err error) { m, err = coverMedia(ctx, tx, p, mediaID, kind); return err }); err != nil {
		return nil, err
	}
	c := &coverMove{mediaID: mediaID, src: m.Key, dst: fmt.Sprintf("%s/media/covers/%s.jpg", s.Store.Prefix(), mediaID), refused: coverRefused}
	if err := s.Store.Copy(ctx, c.src, c.dst); err != nil {
		return nil, err
	}
	return c, nil
}

func coverMedia(ctx context.Context, tx pgx.Tx, p *Principal, mediaID, kind string) (*repository.MediaRow, error) {
	rows, err := repository.GetMedia(ctx, tx, []string{mediaID})
	if err != nil {
		return nil, err
	}
	if len(rows) != 1 || rows[0].AccountID != p.AccountID || rows[0].Kind != kind || rows[0].Stage != "tmp" {
		return nil, invalid(coverRefused)
	}
	return &rows[0], nil
}

// confirm re-checks the media in the writing transaction and marks it used.
func (c *coverMove) confirm(ctx context.Context, tx pgx.Tx) error {
	var stage string
	if err := tx.QueryRow(ctx, `SELECT stage FROM media WHERE id = $1 FOR UPDATE`, c.mediaID).Scan(&stage); err != nil {
		return err
	}
	if stage != "tmp" {
		return invalid(c.refused)
	}
	return repository.ConfirmMedia(ctx, tx, c.mediaID, c.dst)
}

// finish deletes the tmp object once the cover is in use.
func (c *coverMove) finish(ctx context.Context, s *Services) { _ = s.Store.Delete(ctx, c.src) }

// ── Who may see and edit an event ───────────────────────────────────────

// ownsEvent is the host of a designer's event, or the staff member who made a staff event.
func ownsEvent(e *model.Event, p *Principal) bool {
	if p == nil {
		return false
	}
	if e.HostAccountID != nil {
		return *e.HostAccountID == p.AccountID
	}
	return e.CreatedBy != nil && *e.CreatedBy == p.AccountID
}

// eventSeenBy applies the page rule: a draft or hidden event is for its host
// and staff; a published or cancelled one is for everyone but a blocked pair
// and when the host is suspended.
func eventSeenBy(ctx context.Context, tx pgx.Tx, e *model.Event, p *Principal) error {
	if ownsEvent(e, p) || (p != nil && p.IsStaff) {
		return nil
	}
	if e.Status == "draft" || e.Hidden || e.HostSuspended {
		return repository.ErrNotFound
	}
	if p != nil && e.HostAccountID != nil {
		return hidden(repository.Blocked(ctx, tx, p.AccountID, *e.HostAccountID))
	}
	return nil
}

func viewerID(p *Principal) string {
	if p == nil {
		return ""
	}
	return p.AccountID
}

// readTx runs fn as the caller, or as the system for an anonymous reader (the
// reads it makes are public).
func (s *Services) readTx(ctx context.Context, p *Principal, fn func(pgx.Tx) error) error {
	if p == nil {
		return s.DB.AsSystem(ctx, fn)
	}
	return s.as(ctx, p, fn)
}

// loadEvent reads an event the caller may see.
func (s *Services) loadEvent(ctx context.Context, tx pgx.Tx, p *Principal, id string, lock bool) (*model.Event, error) {
	if !validUUID(id) {
		return nil, repository.ErrNotFound
	}
	e, err := repository.EventByID(ctx, tx, viewerID(p), id, lock)
	if err != nil {
		return nil, err
	}
	return e, eventSeenBy(ctx, tx, e, p)
}

// decorateEvents adds the ticket summary, the lineup and the reader's invite, inside the reading transaction.
func (s *Services) decorateEvents(ctx context.Context, tx pgx.Tx, p *Principal, events ...*model.Event) error {
	ids := make([]string, len(events))
	for i, e := range events {
		ids[i] = e.ID
	}
	extras, err := repository.EventExtras(ctx, tx, viewerID(p), ids)
	if err != nil {
		return err
	}
	for _, e := range events {
		x := extras[e.ID]
		e.Ticketing, e.Lineup, e.MyInvite = x.Ticketing, x.Lineup, x.MyInvite
		e.IsHost = ownsEvent(e, p)
		e.CanSeeGuestList = e.IsHost || (e.GuestListVisible && e.Holds)
	}
	return nil
}

func decorateList(ctx context.Context, s *Services, tx pgx.Tx, p *Principal, list []model.Event) error {
	ptrs := make([]*model.Event, len(list))
	for i := range list {
		ptrs[i] = &list[i]
	}
	return s.decorateEvents(ctx, tx, p, ptrs...)
}

func (s *Services) eventOut(ctx context.Context, events ...model.Event) []model.Event {
	for i := range events {
		events[i].CoverURL = s.thumb(ctx, events[i].CoverKey)
	}
	return events
}

func (s *Services) eventOne(ctx context.Context, e *model.Event) *model.Event {
	return &s.eventOut(ctx, *e)[0]
}

// ── Reading ─────────────────────────────────────────────────────────────

// EventFilter is GET /events.
type EventQuery struct {
	From, To    *time.Time
	FashionWeek string
	City        string
	Q           string
	// Mine lists the caller's own events in every status.
	Mine bool
}

func (s *Services) Events(ctx context.Context, p *Principal, q EventQuery, pg Paging) (any, error) {
	var list []model.Event
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		if q.Mine {
			if list, err = repository.EventsMine(ctx, tx, p.AccountID, p.IsStaff, pg.Offset, pg.Limit+1); err != nil {
				return err
			}
			return decorateList(ctx, s, tx, p, list)
		}
		list, err = repository.EventList(ctx, tx, p.AccountID, s.Now(), repository.EventFilter{From: q.From, To: q.To,
			FashionWeek: strings.TrimSpace(q.FashionWeek), City: strings.TrimSpace(q.City), Q: strings.TrimSpace(q.Q)}, pg.Offset, pg.Limit+1)
		if err != nil {
			return err
		}
		return decorateList(ctx, s, tx, p, list)
	})
	if err != nil {
		return nil, err
	}
	out := page(list, pg)
	s.eventOut(ctx, out.Items...)
	return out, nil
}

// Event is GET /events/{id}; p is nil for a reader who did not sign in.
func (s *Services) Event(ctx context.Context, p *Principal, id string) (*model.Event, error) {
	var e *model.Event
	err := s.readTx(ctx, p, func(tx pgx.Tx) (err error) {
		if e, err = s.loadEvent(ctx, tx, p, id, false); err != nil {
			return err
		}
		e.IsHost = ownsEvent(e, p)
		if p != nil && !e.IsHost && e.HostAccountID != nil {
			if e.HostFollowed, err = repository.FollowsAccount(ctx, tx, p.AccountID, *e.HostAccountID); err != nil {
				return err
			}
		}
		return s.decorateEvents(ctx, tx, p, e)
	})
	if err != nil {
		return nil, err
	}
	return s.eventOne(ctx, e), nil
}

// EventCalendar is GET /events/{id}.ics.
func (s *Services) EventCalendar(ctx context.Context, p *Principal, id string) (string, error) {
	e, err := s.Event(ctx, p, id)
	if err != nil {
		return "", err
	}
	return icsOf(e, s.Now()), nil
}

// lineBreak is a character some calendar readers split a line on: a control
// (CR, LF, NEL and the rest of C0 and C1) or a Unicode line or paragraph separator.
func lineBreak(r rune) bool {
	return unicode.IsControl(r) || unicode.Is(unicode.Zl, r) || unicode.Is(unicode.Zp, r)
}

// icsEscape makes a value safe inside one content line: every kind of line
// break (CRLF, LF, a lone CR, U+2028 and U+2029) becomes the escaped \n, so a
// value can never start a new calendar field, and other controls are dropped.
func icsEscape(s string) string {
	escaped := strings.NewReplacer(`\`, `\\`, ";", `\;`, ",", `\,`, "\r\n", `\n`, "\n", `\n`, "\r", `\n`,
		"\u2028", `\n`, "\u2029", `\n`).Replace(s)
	return strings.Map(func(r rune) rune {
		if lineBreak(r) {
			return -1
		}
		return r
	}, escaped)
}

// hasControl reports a control or line-separator character; a description may carry line breaks and tabs.
func hasControl(s string, allowBreaks bool) bool {
	for _, r := range s {
		if allowBreaks && (r == '\n' || r == '\r' || r == '\t') {
			continue
		}
		if lineBreak(r) {
			return true
		}
	}
	return false
}

// icsFold wraps a content line at 75 octets (RFC 5545 §3.1).
func icsFold(line string) string {
	var b strings.Builder
	n := 0
	for _, r := range line {
		w := utf8.RuneLen(r)
		if n+w > 75 {
			b.WriteString("\r\n ")
			n = 1
		}
		b.WriteRune(r)
		n += w
	}
	return b.String()
}

func icsOf(e *model.Event, now time.Time) string {
	const stamp = "20060102T150405Z"
	lines := []string{"BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Apparule//Events//EN", "CALSCALE:GREGORIAN", "METHOD:PUBLISH", "BEGIN:VEVENT",
		"UID:" + e.ID + "@apparule", "DTSTAMP:" + now.UTC().Format(stamp),
		"DTSTART:" + e.StartsAt.UTC().Format(stamp), "DTEND:" + e.EndsAt.UTC().Format(stamp),
		"SUMMARY:" + icsEscape(e.Title)}
	if e.Description != "" {
		lines = append(lines, "DESCRIPTION:"+icsEscape(e.Description))
	}
	switch {
	case e.Venue != nil:
		lines = append(lines, "LOCATION:"+icsEscape(strings.Join([]string{e.Venue.Name, e.Venue.City, e.Venue.Country}, ", ")))
	case e.Online:
		lines = append(lines, "LOCATION:Online")
	}
	lines = append(lines, "URL:/e/"+e.ID)
	if e.Status == "cancelled" {
		lines = append(lines, "STATUS:CANCELLED")
	} else {
		lines = append(lines, "STATUS:CONFIRMED")
	}
	lines = append(lines, "END:VEVENT", "END:VCALENDAR")
	for i := range lines {
		lines[i] = icsFold(lines[i])
	}
	return strings.Join(lines, "\r\n") + "\r\n"
}

// ── Writing ─────────────────────────────────────────────────────────────

// EventInput is the body of POST and PATCH /events. Has lists the keys the
// body carried, so a PATCH changes only those (and `venue: null` clears it).
type EventInput struct {
	Kind         string
	Title        string
	Description  string
	StartsAt     time.Time
	EndsAt       time.Time
	Timezone     string
	Venue        *model.EventVenue
	Online       bool
	FashionWeek  string
	CoverMediaID string
	Status       string
	// GuestListVisible shows who is coming to people who hold a ticket or an RSVP; off unless set.
	GuestListVisible bool
	Has              map[string]bool
}

func (in EventInput) has(k string) bool { return in.Has[k] }

func eventStaffOrDesigner(p *Principal) error {
	if p.DesignerID == nil && !p.IsOrganiser() && !p.IsStaff {
		return forbiddenReason("organiser_required", "Events are for organiser and designer accounts", nil)
	}
	return nil
}

func (s *Services) CreateEvent(ctx context.Context, p *Principal, key string, in EventInput) (*model.Event, error) {
	return Idempotent(ctx, s, p, "events.create", key, in, func() (*model.Event, error) { return s.createEvent(ctx, p, in) })
}

func (s *Services) createEvent(ctx context.Context, p *Principal, in EventInput) (*model.Event, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if err := eventStaffOrDesigner(p); err != nil {
		return nil, err
	}
	for _, k := range []string{"kind", "title", "starts_at", "ends_at", "timezone"} {
		if !in.has(k) {
			return nil, invalid(k + " is required")
		}
	}
	w := repository.EventWrite{CreatedBy: p.AccountID, Kind: in.Kind, Title: strings.TrimSpace(in.Title), Description: strings.TrimSpace(in.Description),
		StartsAt: in.StartsAt, EndsAt: in.EndsAt, Timezone: in.Timezone, Venue: in.Venue, Online: in.Online, Status: "draft", GuestListVisible: in.GuestListVisible}
	switch {
	case p.DesignerID != nil:
		w.HostDesignerID = p.DesignerID
	case p.IsOrganiser():
		w.HostOrganiserID = &p.AccountID
	}
	if err := s.validateEvent(&w, true); err != nil {
		return nil, err
	}
	var cover *coverMove
	var err error
	if in.CoverMediaID != "" {
		if !validUUID(in.CoverMediaID) {
			return nil, invalid("cover_media_id must be an image you uploaded for this")
		}
		if cover, err = s.prepareCover(ctx, p, in.CoverMediaID, "event_cover"); err != nil {
			return nil, err
		}
		w.CoverMediaID = &in.CoverMediaID
	}
	var out *model.Event
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		if err := s.checkEventWrite(ctx, tx, p, &w, in); err != nil {
			return err
		}
		n, err := repository.CountEventsCreatedSince(ctx, tx, p.AccountID, s.Now().Add(-24*time.Hour))
		if err != nil {
			return err
		}
		if n >= eventCreatesPerDay {
			return rateLimited(time.Hour, "You've created the most events for today")
		}
		if cover != nil {
			if err := cover.confirm(ctx, tx); err != nil {
				return err
			}
		}
		id, err := repository.InsertEvent(ctx, tx, w)
		if err != nil {
			return err
		}
		if out, err = repository.EventByID(ctx, tx, p.AccountID, id, false); err != nil {
			return err
		}
		return s.decorateEvents(ctx, tx, p, out)
	})
	if err != nil {
		if cover != nil {
			s.dropUnreferenced(ctx, cover.dst)
		}
		return nil, err
	}
	if cover != nil {
		cover.finish(ctx, s)
		out.CoverKey = &cover.dst
	}
	return s.eventOne(ctx, out), nil
}

var tzNameRe = regexp.MustCompile(`^[A-Za-z_]+(/[A-Za-z0-9_+\-]+)*$`)

// validateEvent checks the fields of a write; creating also refuses a past start.
func (s *Services) validateEvent(w *repository.EventWrite, creating bool) error {
	if !eventKinds[w.Kind] {
		return invalid("kind must be runway_show, fashion_week, launch, popup or workshop")
	}
	if n := utf8.RuneCountInString(w.Title); n < 1 || n > 120 {
		return invalid("Title must be 1-120 characters")
	}
	if utf8.RuneCountInString(w.Description) > 2000 {
		return invalid("Description is at most 2000 characters")
	}
	if hasControl(w.Title, false) || hasControl(w.Description, true) {
		return invalid("Title and description can't hold control characters")
	}
	if !tzNameRe.MatchString(w.Timezone) {
		return invalid("timezone must be an IANA name such as Africa/Lagos")
	}
	if _, err := time.LoadLocation(w.Timezone); err != nil {
		return invalid("timezone must be an IANA name such as Africa/Lagos")
	}
	if !w.EndsAt.After(w.StartsAt) {
		return invalid("ends_at must be after starts_at")
	}
	if w.Venue != nil {
		w.Venue.Name, w.Venue.City, w.Venue.Country = strings.TrimSpace(w.Venue.Name), strings.TrimSpace(w.Venue.City), strings.TrimSpace(w.Venue.Country)
		if w.Venue.Name == "" || w.Venue.City == "" || w.Venue.Country == "" {
			return invalid("venue needs a name, city and country")
		}
		if hasControl(w.Venue.Name, false) || hasControl(w.Venue.City, false) || hasControl(w.Venue.Country, false) {
			return invalid("venue can't hold control characters")
		}
		if _, ok := country(w.Venue.Country); !ok {
			return invalid("venue country must be a country")
		}
	}
	if w.Venue == nil && !w.Online {
		return invalid("An event needs a venue or to be online")
	}
	if creating && w.StartsAt.Before(s.Now()) {
		return &Error{Status: 422, Code: "event_in_past", Message: "Pick a time in the future"}
	}
	return nil
}

// checkEventWrite runs the rules that read the database: the host's age band
// (a minor sets no venue, D72) and the fashion week.
func (s *Services) checkEventWrite(ctx context.Context, tx pgx.Tx, p *Principal, w *repository.EventWrite, in EventInput) error {
	if w.HostOrganiserID != nil {
		band, err := repository.AgeBand(ctx, tx, *w.HostOrganiserID)
		if err != nil {
			return err
		}
		if band != "18_plus" {
			return forbiddenReason("age_band", "Organiser events are for accounts aged 18 and over", nil)
		}
	}
	if w.Venue != nil && w.HostDesignerID != nil { // a staff event has no host to be a minor
		host, err := repository.DesignerByID(ctx, tx, *w.HostDesignerID)
		if err != nil {
			return err
		}
		band, err := repository.AgeBand(ctx, tx, host.AccountID)
		if err != nil {
			return err
		}
		if band != "18_plus" {
			return forbiddenReason("age_band", "Events by accounts under 18 can't set a venue", nil)
		}
	}
	if in.has("fashion_week") {
		w.FashionWeekID = nil
		if in.FashionWeek != "" {
			fw, err := repository.FashionWeekBySlug(ctx, tx, in.FashionWeek)
			if errors.Is(err, repository.ErrNotFound) {
				return invalid("fashion_week isn't a known fashion week")
			}
			if err != nil {
				return err
			}
			w.FashionWeekID = &fw.ID
		}
	}
	return nil
}

// UpdateEvent is PATCH /events/{id}: the host or staff.
func (s *Services) UpdateEvent(ctx context.Context, p *Principal, id string, in EventInput) (*model.Event, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	var cover *coverMove
	if in.has("cover_media_id") && in.CoverMediaID != "" {
		if !validUUID(in.CoverMediaID) {
			return nil, invalid("cover_media_id must be an image you uploaded for this")
		}
		if err := s.as(ctx, p, func(tx pgx.Tx) error {
			e, err := s.loadEvent(ctx, tx, p, id, false)
			if err != nil {
				return err
			}
			if !ownsEvent(e, p) && !p.IsStaff {
				return repository.ErrNotFound
			}
			_, err = coverMedia(ctx, tx, p, in.CoverMediaID, "event_cover")
			return err
		}); err != nil {
			return nil, err
		}
		var err error
		if cover, err = s.prepareCover(ctx, p, in.CoverMediaID, "event_cover"); err != nil {
			return nil, err
		}
	}
	var out *model.Event
	var oldCover *string
	var notifyCancel bool
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		e, err := s.loadEvent(ctx, tx, p, id, true)
		if err != nil {
			return err
		}
		if !ownsEvent(e, p) && !p.IsStaff {
			return repository.ErrNotFound
		}
		if e.Status == "cancelled" {
			return conflict("event_cancelled", "This event was cancelled")
		}
		w := repository.EventWrite{Kind: e.Kind, Title: e.Title, Description: e.Description, StartsAt: e.StartsAt, EndsAt: e.EndsAt,
			Timezone: e.Timezone, Venue: e.Venue, Online: e.Online, Status: e.Status, GuestListVisible: e.GuestListVisible}
		if e.HostAccountID != nil {
			host, err := repository.DesignerByAccount(ctx, tx, *e.HostAccountID)
			switch {
			case errors.Is(err, repository.ErrNotFound):
				w.HostOrganiserID = e.HostAccountID
			case err != nil:
				return err
			default:
				w.HostDesignerID = &host.ID
			}
		}
		if e.FashionWeek != nil {
			w.FashionWeekID = &e.FashionWeek.ID
		}
		if w.CoverMediaID, err = repository.EventCoverMedia(ctx, tx, e.ID); err != nil {
			return err
		}
		oldCover = w.CoverMediaID
		datesMoved := false
		if in.has("kind") {
			w.Kind = in.Kind
		}
		if in.has("title") {
			w.Title = strings.TrimSpace(in.Title)
		}
		if in.has("description") {
			w.Description = strings.TrimSpace(in.Description)
		}
		if in.has("starts_at") {
			datesMoved = datesMoved || !w.StartsAt.Equal(in.StartsAt)
			w.StartsAt = in.StartsAt
		}
		if in.has("ends_at") {
			datesMoved = datesMoved || !w.EndsAt.Equal(in.EndsAt)
			w.EndsAt = in.EndsAt
		}
		if in.has("timezone") {
			w.Timezone = in.Timezone
		}
		if in.has("venue") {
			w.Venue = in.Venue
		}
		if in.has("online") {
			w.Online = in.Online
		}
		if in.has("guest_list_visible") {
			w.GuestListVisible = in.GuestListVisible
		}
		if in.has("cover_media_id") {
			w.CoverMediaID = nil
			if in.CoverMediaID != "" {
				w.CoverMediaID = &in.CoverMediaID
			}
		}
		publishing := false
		if in.has("status") {
			switch in.Status {
			case "published", "cancelled":
				publishing = in.Status == "published" && e.Status == "draft"
				notifyCancel = in.Status == "cancelled" && e.Status == "published"
				w.Status = in.Status
			default:
				return invalid("status must be published or cancelled")
			}
		}
		if err := s.validateEvent(&w, false); err != nil {
			return err
		}
		if (datesMoved || publishing) && w.Status != "cancelled" && w.StartsAt.Before(s.Now()) {
			return &Error{Status: 422, Code: "event_in_past", Message: "Pick a time in the future"}
		}
		if err := s.checkEventWrite(ctx, tx, p, &w, in); err != nil {
			return err
		}
		if cover != nil && w.CoverMediaID != nil && *w.CoverMediaID == in.CoverMediaID {
			if err := cover.confirm(ctx, tx); err != nil {
				return err
			}
		}
		if err := repository.UpdateEvent(ctx, tx, e.ID, w); err != nil {
			return err
		}
		if notifyCancel {
			if err := s.notifyCancelled(ctx, tx, e); err != nil {
				return err
			}
		}
		if out, err = repository.EventByID(ctx, tx, p.AccountID, e.ID, false); err != nil {
			return err
		}
		return s.decorateEvents(ctx, tx, p, out)
	})
	if err != nil {
		if cover != nil {
			s.dropUnreferenced(ctx, cover.dst)
		}
		return nil, err
	}
	_ = oldCover
	if cover != nil {
		cover.finish(ctx, s)
		out.CoverKey = &cover.dst
	}
	return s.eventOne(ctx, out), nil
}

// notifyCancelled tells every RSVP once that the event was cancelled; a
// cancelled event cannot change again, so the notice cannot repeat.
func (s *Services) notifyCancelled(ctx context.Context, tx pgx.Tx, e *model.Event) error {
	accounts, err := repository.EventRsvpAccounts(ctx, tx, e.ID, false)
	if err != nil {
		return err
	}
	var actor *model.Actor
	if e.Host != nil {
		actor = &model.Actor{Username: e.Host.Username, AvatarURL: e.Host.AvatarURL, AccountID: e.Host.ID}
	}
	for _, a := range accounts {
		if err := notify(ctx, tx, note{To: a, Kind: "event_reminder", PayloadRef: e.ID, RefKind: "event", Msg: say("n.event_cancelled", "event", e.Title), Params: eventParams(e.Title, "today"), Actor: actor}); err != nil {
			return err
		}
	}
	return nil
}

// DeleteEvent is DELETE /events/{id}, only while a draft.
func (s *Services) DeleteEvent(ctx context.Context, p *Principal, id string) error {
	return s.as(ctx, p, func(tx pgx.Tx) error {
		e, err := s.loadEvent(ctx, tx, p, id, true)
		if err != nil {
			return err
		}
		if !ownsEvent(e, p) && !p.IsStaff {
			return repository.ErrNotFound
		}
		if e.Status != "draft" {
			return conflict("event_not_draft", "Only a draft can be deleted")
		}
		return repository.DeleteEvent(ctx, tx, e.ID)
	})
}

// ── RSVPs ───────────────────────────────────────────────────────────────

// SetRsvp is POST /events/{id}/rsvp; asking again changes the state or the reminder.
func (s *Services) SetRsvp(ctx context.Context, p *Principal, id, state string, remind *bool) (*model.Event, error) {
	if state != "going" && state != "interested" {
		return nil, invalid("state must be going or interested")
	}
	if err := active(p); err != nil {
		return nil, err
	}
	var out *model.Event
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		e, err := s.loadEvent(ctx, tx, p, id, false)
		if err != nil {
			return err
		}
		switch {
		case e.Status == "cancelled":
			return conflict("event_cancelled", "This event was cancelled")
		case e.Status != "published":
			return repository.ErrNotFound
		case !e.EndsAt.After(s.Now()):
			return conflict("event_ended", "This event has ended")
		}
		want := true
		if remind != nil {
			want = *remind
		} else if e.MyRsvp != nil {
			want = e.MyRsvp.Remind
		}
		if err := repository.EventRsvpSet(ctx, tx, e.ID, p.AccountID, state, want); err != nil {
			return err
		}
		out, err = repository.EventByID(ctx, tx, p.AccountID, e.ID, false)
		return err
	})
	if err != nil {
		return nil, err
	}
	return s.eventOne(ctx, out), nil
}

// ClearRsvp is DELETE /events/{id}/rsvp; removing one that is not there is fine.
func (s *Services) ClearRsvp(ctx context.Context, p *Principal, id string) error {
	return s.as(ctx, p, func(tx pgx.Tx) error {
		e, err := s.loadEvent(ctx, tx, p, id, false)
		if err != nil {
			return err
		}
		return repository.EventRsvpClear(ctx, tx, e.ID, p.AccountID)
	})
}

// Attendees is GET /events/{id}/attendees?state=going|interested: the guest list. The host reads all of it;
// someone who holds a ticket or an RSVP reads names and avatars of those who chose to appear, when the host turned the list on.
func (s *Services) Attendees(ctx context.Context, p *Principal, id, state string, pg Paging) (any, error) {
	switch state {
	case "":
		state = "going"
	case "going", "interested":
	default:
		return nil, invalid("state must be going or interested")
	}
	var e *model.Event
	if err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		if e, err = s.loadEvent(ctx, tx, p, id, false); err != nil {
			return err
		}
		if !ownsEvent(e, p) && !(e.GuestListVisible && e.Holds && e.Status != "draft") {
			return repository.ErrNotFound
		}
		return nil
	}); err != nil {
		return nil, err
	}
	var list []model.Attendee
	// Other people's RSVP rows are read by the system after the reader is known.
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		if !ownsEvent(e, p) {
			list, err = repository.EventGuests(ctx, tx, e.ID, p.AccountID, state, pg.Offset, pg.Limit+1)
			return err
		}
		host := ""
		if e.HostAccountID != nil {
			host = *e.HostAccountID
		}
		list, err = repository.EventAttendees(ctx, tx, e.ID, host, state, pg.Offset, pg.Limit+1)
		return err
	})
	return page(list, pg), err
}

// ── Reminders ───────────────────────────────────────────────────────────

// EventReminders is the event_reminders job, every 5 minutes: 24 hours and 15
// minutes before the start, to people who asked to be reminded, once per
// person and moment. (The "live" moment goes out when the stream starts.)
func (s *Services) EventReminders(ctx context.Context) error {
	now := s.Now()
	var errs []error
	for _, w := range []struct {
		moment   string
		from, to time.Time
	}{
		{"t_24h", now.Add(23 * time.Hour), now.Add(24 * time.Hour)},
		{"t_15m", now, now.Add(15 * time.Minute)},
	} {
		var due []model.Event
		if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
			due, err = repository.EventRemindersDue(ctx, tx, w.from, w.to)
			return err
		}); err != nil {
			errs = append(errs, err)
			continue
		}
		for i := range due {
			e := due[i]
			if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error { return s.remind(ctx, tx, &e, w.moment, now) }); err != nil {
				errs = append(errs, fmt.Errorf("event %s %s: %w", e.ID, w.moment, err))
			}
		}
	}
	return errors.Join(errs...)
}

func (s *Services) remind(ctx context.Context, tx pgx.Tx, e *model.Event, moment string, now time.Time) error {
	accounts, err := repository.EventRsvpAccounts(ctx, tx, e.ID, true)
	if err != nil {
		return err
	}
	text, when := say("n.event_starts_15", "event", e.Title), "today"
	if moment == "t_24h" {
		key := startsKey(e, now)
		text = say(key, "event", e.Title)
		if key == "n.event_starts_tomorrow" {
			when = "tomorrow"
		}
	}
	var actor *model.Actor
	if e.Host != nil {
		actor = &model.Actor{Username: e.Host.Username, AvatarURL: e.Host.AvatarURL, AccountID: e.Host.ID}
	}
	for _, a := range accounts {
		first, err := repository.EventReminderClaim(ctx, tx, e.ID, a, moment)
		if err != nil {
			return err
		}
		if first {
			if err := notify(ctx, tx, note{To: a, Kind: "event_reminder", PayloadRef: e.ID, RefKind: "event", Msg: text, Params: eventParams(e.Title, when), Actor: actor}); err != nil {
				return err
			}
		}
	}
	return nil
}

// eventParams is what an event reminder's row is laid out from: the event, whose title leads the row in any language, and
// the day it starts (today or tomorrow), which its date tile shows.
func eventParams(title, when string) map[string]string {
	return map[string]string{"event": title, "when": when}
}

// startsKey is the catalog key of the reminder, computed from the clock in the event's own timezone: "starts
// tomorrow" when the start is on the next calendar day there.
func startsKey(e *model.Event, now time.Time) string {
	loc, err := time.LoadLocation(e.Timezone)
	if err != nil {
		return "n.event_starts_24h"
	}
	y1, m1, d1 := now.In(loc).Date()
	y2, m2, d2 := e.StartsAt.In(loc).Date()
	days := int(time.Date(y2, m2, d2, 0, 0, 0, 0, time.UTC).Sub(time.Date(y1, m1, d1, 0, 0, 0, 0, time.UTC)).Hours() / 24)
	switch days {
	case 0:
		return "n.event_starts_today"
	case 1:
		return "n.event_starts_tomorrow"
	}
	return "n.event_starts_24h"
}

// ── Fashion weeks ───────────────────────────────────────────────────────

func (s *Services) FashionWeeks(ctx context.Context, p *Principal, pg Paging) (any, error) {
	var list []model.FashionWeek
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		list, err = repository.FashionWeeks(ctx, tx, s.Now().UTC(), pg.Offset, pg.Limit+1)
		return err
	})
	for i := range list {
		list[i].CoverURL = s.thumb(ctx, list[i].CoverKey)
	}
	return page(list, pg), err
}

// FashionWeek is GET /fashion-weeks/{slug} with the week's published events, soonest first.
func (s *Services) FashionWeek(ctx context.Context, p *Principal, slug string) (*model.FashionWeek, error) {
	var w *model.FashionWeek
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		var err error
		if w, err = repository.FashionWeekBySlug(ctx, tx, slug); err != nil {
			return err
		}
		if w.Events, err = repository.EventsOfWeek(ctx, tx, viewerID(p), w.ID); err != nil {
			return err
		}
		if w.Pictures, err = repository.FashionWeekPictures(ctx, tx, w.ID); err != nil {
			return err
		}
		w.EventCount = len(w.Events)
		for _, e := range w.Events {
			if e.Live != nil {
				w.RunwayCount++
			}
		}
		return decorateList(ctx, s, tx, p, w.Events)
	})
	if err != nil {
		return nil, err
	}
	s.eventOut(ctx, w.Events...)
	w.CoverURL = s.thumb(ctx, w.CoverKey)
	s.signPictures(ctx, w.Pictures)
	return w, nil
}

func (s *Services) signPictures(ctx context.Context, pics []model.FashionWeekPicture) {
	for i := range pics {
		if u := s.thumb(ctx, &pics[i].Key); u != nil {
			pics[i].URL = *u
		}
	}
}

func validPictureKind(kind string) bool { return slices.Contains(model.FashionWeekPictureKinds, kind) }

// SetFashionWeekPicture is PUT /staff/fashion-weeks/{id}/pictures/{kind}: an event_cover upload fills one slot of the strip.
func (s *Services) SetFashionWeekPicture(ctx context.Context, p *Principal, id, kind, mediaID string) (*model.FashionWeek, error) {
	if err := requireStaff(p); err != nil {
		return nil, err
	}
	if !validUUID(id) || !validPictureKind(kind) {
		return nil, repository.ErrNotFound
	}
	if !validUUID(mediaID) {
		return nil, invalid("media_id must be an image you uploaded for this")
	}
	pic, err := s.prepareCover(ctx, p, mediaID, "event_cover")
	if err != nil {
		return nil, err
	}
	var out *model.FashionWeek
	err = s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		if _, err := repository.FashionWeekByID(ctx, tx, id); err != nil {
			return err
		}
		if err := pic.confirm(ctx, tx); err != nil {
			return err
		}
		if err := repository.SetFashionWeekPicture(ctx, tx, id, kind, pic.dst); err != nil {
			return err
		}
		out, err = s.weekWithPictures(ctx, tx, id)
		return err
	})
	if err != nil {
		s.dropUnreferenced(ctx, pic.dst)
		return nil, err
	}
	pic.finish(ctx, s)
	return s.weekPicturesOut(ctx, out), nil
}

// ClearFashionWeekPicture is DELETE /staff/fashion-weeks/{id}/pictures/{kind}.
func (s *Services) ClearFashionWeekPicture(ctx context.Context, p *Principal, id, kind string) (*model.FashionWeek, error) {
	if err := requireStaff(p); err != nil {
		return nil, err
	}
	if !validUUID(id) || !validPictureKind(kind) {
		return nil, repository.ErrNotFound
	}
	var out *model.FashionWeek
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		if _, err := repository.FashionWeekByID(ctx, tx, id); err != nil {
			return err
		}
		if err := repository.ClearFashionWeekPicture(ctx, tx, id, kind); err != nil {
			return err
		}
		var err error
		out, err = s.weekWithPictures(ctx, tx, id)
		return err
	})
	if err != nil {
		return nil, err
	}
	return s.weekPicturesOut(ctx, out), nil
}

func (s *Services) weekWithPictures(ctx context.Context, tx pgx.Tx, id string) (*model.FashionWeek, error) {
	w, err := repository.FashionWeekByID(ctx, tx, id)
	if err != nil {
		return nil, err
	}
	w.Pictures, err = repository.FashionWeekPictures(ctx, tx, id)
	return w, err
}

func (s *Services) weekPicturesOut(ctx context.Context, w *model.FashionWeek) *model.FashionWeek {
	w.CoverURL = s.thumb(ctx, w.CoverKey)
	s.signPictures(ctx, w.Pictures)
	return w
}

// FashionWeekInput is the body of the staff routes; Has lists the keys it carried.
type FashionWeekInput struct {
	Slug, Name, City, Country, StartsOn, EndsOn, SourceURL string
	// CoverMediaID is an event_cover upload the staff member made.
	CoverMediaID string
	Has          map[string]bool
}

var slugRe = regexp.MustCompile(`^[a-z0-9-]{3,60}$`)

func (in FashionWeekInput) merge(w *repository.FashionWeekWrite) error {
	if in.Has["slug"] {
		w.Slug = in.Slug
	}
	if in.Has["name"] {
		w.Name = strings.TrimSpace(in.Name)
	}
	if in.Has["city"] {
		w.City = strings.TrimSpace(in.City)
	}
	if in.Has["country"] {
		w.Country = strings.TrimSpace(in.Country)
	}
	if in.Has["source_url"] {
		w.SourceURL = strings.TrimSpace(in.SourceURL)
	}
	for k, dst := range map[string]*time.Time{"starts_on": &w.StartsOn, "ends_on": &w.EndsOn} {
		if !in.Has[k] {
			continue
		}
		v := in.StartsOn
		if k == "ends_on" {
			v = in.EndsOn
		}
		t, err := time.Parse("2006-01-02", v)
		if err != nil {
			return invalid(k + " must be a date such as 2026-12-12")
		}
		*dst = t
	}
	if !slugRe.MatchString(w.Slug) {
		return invalid("slug must be 3-60 characters: a to z, 0 to 9 and hyphens")
	}
	if w.Name == "" || w.City == "" || w.Country == "" {
		return invalid("name, city and country are required")
	}
	if w.EndsOn.Before(w.StartsOn) {
		return invalid("ends_on can't be before starts_on")
	}
	if u, err := url.Parse(w.SourceURL); err != nil || (u.Scheme != "https" && u.Scheme != "http") || u.Host == "" {
		return invalid("source_url must be a web address")
	}
	return nil
}

func slugTaken(err error) error {
	if errors.Is(err, repository.ErrConflict) {
		return conflict("slug_taken", "That slug is already used")
	}
	return err
}

// CreateFashionWeek is POST /staff/fashion-weeks.
func (s *Services) CreateFashionWeek(ctx context.Context, p *Principal, in FashionWeekInput) (*model.FashionWeek, error) {
	if err := requireStaff(p); err != nil {
		return nil, err
	}
	for _, k := range []string{"slug", "name", "city", "country", "starts_on", "ends_on", "source_url"} {
		if !in.Has[k] {
			return nil, invalid(k + " is required")
		}
	}
	w := repository.FashionWeekWrite{CreatedBy: p.AccountID}
	if err := in.merge(&w); err != nil {
		return nil, err
	}
	cover, err := s.weekCover(ctx, p, in)
	if err != nil {
		return nil, err
	}
	var out *model.FashionWeek
	err = s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		if cover != nil {
			w.CoverKey = &cover.dst
			if err := cover.confirm(ctx, tx); err != nil {
				return err
			}
		}
		id, err := repository.InsertFashionWeek(ctx, tx, w)
		if err != nil {
			return slugTaken(err)
		}
		out, err = repository.FashionWeekByID(ctx, tx, id)
		return err
	})
	return s.weekCoverDone(ctx, out, cover, err)
}

// weekCover copies an uploaded cover to its place, before any transaction opens.
func (s *Services) weekCover(ctx context.Context, p *Principal, in FashionWeekInput) (*coverMove, error) {
	if !in.Has["cover_media_id"] || in.CoverMediaID == "" {
		return nil, nil
	}
	if !validUUID(in.CoverMediaID) {
		return nil, invalid("cover_media_id must be an image you uploaded for this")
	}
	return s.prepareCover(ctx, p, in.CoverMediaID, "event_cover")
}

// weekCoverDone signs the saved week's cover and frees the upload, or drops the copy when the save failed.
func (s *Services) weekCoverDone(ctx context.Context, out *model.FashionWeek, cover *coverMove, err error) (*model.FashionWeek, error) {
	if err != nil {
		if cover != nil {
			s.dropUnreferenced(ctx, cover.dst)
		}
		return nil, err
	}
	if cover != nil {
		cover.finish(ctx, s)
	}
	out.CoverURL = s.thumb(ctx, out.CoverKey)
	return out, nil
}

// UpdateFashionWeek is PATCH /staff/fashion-weeks/{id}.
func (s *Services) UpdateFashionWeek(ctx context.Context, p *Principal, id string, in FashionWeekInput) (*model.FashionWeek, error) {
	if err := requireStaff(p); err != nil {
		return nil, err
	}
	if !validUUID(id) {
		return nil, repository.ErrNotFound
	}
	cover, err := s.weekCover(ctx, p, in)
	if err != nil {
		return nil, err
	}
	var out *model.FashionWeek
	err = s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		cur, err := repository.FashionWeekByID(ctx, tx, id)
		if err != nil {
			return err
		}
		w := repository.FashionWeekWrite{Slug: cur.Slug, Name: cur.Name, City: cur.City, Country: cur.Country, SourceURL: cur.SourceURL, CoverKey: cur.CoverKey}
		w.StartsOn, _ = time.Parse("2006-01-02", cur.StartsOn)
		w.EndsOn, _ = time.Parse("2006-01-02", cur.EndsOn)
		if err := in.merge(&w); err != nil {
			return err
		}
		if cover != nil {
			w.CoverKey = &cover.dst
			if err := cover.confirm(ctx, tx); err != nil {
				return err
			}
		}
		if err := repository.UpdateFashionWeek(ctx, tx, id, w); err != nil {
			return slugTaken(err)
		}
		out, err = repository.FashionWeekByID(ctx, tx, id)
		return err
	})
	return s.weekCoverDone(ctx, out, cover, err)
}
