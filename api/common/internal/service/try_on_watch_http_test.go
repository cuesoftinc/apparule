package service_test

import (
	"context"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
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
	watches := func() int {
		return e.scalar(t, `SELECT count(*) FROM try_on_watch WHERE account_id = $1 AND post_id = $2`, viewer.AccountID, post)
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
	if r := fit(); r.Status != 202 || watches() != 1 {
		t.Fatalf("a fit being made is watched: %d %s, %d watches", r.Status, r.Raw, watches())
	}
	// While the app keeps asking, the sweep leaves it alone.
	if n := pass(); n.Asked != 0 || len(fake.Calls()) != 1 {
		t.Fatalf("the sweep asked while the app was asking: %+v", n)
	}
	// Still being made: asked, and watched on.
	leave()
	if n := pass(); n.Asked != 1 || n.Notified != 0 || watches() != 1 || len(fake.Calls()) != 2 {
		t.Fatalf("still processing: %+v, %d watches", n, watches())
	}
	if n := pass(); n.Asked != 0 {
		t.Fatalf("a fit just asked for was asked again: %+v", n)
	}
	// Ready: stored, the shopper told once, the notice naming the post.
	leave()
	fake.Answer = nil
	if n := pass(); n.Notified != 1 || watches() != 0 || e.notices2(t, viewer.AccountID, service.KindTryOnReady) != 1 {
		t.Fatalf("ready: %+v, %d watches", n, watches())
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
	if n := pass(); n.Notified != 0 || e.notices2(t, viewer.AccountID, service.KindTryOnReady) != 1 {
		t.Fatalf("told twice: %+v", n)
	}
	// The fit is cached now: asking again opens it and watches nothing.
	if r := fit(); r.Status != 200 || watches() != 0 {
		t.Fatalf("cached fit: %d, %d watches", r.Status, watches())
	}

	// A new skin tone is a new fit. The shopper stays and the app receives it: no notice.
	if r := e.call(t, viewer, "PUT", "/api/v1/me/body/look", map[string]any{"skin_tone": "ebony"}); r.Status != 200 {
		t.Fatalf("choose a skin tone: %d %s", r.Status, r.Raw)
	}
	fake.Answer = processing
	if r := fit(); r.Status != 202 || watches() != 1 {
		t.Fatalf("second fit: %d, %d watches", r.Status, watches())
	}
	fake.Answer = nil
	if r := fit(); r.Status != 200 || watches() != 0 {
		t.Fatalf("the app received the fit: %d, %d watches", r.Status, watches())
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

	// A watch past its hour is dropped.
	e.exec(t, `UPDATE post SET hidden_at = NULL WHERE id = $1`, post)
	if r := fit(); r.Status != 202 {
		t.Fatalf("fourth fit: %d", r.Status)
	}
	e.exec(t, `UPDATE try_on_watch SET created_at = now() - interval '2 hours' WHERE account_id = $1`, viewer.AccountID)
	if n := pass(); n.Expired != 1 || watches() != 0 {
		t.Fatalf("an old watch: %+v", n)
	}
}
