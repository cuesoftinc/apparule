package service_test

import (
	"context"
	"fmt"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/tryon"
)

// A shopper who leaves Try On while the fit is made is told once it is ready, and the notice opens the post; one who
// stays and receives the fit in the app is not told again.
func TestALeftTryOnFitIsNotifiedOnceWhenReady(t *testing.T) {
	e := srSetup(t)
	ctx := context.Background()
	ada, viewer := e.designer(t, "ada"), e.user(t, "viewer")
	e.adults(t, ada, viewer)
	fake := &tryon.Fake{}
	e.s.TryOnFitter = fake
	post := e.garmentPost(t, ada, "Ankara mermaid dress")
	job := e.outbox(t, kafka.EventTryOnGarmentRequested)[0]["job_id"].(string)
	e.deliverAs(t, kafka.EventTryOnGarmentResult, job, garmentReady(post, job), e.s.OnGarmentResult)
	ready(e.env, t, viewer)
	height := 170.0
	if _, err := e.s.CreateManualSession(ctx, viewer, []service.ManualInput{{Name: "bust", ValueCM: 92}, {Name: "waist", ValueCM: 74}, {Name: "hip", ValueCM: 100}}, &height, nil, ""); err != nil {
		t.Fatal(err)
	}
	// watches counts the shopper's watches of the post, done ones too; open counts those not yet done.
	watches := func() int {
		return e.scalar(t, `SELECT count(*) FROM try_on_watch WHERE account_id = $1 AND post_id = $2`, viewer.AccountID, post)
	}
	open := func() int {
		return e.scalar(t, `SELECT count(*) FROM try_on_watch WHERE account_id = $1 AND post_id = $2 AND notified_at IS NULL`, viewer.AccountID, post)
	}
	pass := func() service.TryOnWatchCounts {
		n, err := e.s.FinishTryOnWatches(ctx)
		if err != nil {
			t.Fatal(err)
		}
		return n
	}
	// The app stopped asking a while ago.
	leave := func() {
		e.exec(t, `UPDATE try_on_watch SET polled_at = now() - interval '3 minutes' WHERE account_id = $1`, viewer.AccountID)
	}
	fit := func() srReply { return e.call(t, viewer, "POST", "/api/v1/posts/"+post+"/try-on/fit", nil) }

	processing := func(tryon.FitRequest) (*tryon.FitResult, error) { return &tryon.FitResult{Status: "processing"}, nil }
	fake.Answer = processing
	if r := fit(); r.Status != 202 || open() != 1 {
		t.Fatalf("a fit being made is watched: %d %s, %d watches", r.Status, r.Raw, open())
	}
	// While the app keeps asking, the sweep leaves it alone.
	if n := pass(); n.Asked != 0 || len(fake.Calls()) != 1 {
		t.Fatalf("the sweep asked while the app was asking: %+v", n)
	}
	// A watch another pass holds is skipped, not waited for: two passes never ask for the same fit.
	leave()
	// The test pool is one connection, so the other pass holds the row on a connection of its own, past row-level
	// security as the sweep is.
	other, err := pgx.ConnectConfig(ctx, e.s.DB.Pool.Config().ConnConfig.Copy())
	if err != nil {
		t.Fatal(err)
	}
	defer other.Close(ctx)
	held, err := other.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	var locked int
	if _, err := held.Exec(ctx, `SELECT set_config('app.bypass_rls', 'on', true)`); err != nil {
		t.Fatal(err)
	}
	if err := held.QueryRow(ctx, `SELECT count(*) FROM (SELECT 1 FROM try_on_watch WHERE account_id = $1 FOR UPDATE) l`, viewer.AccountID).Scan(&locked); err != nil || locked != 1 {
		t.Fatalf("hold the watch: %d, %v", locked, err)
	}
	if n := pass(); n.Asked != 0 {
		t.Errorf("a held watch was asked for: %+v", n)
	}
	if err := held.Rollback(ctx); err != nil {
		t.Fatal(err)
	}
	// Still being made: asked, and watched on.
	if n := pass(); n.Asked != 1 || n.Notified != 0 || open() != 1 || len(fake.Calls()) != 2 {
		t.Fatalf("still processing: %+v, %d watches", n, open())
	}
	if n := pass(); n.Asked != 0 {
		t.Fatalf("a fit just asked for was asked again: %+v", n)
	}
	// Ready: stored, the shopper told once, the notice naming the post. The watch is kept, marked done.
	leave()
	fake.Answer = nil
	if n := pass(); n.Notified != 1 || open() != 0 || watches() != 1 || e.notices2(t, viewer.AccountID, service.KindTryOnReady) != 1 {
		t.Fatalf("ready: %+v, %d open, %d watches", n, open(), watches())
	}
	if e.scalar(t, `SELECT count(*) FROM garment_fit WHERE post_id = $1 AND account_id = $2`, post, viewer.AccountID) != 1 {
		t.Fatal("the fit made for the shopper was not stored")
	}
	if e.scalar(t, `SELECT count(*) FROM notification WHERE account_id = $1 AND kind = $2 AND payload_ref = $3`, viewer.AccountID, service.KindTryOnReady, post) != 1 {
		t.Fatal("the notice does not name the post")
	}
	sent := e.outbox(t, kafka.EventNotificationsCreated)
	var pushed int
	for _, m := range sent {
		if m["kind"] == service.KindTryOnReady {
			pushed++
			if ref := m["ref"].(map[string]any); ref["kind"] != "post" || ref["id"] != post {
				t.Fatalf("push ref: %v", ref)
			}
		}
	}
	if pushed != 1 {
		t.Fatalf("%d try on pushes", pushed)
	}
	leave()
	if n := pass(); n.Asked != 0 || n.Notified != 0 || e.notices2(t, viewer.AccountID, service.KindTryOnReady) != 1 {
		t.Fatalf("told twice: %+v", n)
	}
	// A late ask that found the same fit still processing (it raced the pass) does not watch it again, and a second
	// marker of the done watch is not the one that tells the shopper.
	hash := ""
	if err := e.s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		if err := tx.QueryRow(ctx, `SELECT measures_hash FROM try_on_watch WHERE account_id = $1`, viewer.AccountID).Scan(&hash); err != nil {
			return err
		}
		if err := repository.WatchTryOn(ctx, tx, viewer.AccountID, post, hash); err != nil {
			return err
		}
		done, err := repository.DoneTryOnWatch(ctx, tx, viewer.AccountID, post)
		if err == nil && done {
			t.Error("a done watch was marked done again")
		}
		return err
	}); err != nil {
		t.Fatal(err)
	}
	if open() != 0 {
		t.Fatal("a fit already told was watched again")
	}
	leave()
	if n := pass(); n.Asked != 0 || e.notices2(t, viewer.AccountID, service.KindTryOnReady) != 1 {
		t.Fatalf("a done watch was asked for again: %+v", n)
	}
	// The fit is cached now: asking again opens it and opens no watch.
	if r := fit(); r.Status != 200 || open() != 0 {
		t.Fatalf("cached fit: %d, %d open", r.Status, open())
	}

	// A new skin tone is a new fit. The shopper stays and the app receives it: no notice.
	if r := e.call(t, viewer, "PUT", "/api/v1/me/body/look", map[string]any{"skin_tone": "ebony"}); r.Status != 200 {
		t.Fatalf("choose a skin tone: %d %s", r.Status, r.Raw)
	}
	fake.Answer = processing
	if r := fit(); r.Status != 202 || open() != 1 || watches() != 1 {
		t.Fatalf("second fit: %d, %d open, %d watches", r.Status, open(), watches())
	}
	fake.Answer = nil
	if r := fit(); r.Status != 200 || open() != 0 {
		t.Fatalf("the app received the fit: %d, %d open", r.Status, open())
	}
	leave()
	if n := pass(); n.Asked != 0 || e.notices2(t, viewer.AccountID, service.KindTryOnReady) != 1 {
		t.Fatalf("a fit the app received was notified: %+v", n)
	}

	// A fit that can no longer be made ends quietly: the measurements are gone.
	if r := e.call(t, viewer, "PUT", "/api/v1/me/body/look", map[string]any{"skin_tone": "light"}); r.Status != 200 {
		t.Fatalf("choose a skin tone: %d %s", r.Status, r.Raw)
	}
	fake.Answer = processing
	if r := fit(); r.Status != 202 {
		t.Fatalf("third fit: %d", r.Status)
	}
	e.exec(t, `UPDATE post SET hidden_at = now() WHERE id = $1`, post)
	leave()
	if n := pass(); n.Ended != 1 || watches() != 0 || e.notices2(t, viewer.AccountID, service.KindTryOnReady) != 1 {
		t.Fatalf("a hidden post: %+v, %d watches", n, watches())
	}

	// A done watch is dropped with the hour too.
	e.exec(t, `UPDATE post SET hidden_at = NULL WHERE id = $1`, post)
	if r := fit(); r.Status != 202 {
		t.Fatalf("fit after the post is shown again: %d", r.Status)
	}
	fake.Answer = nil
	if r := fit(); r.Status != 200 || open() != 0 || watches() != 1 {
		t.Fatalf("received: %d, %d open, %d watches", r.Status, open(), watches())
	}
	e.exec(t, `UPDATE try_on_watch SET created_at = now() - interval '2 hours' WHERE account_id = $1`, viewer.AccountID)
	if n := pass(); n.Expired != 1 || watches() != 0 {
		t.Fatalf("an old done watch: %+v, %d watches", n, watches())
	}
	if r := e.call(t, viewer, "PUT", "/api/v1/me/body/look", map[string]any{"skin_tone": "deep"}); r.Status != 200 {
		t.Fatalf("choose a skin tone: %d %s", r.Status, r.Raw)
	}
	fake.Answer = processing

	// A watch past its hour is dropped.
	if r := fit(); r.Status != 202 {
		t.Fatalf("fourth fit: %d", r.Status)
	}
	e.exec(t, `UPDATE try_on_watch SET created_at = now() - interval '2 hours' WHERE account_id = $1`, viewer.AccountID)
	if n := pass(); n.Expired != 1 || watches() != 0 {
		t.Fatalf("an old watch: %+v", n)
	}

	// A fit the worker refused (422: failed in its window, or no draped garment) ends the watch: asking every pass for
	// the rest of the hour would start a new fit job in every window.
	if r := e.call(t, viewer, "PUT", "/api/v1/me/body/look", map[string]any{"skin_tone": "light_medium"}); r.Status != 200 {
		t.Fatalf("choose a skin tone: %d %s", r.Status, r.Raw)
	}
	if r := fit(); r.Status != 202 || open() != 1 {
		t.Fatalf("fifth fit: %d, %d open", r.Status, open())
	}
	fake.Answer = func(tryon.FitRequest) (*tryon.FitResult, error) {
		return nil, fmt.Errorf("%w: status 422", tryon.ErrRefused)
	}
	leave()
	before := len(fake.Calls())
	if n := pass(); n.Ended != 1 || watches() != 0 || len(fake.Calls()) != before+1 || e.notices2(t, viewer.AccountID, service.KindTryOnReady) != 1 {
		t.Fatalf("a refused fit: %+v, %d watches, %d calls", n, watches(), len(fake.Calls())-before)
	}
	if r := fit(); r.Status != 503 {
		t.Fatalf("the app still sees a refused fit as busy: %d %s", r.Status, r.Raw)
	}

	// The shopper changed their look after asking: the sweep ends the watch without starting the new fit or announcing it.
	fake.Answer = processing
	e.exec(t, `DELETE FROM try_on_watch WHERE account_id = $1`, viewer.AccountID)
	if r := e.call(t, viewer, "PUT", "/api/v1/me/body/look", map[string]any{"skin_tone": "very_deep"}); r.Status != 200 {
		t.Fatalf("choose a skin tone: %d %s", r.Status, r.Raw)
	}
	if r := fit(); r.Status != 202 || open() != 1 {
		t.Fatalf("sixth fit: %d, %d open", r.Status, open())
	}
	if r := e.call(t, viewer, "PUT", "/api/v1/me/body/look", map[string]any{"skin_tone": "ebony"}); r.Status != 200 {
		t.Fatalf("change the look: %d %s", r.Status, r.Raw)
	}
	leave()
	before = len(fake.Calls())
	if n := pass(); n.Ended != 1 || watches() != 0 || len(fake.Calls()) != before || e.notices2(t, viewer.AccountID, service.KindTryOnReady) != 1 {
		t.Fatalf("changed measures: %+v, %d watches, %d new calls", n, watches(), len(fake.Calls())-before)
	}
}
