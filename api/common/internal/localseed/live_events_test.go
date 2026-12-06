package localseed

import (
	"context"
	"encoding/json"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// The live and event seed is read back through the service the screens call.
func TestLiveAndEventSeedReadsBackThroughTheService(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	store := newStore()
	spec, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	phone := addAccount(t, db, "phone.user@example.com", "phone.user")
	o := options(writeImages(t, spec), true)
	first, err := Run(ctx, db, store, o)
	if err != nil {
		t.Fatal(err)
	}
	second, err := Run(ctx, db, store, o)
	if err != nil {
		t.Fatal(err)
	}
	if first.Live != second.Live {
		t.Fatalf("a second run changed the live and event rows: %+v vs %+v", first.Live, second.Live)
	}
	var weeks []seedWeek
	if err := json.Unmarshal(fashionWeeksJSON, &weeks); err != nil || len(weeks) != 10 {
		t.Fatalf("the research holds %d weeks (%v)", len(weeks), err)
	}
	if got := first.Live; got.FashionWeeks != 10 || got.Events != 7 || got.LiveStreams != 4 || got.LiveComments != 11 || got.Rsvps < 40 {
		t.Fatalf("seed totals: %+v", got)
	}

	s := &service.Services{DB: db, Store: store, Config: &config.Config{}, Now: time.Now}
	principal := func(username string) *service.Principal {
		var p *service.Principal
		if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
			id, err := repository.AccountByUsername(ctx, tx, username)
			if err != nil {
				return err
			}
			p, err = repository.LoadPrincipal(ctx, tx, id)
			return err
		}); err != nil {
			t.Fatal(err)
		}
		return p
	}
	phoneP := principal("phone.user")
	_ = phone

	// Live: one stream on air with its chat, the runway's stream waiting, replays absent until video exists.
	live, err := s.LiveList(ctx, phoneP, service.Paging{Limit: 20})
	if err != nil {
		t.Fatal(err)
	}
	if len(live.Now) != 1 || live.Now[0].Title != "Ankara Fittings Live" || live.Now[0].Host.Username != liveHost || live.Now[0].Status != "live" {
		t.Fatalf("live now: %+v", live.Now)
	}
	if live.Now[0].Playback != nil {
		t.Fatalf("the list hands a viewer the playback address: %+v", live.Now[0].Playback)
	}
	joined, err := s.JoinLive(ctx, phoneP, live.Now[0].ID)
	if err != nil || joined.Playback == nil || !strings.HasPrefix(joined.Playback.ManifestURL, "http://192.168.100.30:8888/live/ankara-fittings-live/") {
		t.Fatalf("a stream on air has a playback address on the compose HLS port: %+v %v", joined, err)
	}
	if len(live.Upcoming) != 1 || live.Upcoming[0].Title != "Aso Oke Runway Live" || live.Upcoming[0].ScheduledAt == nil || !live.Upcoming[0].ScheduledAt.After(time.Now()) {
		t.Fatalf("upcoming: %+v", live.Upcoming)
	}
	if len(live.Replays) != 0 {
		t.Fatalf("a replay with no video was seeded: %+v", live.Replays)
	}
	comments, err := s.LiveComments(ctx, phoneP, live.Now[0].ID, "", 50)
	if err != nil || len(comments.Items) != 7 || !comments.Items[0].Pinned || comments.Items[0].Author.Username != liveHost {
		t.Fatalf("the live chat: %+v %v", comments.Items, err)
	}
	seen := map[string]bool{}
	for _, c := range comments.Items {
		if seen[c.Body] {
			t.Fatalf("a comment is repeated: %q", c.Body)
		}
		seen[c.Body] = true
	}

	// Ended streams: the host's summary figures agree with the rows.
	host := principal(liveHost)
	var ended, withComments int
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		rows, err := tx.Query(ctx, `SELECT l.id::text, l.peak_viewers, l.unique_viewers, l.comment_count, l.ended_at - l.started_at,
				(SELECT count(*) FROM live_comment c WHERE c.stream_id = l.id), l.status
			FROM live_stream l WHERE l.status = 'ended'`)
		if err != nil {
			return err
		}
		defer rows.Close()
		for rows.Next() {
			var id, status string
			var peak, unique, stored, rowsOf int
			var dur time.Duration
			if err := rows.Scan(&id, &peak, &unique, &stored, &dur, &rowsOf, &status); err != nil {
				return err
			}
			ended++
			if unique < peak || peak == 0 || dur <= 0 {
				t.Errorf("stream %s: peak %d unique %d duration %v", id, peak, unique, dur)
			}
			if rowsOf > 0 {
				withComments++
				if rowsOf != stored {
					t.Errorf("stream %s: comment_count %d but %d comments", id, stored, rowsOf)
				}
			}
		}
		return rows.Err()
	}); err != nil {
		t.Fatal(err)
	}
	if ended != 2 || withComments != 1 {
		t.Fatalf("ended streams %d, with comments %d", ended, withComments)
	}
	var lastWeek string
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT id::text FROM live_stream WHERE title = 'Ankara Fittings Live' AND status = 'ended'`).Scan(&lastWeek)
	}); err != nil {
		t.Fatal(err)
	}
	sum, err := s.LiveSummary(ctx, host, lastWeek)
	if err != nil || sum.Status != "ended" || sum.PeakViewers != 214 || sum.UniqueViewer != 389 || sum.CommentCount != 4 || sum.DurationS <= 0 || sum.Replay.State != "none" {
		t.Fatalf("summary: %+v %v", sum, err)
	}

	// Events: soonest first, each with its own going count, dates inside the fashion week they name.
	listed, err := s.Events(ctx, phoneP, service.EventQuery{From: ptr(time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC))}, service.Paging{Limit: 50})
	if err != nil {
		t.Fatal(err)
	}
	page := listed.(struct {
		Items      []model.Event `json:"items"`
		NextCursor *string       `json:"next_cursor"`
	})
	if len(page.Items) != 7 {
		t.Fatalf("events: %d", len(page.Items))
	}
	going := map[int]string{}
	var previous time.Time
	for _, e := range page.Items {
		if e.StartsAt.Before(previous) {
			t.Fatalf("events are not soonest first at %s", e.Title)
		}
		previous = e.StartsAt
		if prev, dup := going[e.GoingCount]; dup {
			t.Fatalf("%q and %q both have %d going: the counts must differ per event", prev, e.Title, e.GoingCount)
		}
		going[e.GoingCount] = e.Title
		var rows, interested int
		if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
			return tx.QueryRow(ctx, `SELECT count(*) FILTER (WHERE state = 'going'), count(*) FILTER (WHERE state = 'interested') FROM event_rsvp WHERE event_id = $1`, e.ID).Scan(&rows, &interested)
		}); err != nil {
			t.Fatal(err)
		}
		if rows != e.GoingCount || interested != e.InterestedCount {
			t.Fatalf("%s: counts %d/%d, rows %d/%d", e.Title, e.GoingCount, e.InterestedCount, rows, interested)
		}
		if e.FashionWeek != nil {
			w, err := s.FashionWeek(ctx, phoneP, e.FashionWeek.Slug)
			if err != nil {
				t.Fatal(err)
			}
			from, _ := time.Parse("2006-01-02", w.StartsOn)
			to, _ := time.Parse("2006-01-02", w.EndsOn)
			if e.StartsAt.Before(from) || e.EndsAt.After(to.Add(24*time.Hour)) {
				t.Fatalf("%q (%s to %s) is outside %q (%s to %s)", e.Title, e.StartsAt, e.EndsAt, w.Name, w.StartsOn, w.EndsOn)
			}
		}
	}
	// The runway the phone is going to, with its six attendees and the phone's own RSVP.
	var runway *model.Event
	for i := range page.Items {
		if page.Items[i].Title == "Aso Oke Runway" {
			runway = &page.Items[i]
		}
	}
	if runway == nil || runway.MyRsvp == nil || runway.MyRsvp.State != "going" || runway.Host == nil || runway.Host.Username != asoOkeHost || runway.Live == nil || runway.Live.Status != "scheduled" {
		t.Fatalf("the runway: %+v", runway)
	}
	att, err := s.Attendees(ctx, principal(asoOkeHost), runway.ID, "", service.Paging{Limit: 50})
	if err != nil {
		t.Fatal(err)
	}
	if n := len(att.(struct {
		Items      []model.Attendee `json:"items"`
		NextCursor *string          `json:"next_cursor"`
	}).Items); n != runway.GoingCount || n < 6 {
		t.Fatalf("attendees %d, going %d", n, runway.GoingCount)
	}
	// Fashion weeks: the hub reads the research; the week with a running event lists it.
	hub, err := s.FashionWeeks(ctx, phoneP, service.Paging{Limit: 50})
	if err != nil {
		t.Fatal(err)
	}
	if n := len(hub.(struct {
		Items      []model.FashionWeek `json:"items"`
		NextCursor *string             `json:"next_cursor"`
	}).Items); n != 10 {
		t.Fatalf("hub: %d", n)
	}
	dakar, err := s.FashionWeek(ctx, phoneP, "dakar-fashion-week")
	if err != nil || len(dakar.Events) != 2 || dakar.StartsOn != "2026-12-01" || dakar.EndsOn != "2026-12-06" {
		t.Fatalf("dakar fashion week: %+v %v", dakar, err)
	}

	// The phone's activity sheet carries the live push and the reminder, once, worded from the clock.
	var notes []string
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		rows, err := tx.Query(ctx, `SELECT kind || ': ' || text FROM notification WHERE account_id = $1 AND kind IN ('live_started', 'event_reminder') ORDER BY kind`, phoneP.AccountID)
		if err != nil {
			return err
		}
		defer rows.Close()
		for rows.Next() {
			var n string
			if err := rows.Scan(&n); err != nil {
				return err
			}
			notes = append(notes, n)
		}
		return rows.Err()
	}); err != nil {
		t.Fatal(err)
	}
	if len(notes) != 2 || notes[0] != "event_reminder: Aso Oke Runway starts tonight" && notes[0] != "event_reminder: Aso Oke Runway starts tomorrow" ||
		!strings.HasPrefix(notes[1], "live_started: Aisha Garba Atelier is live") {
		t.Fatalf("notifications: %v", notes)
	}
}

func ptr[T any](v T) *T { return &v }
