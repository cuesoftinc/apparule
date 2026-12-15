package repository

import (
	"context"
	"encoding/json"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

var eventCols = `e.id, e.kind, e.title, e.description, cm.object_key, e.starts_at, e.ends_at, e.timezone, e.venue, e.online,
	ha.id, ha.username, ha.display_name, ha.avatar_url, (d.id IS NOT NULL AND d.kind = 'designer'), coalesce(d.verified, false),
	fw.id, fw.slug, fw.name,
	e.status, e.going_count, e.interested_count, r.state, r.remind,
	e.live_stream_id, ls.status, ls.access,
	(SELECT p.id::text FROM post p JOIN designer_profile rd ON rd.id = p.designer_id JOIN account a ON a.id = rd.account_id
		WHERE p.id = ls.replay_post_id AND p.hidden_at IS NULL AND p.playback_state = 'ready' AND ` + replayAccess("$1") + `),
	e.created_by, e.hidden_by_moderation, (ha.suspended_at IS NOT NULL OR ha.parent_held IS TRUE),
	e.guest_list_visible, (r.state IS NOT NULL OR EXISTS (SELECT 1 FROM ticket tk WHERE tk.event_id = e.id AND tk.buyer_id = $1)),
	EXISTS (SELECT 1 FROM press_kit pk WHERE pk.event_id = e.id AND pk.published)`

const eventHostJoin = `
	LEFT JOIN designer_profile d ON d.id = e.host_id
	LEFT JOIN account ha ON ha.id = coalesce(d.account_id, e.organiser_id)`

const eventFrom = ` FROM event e` + eventHostJoin + `
	LEFT JOIN fashion_week fw ON fw.id = e.fashion_week_id
	LEFT JOIN media cm ON cm.id = e.cover_media_id
	LEFT JOIN live_stream ls ON ls.id = e.live_stream_id
	LEFT JOIN event_rsvp r ON r.event_id = e.id AND r.account_id = $1`

// eventShown keeps drafts, cancelled and hidden events, suspended hosts and
// blocked hosts from the viewer.
const eventShown = ` e.status = 'published' AND NOT e.hidden_by_moderation
	AND (ha.id IS NULL OR (ha.suspended_at IS NULL AND ha.parent_held IS NOT TRUE AND NOT app_blocked(ha.id, $1)))`

// eventListed is eventShown for public lists, which also leave out hosts the
// viewer may not discover (D72).
var eventListed = eventShown + ` AND (ha.id IS NULL OR` + discoverableFor("$1", "ha") + `)`

func scanEvent(r pgx.Row) (*model.Event, error) {
	var e model.Event
	var venue []byte
	var hostID, hostUser, hostName, fwID, fwSlug, fwName, rsvpState, liveID, liveStatus, liveAccess, replayID *string
	var hostAvatar *string
	var hostDesigner, hostVerified bool
	var remind *bool
	err := r.Scan(&e.ID, &e.Kind, &e.Title, &e.Description, &e.CoverKey, &e.StartsAt, &e.EndsAt, &e.Timezone, &venue, &e.Online,
		&hostID, &hostUser, &hostName, &hostAvatar, &hostDesigner, &hostVerified,
		&fwID, &fwSlug, &fwName,
		&e.Status, &e.GoingCount, &e.InterestedCount, &rsvpState, &remind,
		&liveID, &liveStatus, &liveAccess, &replayID, &e.CreatedBy, &e.Hidden, &e.HostSuspended, &e.GuestListVisible, &e.Holds,
		&e.PressKitPublished)
	if err != nil {
		return nil, translate(err)
	}
	if len(venue) > 0 {
		e.Venue = &model.EventVenue{}
		if err := json.Unmarshal(venue, e.Venue); err != nil {
			return nil, err
		}
	}
	if hostID != nil {
		e.HostAccountID = hostID
		e.Host = &model.PersonRef{ID: *hostID, Username: *hostUser, DisplayName: *hostName, AvatarURL: hostAvatar, IsDesigner: hostDesigner, Verified: hostVerified}
	}
	if fwID != nil {
		e.FashionWeek = &model.FashionWeekRef{ID: *fwID, Slug: *fwSlug, Name: *fwName}
	}
	if rsvpState != nil {
		e.MyRsvp = &model.EventRsvp{State: *rsvpState, Remind: remind != nil && *remind}
	}
	if liveID != nil && liveStatus != nil {
		e.Live = &model.EventLive{StreamID: *liveID, Status: *liveStatus}
		if liveAccess != nil {
			e.Live.Access = *liveAccess
		}
		e.Live.ReplayPostID = replayID
	}
	e.ShareURL = "/e/" + e.ID
	e.Lineup = []model.PersonRef{}
	return &e, nil
}

// EventByID reads one event as viewerID ("" for an anonymous reader); the
// caller decides who may see it. forUpdate locks the event row.
func EventByID(ctx context.Context, tx pgx.Tx, viewerID, id string, forUpdate bool) (*model.Event, error) {
	q := `SELECT ` + eventCols + eventFrom + ` WHERE e.id = $2`
	if forUpdate {
		q += ` FOR UPDATE OF e`
	}
	return scanEvent(tx.QueryRow(ctx, q, liveViewerArg(viewerID), id))
}

type EventFilter struct {
	From, To    *time.Time
	FashionWeek string
	City        string
	Q           string
}

// EventList is published events whose end is not before From (default now), soonest first.
func EventList(ctx context.Context, tx pgx.Tx, viewerID string, now time.Time, f EventFilter, offset, limit int) ([]model.Event, error) {
	from := now
	if f.From != nil {
		from = *f.From
	}
	q := `SELECT ` + eventCols + eventFrom + ` WHERE` + eventListed + ` AND e.ends_at >= $2`
	args := []any{liveViewerArg(viewerID), from}
	add := func(cond string, v any) {
		args = append(args, v)
		q += strings.ReplaceAll(cond, "?", "$"+itoa(len(args)))
	}
	if f.To != nil {
		add(` AND e.starts_at <= ?`, *f.To)
	}
	if f.FashionWeek != "" {
		add(` AND fw.slug = ?`, f.FashionWeek)
	}
	if f.City != "" {
		add(` AND (e.venue->>'city' ILIKE ? OR (e.venue IS NULL AND fw.city ILIKE ?))`, "%"+escapeLike(f.City)+"%")
	}
	if f.Q != "" {
		add(` AND (e.title ILIKE ? OR e.description ILIKE ? OR e.venue->>'name' ILIKE ?)`, "%"+escapeLike(f.Q)+"%")
	}
	args = append(args, offset, limit)
	q += ` ORDER BY e.starts_at, e.id OFFSET $` + itoa(len(args)-1) + ` LIMIT $` + itoa(len(args))
	rows, err := tx.Query(ctx, q, args...)
	if err != nil {
		return nil, err
	}
	return collect(rows, scanEvent)
}

// EventsMine lists the events the viewer hosts or made, in every status, latest start first; hidden ones only for staff.
func EventsMine(ctx context.Context, tx pgx.Tx, viewerID string, staff bool, offset, limit int) ([]model.Event, error) {
	rows, err := tx.Query(ctx, `SELECT `+eventCols+eventFrom+` WHERE (coalesce(d.account_id, e.organiser_id) = $1
			OR (coalesce(d.account_id, e.organiser_id) IS NULL AND e.created_by = $1)) AND (NOT e.hidden_by_moderation OR $2)
		ORDER BY e.starts_at DESC, e.id OFFSET $3 LIMIT $4`, viewerID, staff, offset, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, scanEvent)
}

// EventsOfWeek is a fashion week's published events, soonest first.
func EventsOfWeek(ctx context.Context, tx pgx.Tx, viewerID, weekID string) ([]model.Event, error) {
	rows, err := tx.Query(ctx, `SELECT `+eventCols+eventFrom+` WHERE`+eventListed+` AND e.fashion_week_id = $2 ORDER BY e.starts_at, e.id`,
		liveViewerArg(viewerID), weekID)
	if err != nil {
		return nil, err
	}
	return collect(rows, scanEvent)
}

type EventWrite struct {
	HostDesignerID   *string
	HostOrganiserID  *string
	CreatedBy        string
	Kind             string
	Title            string
	Description      string
	CoverMediaID     *string
	StartsAt         time.Time
	EndsAt           time.Time
	Timezone         string
	Venue            *model.EventVenue
	Online           bool
	FashionWeekID    *string
	Status           string
	GuestListVisible bool
}

func InsertEvent(ctx context.Context, tx pgx.Tx, w EventWrite) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `INSERT INTO event (host_id, organiser_id, created_by, kind, title, description, cover_media_id, starts_at, ends_at, timezone, venue, online, fashion_week_id, status, guest_list_visible)
		VALUES ($1, $14, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $15) RETURNING id`,
		w.HostDesignerID, w.CreatedBy, w.Kind, w.Title, w.Description, w.CoverMediaID, w.StartsAt, w.EndsAt, w.Timezone, jsonOrNil(w.Venue), w.Online, w.FashionWeekID, w.Status, w.HostOrganiserID, w.GuestListVisible).Scan(&id)
	return id, translate(err)
}

func UpdateEvent(ctx context.Context, tx pgx.Tx, id string, w EventWrite) error {
	_, err := tx.Exec(ctx, `UPDATE event SET kind = $2, title = $3, description = $4, cover_media_id = $5, starts_at = $6, ends_at = $7,
			timezone = $8, venue = $9, online = $10, fashion_week_id = $11, status = $12, guest_list_visible = $13, updated_at = now() WHERE id = $1`,
		id, w.Kind, w.Title, w.Description, w.CoverMediaID, w.StartsAt, w.EndsAt, w.Timezone, jsonOrNil(w.Venue), w.Online, w.FashionWeekID, w.Status, w.GuestListVisible)
	return translate(err)
}

// EventCoverMedia is the media id behind an event's cover.
func EventCoverMedia(ctx context.Context, tx pgx.Tx, id string) (*string, error) {
	var m *string
	err := tx.QueryRow(ctx, `SELECT cover_media_id FROM event WHERE id = $1`, id).Scan(&m)
	return m, translate(err)
}

func DeleteEvent(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `DELETE FROM event WHERE id = $1`, id)
	return err
}

func CountEventsCreatedSince(ctx context.Context, tx pgx.Tx, accountID string, since time.Time) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM event WHERE created_by = $1 AND created_at > $2`, accountID, since).Scan(&n)
	return n, err
}

// EventSetLive links an event to its stream.
func EventSetLive(ctx context.Context, tx pgx.Tx, eventID, streamID string) error {
	_, err := tx.Exec(ctx, `UPDATE event SET live_stream_id = $2 WHERE id = $1`, eventID, streamID)
	return err
}

// EventHostAccount is the account behind a designer or organiser hosted event, or "" for a staff event.
func EventHostAccount(ctx context.Context, tx pgx.Tx, eventID string) (string, error) {
	var id *string
	err := tx.QueryRow(ctx, `SELECT coalesce(d.account_id, e.organiser_id)::text FROM event e LEFT JOIN designer_profile d ON d.id = e.host_id WHERE e.id = $1`, eventID).Scan(&id)
	if err != nil || id == nil {
		return "", translate(err)
	}
	return *id, nil
}

// ── RSVPs ───────────────────────────────────────────────────────────────

// EventRsvpSet writes the caller's RSVP and keeps the counts, under the event row lock.
func EventRsvpSet(ctx context.Context, tx pgx.Tx, eventID, accountID, state string, remind bool) error {
	if _, err := tx.Exec(ctx, `SELECT 1 FROM event WHERE id = $1 FOR UPDATE`, eventID); err != nil {
		return err
	}
	var prev *string
	err := tx.QueryRow(ctx, `SELECT state FROM event_rsvp WHERE event_id = $1 AND account_id = $2`, eventID, accountID).Scan(&prev)
	if err != nil && err != pgx.ErrNoRows {
		return err
	}
	if _, err := tx.Exec(ctx, `INSERT INTO event_rsvp (event_id, account_id, state, remind) VALUES ($1, $2, $3, $4)
		ON CONFLICT (event_id, account_id) DO UPDATE SET state = EXCLUDED.state, remind = EXCLUDED.remind`, eventID, accountID, state, remind); err != nil {
		return err
	}
	return eventCount(ctx, tx, eventID, prev, &state)
}

// EventRsvpClear removes the caller's RSVP, if any.
func EventRsvpClear(ctx context.Context, tx pgx.Tx, eventID, accountID string) error {
	if _, err := tx.Exec(ctx, `SELECT 1 FROM event WHERE id = $1 FOR UPDATE`, eventID); err != nil {
		return err
	}
	var prev *string
	err := tx.QueryRow(ctx, `DELETE FROM event_rsvp WHERE event_id = $1 AND account_id = $2 RETURNING state`, eventID, accountID).Scan(&prev)
	if err == pgx.ErrNoRows {
		return nil
	}
	if err != nil {
		return err
	}
	return eventCount(ctx, tx, eventID, prev, nil)
}

// eventCount moves one RSVP from the prev state to the next in the counters.
func eventCount(ctx context.Context, tx pgx.Tx, eventID string, prev, next *string) error {
	delta := map[string]int{"going": 0, "interested": 0}
	if prev != nil {
		delta[*prev]--
	}
	if next != nil {
		delta[*next]++
	}
	if delta["going"] == 0 && delta["interested"] == 0 {
		return nil
	}
	_, err := tx.Exec(ctx, `UPDATE event SET going_count = going_count + $2, interested_count = interested_count + $3 WHERE id = $1`,
		eventID, delta["going"], delta["interested"])
	return err
}

// EventAttendees is the going or interested list for the host: not suspended,
// not blocked with the host; followed is whether the host follows that designer.
// The city is the publicCity rule: an account aged 18 and over shows its city,
// a 13 to 17 account or one with no band shows none.
func EventAttendees(ctx context.Context, tx pgx.Tx, eventID, hostAccountID, state string, offset, limit int) ([]model.Attendee, error) {
	rows, err := tx.Query(ctx, `SELECT a.id, a.username, a.display_name, a.avatar_url, (d.id IS NOT NULL AND d.kind = 'designer'), coalesce(d.verified, false), r.state, r.created_at,
			(d.id IS NOT NULL AND d.kind = 'designer') AND EXISTS (SELECT 1 FROM follow f WHERE f.follower_id = $2::uuid AND f.designer_id = d.id),
			CASE WHEN a.age_band = '18_plus' THEN trim(coalesce(a.profile_location->>'city', '')) ELSE '' END
		FROM event_rsvp r JOIN account a ON a.id = r.account_id LEFT JOIN designer_profile d ON d.account_id = a.id
		WHERE r.event_id = $1 AND r.state = $5 AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND ($2::uuid IS NULL OR NOT app_blocked(a.id, $2))
		ORDER BY r.created_at, a.id OFFSET $3 LIMIT $4`, eventID, nullIfEmpty(hostAccountID), offset, limit, state)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.Attendee, error) {
		var a model.Attendee
		return &a, r.Scan(&a.Account.ID, &a.Account.Username, &a.Account.DisplayName, &a.Account.AvatarURL, &a.Account.IsDesigner, &a.Account.Verified, &a.State, &a.CreatedAt, &a.Followed, &a.City)
	})
}

// EventGuests is the list another guest reads when the host turned the guest list on: the people with
// the state, never the viewer's blocked accounts, minors, or anyone who chose not to appear on guest lists.
// It carries names and avatars only.
func EventGuests(ctx context.Context, tx pgx.Tx, eventID, viewerID, state string, offset, limit int) ([]model.Attendee, error) {
	rows, err := tx.Query(ctx, `SELECT a.id, a.username, a.display_name, a.avatar_url, (d.id IS NOT NULL AND d.kind = 'designer'), coalesce(d.verified, false), r.state, r.created_at
		FROM event_rsvp r JOIN account a ON a.id = r.account_id LEFT JOIN designer_profile d ON d.account_id = a.id
		WHERE r.event_id = $1 AND r.state = $4 AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND a.deletion_state = 'active'
			AND a.age_band = '18_plus' AND NOT app_blocked(a.id, $2)
			AND coalesce((a.privacy_prefs->>'appear_on_guest_lists')::boolean, true)
		ORDER BY r.created_at, a.id OFFSET $5 LIMIT $3`, eventID, viewerID, limit, state, offset)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.Attendee, error) {
		var a model.Attendee
		return &a, r.Scan(&a.Account.ID, &a.Account.Username, &a.Account.DisplayName, &a.Account.AvatarURL, &a.Account.IsDesigner, &a.Account.Verified, &a.State, &a.CreatedAt)
	})
}

// FollowsAccount is whether viewer follows the designer behind hostAccount.
func FollowsAccount(ctx context.Context, tx pgx.Tx, viewer, hostAccount string) (bool, error) {
	var ok bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM follow f JOIN designer_profile d ON d.id = f.designer_id
		WHERE f.follower_id = $1 AND d.account_id = $2)`, viewer, hostAccount).Scan(&ok)
	return ok, err
}

// EventRsvpAccounts are the people with an RSVP who may still be reached
// (not suspended, not blocked with the host); remindOnly keeps those who
// asked for reminders.
func EventRsvpAccounts(ctx context.Context, tx pgx.Tx, eventID string, remindOnly bool) (out []string, err error) {
	// Other people's RSVP rows are theirs under row-level security; a notice to
	// them is the system's read.
	err = Bypass(ctx, tx, func() (err error) {
		out, err = eventRsvpAccounts(ctx, tx, eventID, remindOnly)
		return err
	})
	return out, err
}

func eventRsvpAccounts(ctx context.Context, tx pgx.Tx, eventID string, remindOnly bool) ([]string, error) {
	return ids(ctx, tx, `SELECT r.account_id::text FROM event_rsvp r JOIN account a ON a.id = r.account_id
		LEFT JOIN LATERAL (SELECT coalesce(hd.account_id, he.organiser_id) AS account_id FROM event he
			LEFT JOIN designer_profile hd ON hd.id = he.host_id WHERE he.id = $1) d ON true
		WHERE r.event_id = $1 AND (r.remind OR NOT $2) AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND (d.account_id IS NULL OR NOT app_blocked(a.id, d.account_id))
		ORDER BY r.created_at, r.account_id`, eventID, remindOnly)
}

// EventRemindersDue lists published events whose start falls in (from, to].
func EventRemindersDue(ctx context.Context, tx pgx.Tx, from, to time.Time) ([]model.Event, error) {
	rows, err := tx.Query(ctx, `SELECT `+eventCols+eventFrom+` WHERE e.status = 'published' AND NOT e.hidden_by_moderation
		AND e.starts_at > $2 AND e.starts_at <= $3 ORDER BY e.starts_at`, nil, from, to)
	if err != nil {
		return nil, err
	}
	return collect(rows, scanEvent)
}

// EventReminderClaim records that a person got a moment's reminder; it
// reports whether this call was the first.
func EventReminderClaim(ctx context.Context, tx pgx.Tx, eventID, accountID, moment string) (first bool, err error) {
	// The table is the system's; a host's request that starts a stream writes it.
	err = Bypass(ctx, tx, func() error {
		tag, err := tx.Exec(ctx, `INSERT INTO event_reminder_sent (event_id, account_id, moment) VALUES ($1, $2, $3) ON CONFLICT DO NOTHING`, eventID, accountID, moment)
		first = tag.RowsAffected() > 0
		return err
	})
	return first, err
}

// ── Fashion weeks ───────────────────────────────────────────────────────

const weekCols = `id, slug, name, city, country, to_char(starts_on, 'YYYY-MM-DD'), to_char(ends_on, 'YYYY-MM-DD'), source_url, cover_object_key`

func scanWeek(r pgx.Row) (*model.FashionWeek, error) {
	var w model.FashionWeek
	return &w, translate(r.Scan(&w.ID, &w.Slug, &w.Name, &w.City, &w.Country, &w.StartsOn, &w.EndsOn, &w.SourceURL, &w.CoverKey))
}

func FashionWeekBySlug(ctx context.Context, tx pgx.Tx, slug string) (*model.FashionWeek, error) {
	return scanWeek(tx.QueryRow(ctx, `SELECT `+weekCols+` FROM fashion_week WHERE slug = $1`, slug))
}

func FashionWeekByID(ctx context.Context, tx pgx.Tx, id string) (*model.FashionWeek, error) {
	return scanWeek(tx.QueryRow(ctx, `SELECT `+weekCols+` FROM fashion_week WHERE id = $1`, id))
}

// FashionWeeks lists the hub: weeks that have not ended first, by start, then past weeks, newest first.
func FashionWeeks(ctx context.Context, tx pgx.Tx, today time.Time, offset, limit int) ([]model.FashionWeek, error) {
	rows, err := tx.Query(ctx, `SELECT `+weekCols+` FROM fashion_week
		ORDER BY ends_on < $1::date, CASE WHEN ends_on >= $1::date THEN starts_on END, starts_on DESC, id OFFSET $2 LIMIT $3`, today, offset, limit)
	if err != nil {
		return nil, err
	}
	weeks, err := collect(rows, func(r pgx.Row) (*model.FashionWeek, error) { return scanWeek(r) })
	if err != nil || len(weeks) == 0 {
		return weeks, err
	}
	ids := make([]string, len(weeks))
	for i, w := range weeks {
		ids[i] = w.ID
	}
	counts, err := tx.Query(ctx, `SELECT e.fashion_week_id::text, count(*), count(e.live_stream_id) FROM event e`+eventHostJoin+`
		WHERE`+eventListed+` AND e.fashion_week_id = ANY($2::uuid[]) GROUP BY e.fashion_week_id`, nil, ids)
	if err != nil {
		return nil, err
	}
	defer counts.Close()
	byID := map[string][2]int{}
	for counts.Next() {
		var id string
		var events, runways int
		if err := counts.Scan(&id, &events, &runways); err != nil {
			return nil, err
		}
		byID[id] = [2]int{events, runways}
	}
	for i := range weeks {
		weeks[i].EventCount, weeks[i].RunwayCount = byID[weeks[i].ID][0], byID[weeks[i].ID][1]
	}
	return weeks, counts.Err()
}

type FashionWeekWrite struct {
	Slug, Name, City, Country, SourceURL string
	StartsOn, EndsOn                     time.Time
	CreatedBy                            string
	CoverKey                             *string
}

func InsertFashionWeek(ctx context.Context, tx pgx.Tx, w FashionWeekWrite) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `INSERT INTO fashion_week (slug, name, city, country, starts_on, ends_on, source_url, created_by, cover_object_key)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9) RETURNING id`, w.Slug, w.Name, w.City, w.Country, w.StartsOn, w.EndsOn, w.SourceURL, w.CreatedBy, w.CoverKey).Scan(&id)
	return id, translate(err)
}

func UpdateFashionWeek(ctx context.Context, tx pgx.Tx, id string, w FashionWeekWrite) error {
	_, err := tx.Exec(ctx, `UPDATE fashion_week SET slug = $2, name = $3, city = $4, country = $5, starts_on = $6, ends_on = $7, source_url = $8, cover_object_key = $9 WHERE id = $1`,
		id, w.Slug, w.Name, w.City, w.Country, w.StartsOn, w.EndsOn, w.SourceURL, w.CoverKey)
	return translate(err)
}

// FashionWeekPictures are a week's strip pictures in strip order; a slot with no picture is absent.
func FashionWeekPictures(ctx context.Context, tx pgx.Tx, weekID string) ([]model.FashionWeekPicture, error) {
	rows, err := tx.Query(ctx, `SELECT kind, object_key FROM fashion_week_picture WHERE week_id = $1
		ORDER BY array_position(ARRAY['runway','front_row','pit','backstage'], kind)`, weekID)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.FashionWeekPicture, error) {
		var p model.FashionWeekPicture
		return &p, translate(r.Scan(&p.Kind, &p.Key))
	})
}

// SetFashionWeekPicture puts a picture in one slot of a week's strip, replacing what was there.
func SetFashionWeekPicture(ctx context.Context, tx pgx.Tx, weekID, kind, key string) error {
	_, err := tx.Exec(ctx, `INSERT INTO fashion_week_picture (week_id, kind, object_key) VALUES ($1, $2, $3)
		ON CONFLICT (week_id, kind) DO UPDATE SET object_key = EXCLUDED.object_key`, weekID, kind, key)
	return err
}

// ClearFashionWeekPicture empties one slot of a week's strip.
func ClearFashionWeekPicture(ctx context.Context, tx pgx.Tx, weekID, kind string) error {
	_, err := tx.Exec(ctx, `DELETE FROM fashion_week_picture WHERE week_id = $1 AND kind = $2`, weekID, kind)
	return err
}
