package service_test

import (
	"context"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// Production's database is a round trip of about 39 ms from the API (N250), so a request's time is mostly its
// count of trips. These hold the slowest reads of the app to their budgets: the session check is one trip (the
// auth batch), and each budget below counts it.

// countTrips swaps e's pool for one that counts the round trips from now on. Each test reads once before it counts:
// that first read prepares the statements on the connection, as production's first request on one does (a batch
// prepares all of its new statements in one more trip).
func countTrips(t *testing.T, e *srEnv) *trips {
	t.Helper()
	cfg := e.s.DB.Pool.Config()
	count := &trips{}
	cfg.ConnConfig.Tracer = count
	pool, err := pgxpool.NewWithConfig(context.Background(), cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(pool.Close)
	e.s.DB = &repository.DB{Pool: pool}
	return count
}

func (c *trips) want(t *testing.T, what string, n int64) {
	t.Helper()
	if got := c.n.Swap(0); got != n {
		t.Errorf("%s made %d round trips, want %d", what, got, n)
	}
}

// GET /posts/{id} was three transactions, twelve trips: the kind, the post with its pictures, tags and counts, and
// the Reel are now one batch.
func TestPostDetailIsTheSessionAndOneRoundTrip(t *testing.T) {
	e := srSetup(t)
	ada, viewer := e.designer(t, "ada"), e.user(t, "viewer")
	e.adults(t, ada, viewer)
	post := e.garmentPost(t, ada, "Adire wrap dress")
	count := countTrips(t, e)
	e.call(t, viewer, "GET", "/api/v1/posts/"+post, nil)
	count.n.Store(0)

	r := e.call(t, viewer, "GET", "/api/v1/posts/"+post, nil)
	if r.Status != 200 || r.json(t)["id"] != post || r.json(t)["kind"] != "image" || len(r.json(t)["media"].([]any)) != 2 {
		t.Fatalf("post: %d %s", r.Status, r.Raw)
	}
	count.want(t, "GET /posts/{id}", 2)
	if r := e.call(t, viewer, "GET", "/api/v1/posts/00000000-0000-0000-0000-000000000000", nil); r.Status != 404 {
		t.Errorf("a missing post: %d %s, want 404", r.Status, r.Raw)
	}
	if r := e.call(t, viewer, "GET", "/api/v1/posts/not-a-uuid", nil); r.Status != 404 {
		t.Errorf("a malformed id: %d %s, want 404", r.Status, r.Raw)
	}
}

// GET /feed was a transaction of about ten trips: the ranking, then the snapshot and the page's cards in one more.
func TestFeedPageIsTheSessionAndTwoRoundTrips(t *testing.T) {
	e := srSetup(t)
	ada, viewer := e.designer(t, "ada"), e.user(t, "viewer")
	e.adults(t, ada, viewer)
	e.follow(t, viewer, ada)
	first, second := e.garmentPost(t, ada, "Adire wrap dress"), e.garmentPost(t, ada, "Aso oke agbada")
	count := countTrips(t, e)
	warm := e.call(t, viewer, "GET", "/api/v1/feed?tab=following&limit=1", nil)
	if next, _ := warm.json(t)["next_cursor"].(string); next != "" {
		e.call(t, viewer, "GET", "/api/v1/feed?tab=following&limit=1&cursor="+next, nil)
	}
	count.n.Store(0)

	page := e.call(t, viewer, "GET", "/api/v1/feed?tab=following&limit=1", nil)
	items := page.items(t)
	if page.Status != 200 || len(items) != 1 || items[0]["id"] != second {
		t.Fatalf("first page: %d %s", page.Status, page.Raw)
	}
	count.want(t, "the feed's first page", 3)
	next, _ := page.json(t)["next_cursor"].(string)
	if next == "" {
		t.Fatalf("no next cursor: %s", page.Raw)
	}
	page = e.call(t, viewer, "GET", "/api/v1/feed?tab=following&limit=1&cursor="+next, nil)
	if items := page.items(t); page.Status != 200 || len(items) != 1 || items[0]["id"] != first {
		t.Fatalf("second page: %d %s", page.Status, page.Raw)
	}
	count.want(t, "the feed's next page", 3)

	// Not interested leaves the post out of the page it was frozen in.
	if r := e.call(t, viewer, "POST", "/api/v1/posts/"+first+"/not-interested", nil); r.Status >= 300 {
		t.Fatalf("not interested: %d %s", r.Status, r.Raw)
	}
	count.n.Store(0)
	page = e.call(t, viewer, "GET", "/api/v1/feed?tab=following&limit=1&cursor="+next, nil)
	if items := page.items(t); page.Status != 200 || len(items) != 0 {
		t.Fatalf("a hidden post on the frozen page: %d %s", page.Status, page.Raw)
	}
	page = e.call(t, viewer, "GET", "/api/v1/feed?tab=for_you", nil)
	if items := page.items(t); page.Status != 200 || len(items) != 1 || items[0]["id"] != second {
		t.Fatalf("for you: %d %s", page.Status, page.Raw)
	}
	count.n.Store(0)
}

// GET /me/sessions was a transaction of five trips: the sessions with their measurements and poses are one statement.
func TestSessionsListIsTheSessionAndOneRoundTrip(t *testing.T) {
	e := srSetup(t)
	ada := e.cbPerson(t, "ada")
	e.tape(t, ada, 70)
	e.tape(t, ada, 72)
	count := countTrips(t, e)
	e.call(t, ada, "GET", "/api/v1/me/sessions", nil)
	count.n.Store(0)

	r := e.call(t, ada, "GET", "/api/v1/me/sessions", nil)
	items := r.items(t)
	if r.Status != 200 || len(items) != 2 {
		t.Fatalf("sessions: %d %s", r.Status, r.Raw)
	}
	for _, s := range items {
		if ms, _ := s["measurements"].([]any); len(ms) != 2 {
			t.Errorf("session %v carries %d measurements, want 2: %s", s["id"], len(ms), r.Raw)
		}
	}
	if w := latestWaist(t, map[string]any{"latest": items[0]["measurements"]}); w != 72 {
		t.Errorf("newest session's waist %v, want 72", w)
	}
	count.want(t, "GET /me/sessions", 2)
}

// GET /inbox was a transaction of five to seven trips: the page of entries, then every row's parts in one more.
func TestInboxIsTheSessionAndTwoRoundTrips(t *testing.T) {
	e := srSetup(t)
	u := srAdults(t, e, false, "owner", "ada", "bola")
	owner, ada, bola := u[0], u[1], u[2]
	if r := srStrangerGroup(t, e, owner, "Fittings", ada, bola); r.Status != 201 {
		t.Fatalf("group: %d %s", r.Status, r.Raw)
	}
	count := countTrips(t, e)
	e.call(t, owner, "GET", "/api/v1/inbox", nil)
	count.n.Store(0)

	r := e.call(t, owner, "GET", "/api/v1/inbox", nil)
	items := r.items(t)
	if r.Status != 200 || len(items) != 1 || items[0]["title"] != "Fittings" || len(items[0]["participants"].([]any)) != 2 {
		t.Fatalf("inbox: %d %s", r.Status, r.Raw)
	}
	count.want(t, "GET /inbox", 3)
	e.call(t, ada, "GET", "/api/v1/inbox", nil) // ada's first request warms her own reads too
	count.n.Store(0)
	if r := e.call(t, ada, "GET", "/api/v1/inbox", nil); r.Status != 200 || len(r.items(t)) != 0 {
		t.Fatalf("an empty primary folder: %d %s", r.Status, r.Raw)
	}
	count.want(t, "an empty GET /inbox", 2)
}

// live_reaper runs every minute and was six transactions, eighteen trips, with no stream open: one now.
func TestLiveReaperWithNoStreamOpenIsOneRoundTrip(t *testing.T) {
	e := srSetup(t)
	count := countTrips(t, e)
	for range 2 {
		count.n.Store(0)
		if err := e.s.LiveReaper(context.Background()); err != nil {
			t.Fatal(err)
		}
	}
	count.want(t, "live_reaper with no stream open", 1)

	// A stream scheduled for tomorrow has nothing to reap yet; one due within the half hour opens its channel.
	e.designer(t, "host")
	e.exec(t, `INSERT INTO live_stream (host_id, title, scheduled_at, status) SELECT id, 'Tomorrow', $1, 'scheduled' FROM designer_profile`,
		e.clock.now().Add(24*time.Hour))
	count.n.Store(0)
	if err := e.s.LiveReaper(context.Background()); err != nil {
		t.Fatal(err)
	}
	count.want(t, "live_reaper with a stream scheduled for tomorrow", 1)
	e.exec(t, `UPDATE live_stream SET scheduled_at = $1`, e.clock.now().Add(20*time.Minute))
	if err := e.s.LiveReaper(context.Background()); err != nil {
		t.Fatal(err)
	}
	if count.n.Swap(0) <= 1 {
		t.Error("live_reaper skipped a stream whose channel is due")
	}
}

// GET /explore was a transaction of nine trips: the ranking, then the snapshot and the page's posts in one more.
func TestExplorePageIsTheSessionAndTwoRoundTrips(t *testing.T) {
	e := srSetup(t)
	ada, viewer := e.designer(t, "ada"), e.user(t, "viewer")
	e.adults(t, ada, viewer)
	first, second := e.garmentPost(t, ada, "Adire wrap dress"), e.garmentPost(t, ada, "Aso oke agbada")
	count := countTrips(t, e)
	warm := e.call(t, viewer, "GET", "/api/v1/explore?limit=1", nil)
	if next, _ := warm.json(t)["next_cursor"].(string); next != "" {
		e.call(t, viewer, "GET", "/api/v1/explore?limit=1&cursor="+next, nil)
	}
	e.call(t, viewer, "GET", "/api/v1/explore?limit=1&near_me=true", nil)
	count.n.Store(0)

	page := e.call(t, viewer, "GET", "/api/v1/explore?limit=1", nil)
	if items := page.items(t); page.Status != 200 || len(items) != 1 || items[0]["id"] != second {
		t.Fatalf("first page: %d %s", page.Status, page.Raw)
	}
	count.want(t, "explore's first page", 3)
	next, _ := page.json(t)["next_cursor"].(string)
	page = e.call(t, viewer, "GET", "/api/v1/explore?limit=1&cursor="+next, nil)
	if items := page.items(t); page.Status != 200 || len(items) != 1 || items[0]["id"] != first {
		t.Fatalf("second page: %d %s", page.Status, page.Raw)
	}
	count.want(t, "explore's next page", 3)
	if r := e.call(t, viewer, "GET", "/api/v1/explore?limit=1&near_me=true", nil); r.Status != 200 || len(r.items(t)) != 1 {
		t.Fatalf("near me: %d %s", r.Status, r.Raw)
	}
	count.want(t, "explore near me", 4)

	// Not interested leaves the post out of the page it was frozen in.
	if r := e.call(t, viewer, "POST", "/api/v1/posts/"+first+"/not-interested", nil); r.Status >= 300 {
		t.Fatalf("not interested: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, viewer, "GET", "/api/v1/explore?limit=1&cursor="+next, nil); r.Status != 200 || len(r.items(t)) != 0 {
		t.Fatalf("a hidden post on a frozen page: %d %s", r.Status, r.Raw)
	}
}
