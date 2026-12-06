package localseed

import (
	_ "embed" // fashion_weeks.json is the research, embedded
	"encoding/json"
	"fmt"
	"net/url"
	"sort"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// fashionWeeksJSON is the fashion-weeks research (D74) reduced to the weeks
// with exact dates: slug, name, city, country, dates and the organiser's page.
//
//go:embed fashion_weeks.json
var fashionWeeksJSON []byte

type seedWeek struct {
	Slug      string `json:"slug"`
	Name      string `json:"name"`
	City      string `json:"city"`
	Country   string `json:"country"`
	StartsOn  string `json:"starts_on"`
	EndsOn    string `json:"ends_on"`
	SourceURL string `json:"source_url"`
}

// LiveCounts are the live and event rows a run holds afterwards.
type LiveCounts struct {
	FashionWeeks int `json:"fashion_weeks"`
	Events       int `json:"events"`
	Rsvps        int `json:"event_rsvps"`
	LiveStreams  int `json:"live_streams"`
	LiveComments int `json:"live_comments"`
}

// The cast of the live and event set. Hosts are designers of the C47 cast
// (the app's sample names Atelier Zainab and House of Ade stand for the
// Abuja and the Aso-oke designer here); an event with no host is a staff event.
const (
	liveHost    = "aisha.garba.atelier" // Abuja: "Ankara Fittings Live"
	asoOkeHost  = "iyabo.asooke"        // Ibadan: the Aso Oke Runway
	dakarHost   = "awa.dakar"           // Dakar: at Dakar Fashion Week
	liveBaseTCP = "8888"                // MediaMTX HLS in the compose stack
)

type seedEvent struct {
	Key, Host, Kind, Title, Description, Week string
	Start, End                                string // RFC 3339 for a fixed time; empty for one of the two relative starts
	Timezone                                  string
	Venue                                     model.EventVenue
	Going, Interested                         []int // indexes into the RSVP people: 0 is the walker, 1 on are shoppers
}

type seedComment struct {
	Author string // a username; "" is the host
	Body   string
	Pinned bool
}

// liveEvents seeds fashion weeks from the research, events, RSVPs and live
// streams with their comments, all in the run's own time: the stream that is
// live began 47 minutes ago, tonight's runway is the next 19:00 in Lagos.
func (r *run) liveEvents(tx pgx.Tx) error {
	var weeks []seedWeek
	if err := json.Unmarshal(fashionWeeksJSON, &weeks); err != nil {
		return err
	}
	staffBy := r.account[walker.Username]
	for _, w := range weeks {
		if _, err := tx.Exec(r.ctx, `INSERT INTO fashion_week (id, slug, name, city, country, starts_on, ends_on, source_url, created_by, cover_object_key)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
			ON CONFLICT (slug) DO UPDATE SET name = EXCLUDED.name, city = EXCLUDED.city, country = EXCLUDED.country,
				starts_on = EXCLUDED.starts_on, ends_on = EXCLUDED.ends_on, source_url = EXCLUDED.source_url,
				cover_object_key = EXCLUDED.cover_object_key WHERE fashion_week.created_by = EXCLUDED.created_by`,
			seedID("fashion-week", w.Slug), w.Slug, w.Name, w.City, w.Country, w.StartsOn, w.EndsOn, w.SourceURL, staffBy, r.weekCoverKey(w.Slug)); err != nil {
			return fmt.Errorf("fashion week %s: %w", w.Slug, err)
		}
	}

	// People: the walker first, then shoppers in name order. Hosts are of age (D72).
	people := []string{walker.Username}
	var shoppers []string
	for _, a := range r.spec.Accounts {
		if a.Kind == "shopper" {
			shoppers = append(shoppers, a.Username)
		}
	}
	sort.Strings(shoppers)
	if len(shoppers) > 8 {
		shoppers = shoppers[:8]
	}
	people = append(people, shoppers...)
	adults := append([]string{liveHost, asoOkeHost, dakarHost}, people...)
	for _, u := range adults {
		if id := r.account[u]; id != "" {
			if _, err := tx.Exec(r.ctx, `UPDATE account SET age_band = '18_plus', age_checked_at = coalesce(age_checked_at, $2) WHERE id = $1`, id, r.now); err != nil {
				return err
			}
		}
	}

	lagos := mustZone("Africa/Lagos")
	tonight := nextAt(r.now, lagos, 19)
	events := []seedEvent{
		{Key: "aso-oke-runway", Host: asoOkeHost, Kind: "runway_show", Title: "Aso Oke Runway", Timezone: "Africa/Lagos",
			Description: "Hand-woven aso-oke from Ibadan on the runway: agbada, iro and buba, and the looks you can request after the show.",
			Start:       tonight.Format(time.RFC3339), End: tonight.Add(2 * time.Hour).Format(time.RFC3339),
			Venue: model.EventVenue{Name: "Landmark Event Centre", City: "Lagos", Country: "Nigeria"},
			Going: []int{0, 1, 2, 3, 4, 5}, Interested: []int{6, 7}},
		{Key: "afwn-aso-oke-showcase", Host: asoOkeHost, Kind: "launch", Title: "Aso Oke Showcase at Africa Fashion Week Nigeria", Timezone: "Africa/Lagos", Week: "africa-fashion-week-nigeria",
			Description: "A first look at the new aso-oke season, shown inside Africa Fashion Week Nigeria.",
			Start:       "2026-12-12T17:00:00Z", End: "2026-12-12T19:00:00Z",
			Venue: model.EventVenue{Name: "Lagos", City: "Lagos", Country: "Nigeria"}, Going: []int{1, 2, 3, 4, 5, 6, 7, 8}, Interested: []int{0}},
		{Key: "africa-fashion-week-nigeria", Kind: "fashion_week", Title: "Africa Fashion Week Nigeria", Timezone: "Africa/Lagos", Week: "africa-fashion-week-nigeria",
			Description: "Two days of runway shows in Lagos. Dates and details come from the organiser.",
			Start:       "2026-12-12T09:00:00Z", End: "2026-12-13T20:00:00Z",
			Venue: model.EventVenue{Name: "Lagos", City: "Lagos", Country: "Nigeria"}, Going: []int{0, 1, 2, 3, 4, 5, 6, 7, 8}},
		{Key: "dakar-fashion-week", Kind: "fashion_week", Title: "Dakar Fashion Week", Timezone: "Africa/Dakar", Week: "dakar-fashion-week",
			Description: "Six days of shows in Dakar, running now.",
			Start:       "2026-12-01T10:00:00Z", End: "2026-12-06T22:00:00Z",
			Venue: model.EventVenue{Name: "Dakar", City: "Dakar", Country: "Senegal"}, Going: []int{0, 2, 5}},
		{Key: "awa-dakar-runway", Host: dakarHost, Kind: "runway_show", Title: "Awa Sarr Couture at Dakar Fashion Week", Timezone: "Africa/Dakar", Week: "dakar-fashion-week",
			Description: "Grands boubous and wax kaftans, cut in Dakar, on the Dakar Fashion Week runway.",
			Start:       "2026-12-05T20:00:00Z", End: "2026-12-05T22:00:00Z",
			Venue: model.EventVenue{Name: "Dakar", City: "Dakar", Country: "Senegal"}, Going: []int{1, 3, 6, 8}, Interested: []int{0}},
		{Key: "african-fashion-week-miami", Kind: "runway_show", Title: "African Fashion Week Miami", Timezone: "America/New_York",
			Description: "A one-night runway show in North Miami.",
			Start:       "2026-12-06T23:00:00Z", End: "2026-12-07T03:00:00Z",
			Venue: model.EventVenue{Name: "North Miami", City: "North Miami", Country: "United States"}, Going: []int{2, 7}},
		{Key: "edo-carnival", Kind: "runway_show", Title: "Edo Carnival", Timezone: "Africa/Lagos",
			Description: "The Edo Carnival in Benin City, with a fashion parade, from 13 to 26 December.",
			Start:       "2026-12-13T08:00:00Z", End: "2026-12-26T20:00:00Z",
			Venue: model.EventVenue{Name: "Benin City", City: "Benin City", Country: "Nigeria"}, Going: []int{0, 1, 3, 5, 6}, Interested: []int{2, 4, 7, 8}},
	}
	seedStreamID := seedID("live", "aso-oke-runway-live")
	for _, e := range events {
		if err := r.event(tx, e, people, staffBy, seedStreamID); err != nil {
			return fmt.Errorf("event %s: %w", e.Key, err)
		}
	}
	if r.o.Sandbox { // a stream, its provider channel and its replay Reels need the live and media services
		return nil
	}
	return r.streams(tx, people, tonight, seedStreamID)
}

func mustZone(name string) *time.Location {
	loc, err := time.LoadLocation(name)
	if err != nil {
		panic(err) // the zone database ships with the tests' Go toolchain
	}
	return loc
}

// nextAt is the first time after t that the clock in loc reads hour:00.
func nextAt(t time.Time, loc *time.Location, hour int) time.Time {
	l := t.In(loc)
	at := time.Date(l.Year(), l.Month(), l.Day(), hour, 0, 0, 0, loc)
	if !at.After(t) {
		at = at.AddDate(0, 0, 1)
	}
	return at
}

func (r *run) event(tx pgx.Tx, e seedEvent, people []string, staffBy, streamID string) error {
	id := seedID("event", e.Key)
	var host, createdBy any = nil, staffBy
	if e.Host != "" {
		host, createdBy = r.design[e.Host], r.account[e.Host]
	}
	var week any
	if e.Week != "" {
		week = seedID("fashion-week", e.Week)
	}
	start, err := time.Parse(time.RFC3339, e.Start)
	if err != nil {
		return err
	}
	end, err := time.Parse(time.RFC3339, e.End)
	if err != nil {
		return err
	}
	venue, _ := json.Marshal(e.Venue)
	cover, err := r.coverMedia(tx, "event-"+e.Key, "event_cover", createdBy.(string))
	if err != nil {
		return err
	}
	tag, err := tx.Exec(r.ctx, `INSERT INTO event (id, host_id, created_by, kind, title, description, starts_at, ends_at, timezone, venue, online, fashion_week_id, status, cover_media_id)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, false, $11, 'published', $12)
		ON CONFLICT (id) DO UPDATE SET title = EXCLUDED.title, description = EXCLUDED.description, starts_at = EXCLUDED.starts_at,
			ends_at = EXCLUDED.ends_at, timezone = EXCLUDED.timezone, venue = EXCLUDED.venue, fashion_week_id = EXCLUDED.fashion_week_id,
			status = 'published', cover_media_id = EXCLUDED.cover_media_id, updated_at = now()`,
		id, host, createdBy, e.Kind, e.Title, e.Description, start, end, e.Timezone, venue, week, cover)
	if err != nil {
		return err
	}
	_ = tag
	for state, list := range map[string][]int{"going": e.Going, "interested": e.Interested} {
		for _, i := range list {
			if i >= len(people) {
				continue
			}
			if _, err := tx.Exec(r.ctx, `INSERT INTO event_rsvp (event_id, account_id, state, remind) VALUES ($1, $2, $3, true)
				ON CONFLICT (event_id, account_id) DO UPDATE SET state = EXCLUDED.state`, id, r.account[people[i]], state); err != nil {
				return err
			}
		}
	}
	// The counts are the rows, so a page and its attendees list agree.
	_, err = tx.Exec(r.ctx, `UPDATE event SET
			going_count = (SELECT count(*) FROM event_rsvp WHERE event_id = event.id AND state = 'going'),
			interested_count = (SELECT count(*) FROM event_rsvp WHERE event_id = event.id AND state = 'interested')
		WHERE id = $1`, id)
	return err
}

// streams seeds one stream live now, the runway's stream waiting for tonight,
// and two that ended, so Live, Runways and Go Live Summary all have something.
func (r *run) streams(tx pgx.Tx, people []string, tonight time.Time, runwayStream string) error {
	manifest := func(slug string) any {
		u, err := url.Parse(r.o.MediaBaseURL)
		if err != nil || u.Hostname() == "" {
			return nil
		}
		return fmt.Sprintf("http://%s:%s/live/%s/", u.Hostname(), liveBaseTCP, slug)
	}
	type stream struct {
		key, host, title, status string
		started, ended           *time.Time
		scheduled                *time.Time
		reason                   *string
		peak, unique, hearts     int
		comments                 []seedComment
		storedComments           int // the count on the row when the comments are gone (purged after 7 days)
		event                    string
		replay                   string // the Reel clip an ended stream's replay plays
	}
	ago := func(h float64) *time.Time { t := r.ago(h); return &t }
	hostReason := "host"
	streams := []stream{
		{key: "ankara-fittings-live", host: liveHost, title: "Ankara Fittings Live", status: "live", started: ago(47.0 / 60), peak: 312, unique: 520, hearts: 1840, comments: []seedComment{
			{"", "Welcome in. Ask me anything about the fittings tonight.", true},
			{shoppers0(people, 0), "That colour on the strapless Ankara dress is unreal", false},
			{shoppers0(people, 1), "Can you do the same cut in a size 16?", false},
			{shoppers0(people, 2), "What's the turnaround on a made-to-measure like this?", false},
			{shoppers0(people, 3), "Love the pleating at the waist, how do you keep it crisp?", false},
			{shoppers0(people, 4), "Is that wax print or true Ankara cotton?", false},
			{shoppers0(people, 5), "Following for the next fitting day", false},
		}},
		{key: "aso-oke-runway-live", host: asoOkeHost, title: "Aso Oke Runway Live", status: "scheduled", scheduled: &tonight, event: "aso-oke-runway"},
		{key: "ankara-fittings-last-week", host: liveHost, title: "Ankara Fittings Live", status: "ended", started: ago(3*24 + 1), ended: ago(3*24 + 0.1), reason: &hostReason, replay: "reel-wanjiru-fitting",
			peak: 214, unique: 389, hearts: 1206, comments: []seedComment{
				{"", "Thanks for coming, fittings open this week.", true},
				{shoppers0(people, 6), "Booked my slot, see you Thursday", false},
				{shoppers0(people, 7), "The headwrap styling at the end was a vibe", false},
				{shoppers0(people, 1), "Please do a bridal version next", false},
			}},
		{key: "aso-oke-weaving-demo", host: asoOkeHost, title: "Aso Oke Weaving Demo", status: "ended", started: ago(9*24 + 1), ended: ago(9*24 + 0.3), reason: &hostReason, replay: "reel-iyabo-loom",
			peak: 131, unique: 205, hearts: 640, storedComments: 27},
	}
	for _, s := range streams {
		id := seedID("live", s.key)
		var eventID any
		if s.event != "" {
			eventID = seedID("event", s.event)
		}
		cover, err := r.coverMedia(tx, "live-"+s.key, "live_cover", r.account[s.host])
		if err != nil {
			return err
		}
		if _, err := tx.Exec(r.ctx, `INSERT INTO live_stream (id, host_id, event_id, title, status, provider, provider_channel, playback_manifest,
				scheduled_at, started_at, ended_at, ended_reason, peak_viewers, unique_viewers, heart_count, comment_count, ingest_connected_at, created_at, cover_media_id)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, $16, $17, $18, $19)
			ON CONFLICT (id) DO UPDATE SET cover_media_id = EXCLUDED.cover_media_id, title = EXCLUDED.title, status = EXCLUDED.status, scheduled_at = EXCLUDED.scheduled_at,
				started_at = EXCLUDED.started_at, ended_at = EXCLUDED.ended_at, ended_reason = EXCLUDED.ended_reason,
				peak_viewers = EXCLUDED.peak_viewers, unique_viewers = EXCLUDED.unique_viewers, heart_count = EXCLUDED.heart_count,
				ingest_connected_at = EXCLUDED.ingest_connected_at, playback_manifest = EXCLUDED.playback_manifest`,
			id, r.design[s.host], eventID, s.title, s.status, provider(s.status), channel(s.status, s.key), liveManifest(s.status, manifest(s.key)),
			s.scheduled, s.started, s.ended, s.reason, s.peak, s.unique, s.hearts, max(len(s.comments), s.storedComments), s.started, created(s.started, r.ago(2)), cover); err != nil {
			return fmt.Errorf("stream %s: %w", s.key, err)
		}
		if err := r.replay(tx, id, s.key, s.host, s.title, s.replay, s.ended, s.peak); err != nil {
			return fmt.Errorf("replay %s: %w", s.key, err)
		}
		if s.event != "" {
			if _, err := tx.Exec(r.ctx, `UPDATE event SET live_stream_id = $2 WHERE id = $1`, eventID, id); err != nil {
				return err
			}
		}
		if err := r.liveComments(tx, id, s.host, s.started, s.comments); err != nil {
			return err
		}
	}
	return nil
}

// created is when a stream row began: 20 minutes before it went live, else the fallback.
func created(started *time.Time, fallback time.Time) time.Time {
	if started != nil {
		return started.Add(-20 * time.Minute)
	}
	return fallback
}

func provider(status string) any {
	if status == "scheduled" {
		return nil
	}
	return "mediamtx"
}

func channel(status, key string) any {
	if status == "scheduled" {
		return nil
	}
	return "live/" + key
}

// liveManifest is the playback address of a stream that is on air; an ended or
// waiting stream has none, and the app reads that as nothing to play.
func liveManifest(status string, manifest any) any {
	if status != "live" {
		return nil
	}
	return manifest
}

// shoppers0 names the i-th shopper of the RSVP people (index 0 is the walker).
func shoppers0(people []string, i int) string {
	if i+1 >= len(people) {
		return people[len(people)-1]
	}
	return people[i+1]
}

func (r *run) liveComments(tx pgx.Tx, streamID, host string, started *time.Time, comments []seedComment) error {
	if started == nil {
		return nil
	}
	for i, c := range comments {
		author := r.account[c.Author]
		if c.Author == "" {
			author = r.account[host]
		}
		id := seedID("live-comment", streamID, fmt.Sprint(i))
		if _, err := tx.Exec(r.ctx, `INSERT INTO live_comment (id, stream_id, author_id, body, pinned, created_at)
			VALUES ($1, $2, $3, $4, $5, $6)
			ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body, pinned = EXCLUDED.pinned, created_at = EXCLUDED.created_at`,
			id, streamID, author, c.Body, c.Pinned, started.Add(time.Duration(i+1)*3*time.Minute)); err != nil {
			return err
		}
	}
	return nil
}

func (r *run) liveTotals(tx pgx.Tx) error {
	t := &r.res.Live
	for _, q := range []struct {
		dst *int
		sql string
	}{
		{&t.FashionWeeks, `SELECT count(*) FROM fashion_week`},
		{&t.Events, `SELECT count(*) FROM event`},
		{&t.Rsvps, `SELECT count(*) FROM event_rsvp`},
		{&t.LiveStreams, `SELECT count(*) FROM live_stream`},
		{&t.LiveComments, `SELECT count(*) FROM live_comment`},
	} {
		if err := tx.QueryRow(r.ctx, q.sql).Scan(q.dst); err != nil {
			return err
		}
	}
	return nil
}

// walkerSocial gives an account the phone is signed in as an RSVP to tonight's
// runway, the push for the stream that is live, and the reminder for the
// runway, worded from the clock in Lagos so "today" and "tomorrow" are never typed.
func (r *run) walkerSocial(tx pgx.Tx, accountID string) error {
	event := seedID("event", "aso-oke-runway")
	if _, err := tx.Exec(r.ctx, `INSERT INTO event_rsvp (event_id, account_id, state, remind) VALUES ($1, $2, 'going', true)
		ON CONFLICT (event_id, account_id) DO NOTHING`, event, accountID); err != nil {
		return err
	}
	if _, err := tx.Exec(r.ctx, `UPDATE event SET
			going_count = (SELECT count(*) FROM event_rsvp WHERE event_id = event.id AND state = 'going'),
			interested_count = (SELECT count(*) FROM event_rsvp WHERE event_id = event.id AND state = 'interested')
		WHERE id = $1`, event); err != nil {
		return err
	}
	var start time.Time
	if err := tx.QueryRow(r.ctx, `SELECT starts_at FROM event WHERE id = $1`, event).Scan(&start); err != nil {
		return err
	}
	lagos := mustZone("Africa/Lagos")
	ny, nm, nd := r.now.In(lagos).Date()
	sy, sm, sd := start.In(lagos).Date()
	when := "starts tonight"
	if time.Date(sy, sm, sd, 0, 0, 0, 0, time.UTC).After(time.Date(ny, nm, nd, 0, 0, 0, 0, time.UTC)) {
		when = "starts tomorrow"
	}
	host := r.acc[liveHost]
	if err := r.noteOnce(tx, accountID, "live_started", seedID("live", "ankara-fittings-live"), host.DisplayName+" is live: Ankara Fittings Live",
		r.actor(liveHost), nil, 0.75, true); err != nil {
		return err
	}
	return r.noteOnce(tx, accountID, "event_reminder", event, "Aso Oke Runway "+when, r.actor(asoOkeHost), nil, 2, true)
}

// replay publishes an ended stream's recording as a replay post whose video
// is a Reel clip's ladder and whose poster is that clip's poster frame. A
// stream with no clip, or a clip not in ReelsDir, has no replay.
func (r *run) replay(tx pgx.Tx, streamID, key, host, title, reel string, ended *time.Time, views int) error {
	if reel == "" || ended == nil {
		return nil
	}
	cl, ok := r.loadClip(reel)
	if !ok {
		r.o.Logf("no clip for the %s replay: the stream has none (make seed-reels)", key)
		return nil
	}
	id := seedID("replay", key)
	var exists bool
	if err := tx.QueryRow(r.ctx, `SELECT EXISTS (SELECT 1 FROM post WHERE id = $1)`, id).Scan(&exists); err != nil {
		return err
	}
	if !exists {
		prefix := fmt.Sprintf("%s/media/video/%s/", r.prefix, reelPostID(reel))
		poster := prefix + "poster.jpg"
		jobID := seedID("replay-job", key)
		if err := repository.InsertReel(r.ctx, tx, repository.NewReel{ID: id, DesignerID: r.design[host], Caption: title, StyleTags: []string{"runway"},
			TurnaroundDays: 14, DurationMS: cl.durationMS, Width: cl.width, Height: cl.hgt, AltText: "Replay of " + title,
			SourceKey: prefix + "source.mp4", PosterKey: &poster, JobID: jobID, JobRequestID: jobID, OwnerID: r.account[host], Currency: "NGN"}); err != nil {
			return err
		}
		job, err := repository.LockTranscodeJob(r.ctx, tx, jobID)
		if err != nil {
			return err
		}
		if err := repository.FinishTranscode(r.ctx, tx, job, true, nil, &prefix, &poster, &cl.durationMS, nil); err != nil {
			return err
		}
		if _, err := tx.Exec(r.ctx, `UPDATE media_job SET source_deleted_at = now() WHERE id = $1`, jobID); err != nil {
			return err
		}
	}
	if _, err := tx.Exec(r.ctx, `UPDATE post SET kind = 'replay', created_at = $2, view_count = $3 WHERE id = $1`, id, *ended, views); err != nil {
		return err
	}
	_, err := tx.Exec(r.ctx, `UPDATE live_stream SET replay_post_id = $2 WHERE id = $1`, streamID, id)
	return err
}

// fashionWeekSlugs are the slugs the seed upserts.
func fashionWeekSlugs() ([]string, error) {
	var weeks []seedWeek
	if err := json.Unmarshal(fashionWeeksJSON, &weeks); err != nil {
		return nil, err
	}
	out := make([]string, len(weeks))
	for i, w := range weeks {
		out[i] = w.Slug
	}
	return out, nil
}
