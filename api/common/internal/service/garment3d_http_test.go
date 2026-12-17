package service_test

import (
	"context"
	"errors"
	"github.com/alicebob/miniredis/v2"
	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/capability"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/tryon"
)

// garmentPost publishes a two-picture photo post as who through the route.
func (e *srEnv) garmentPost(t *testing.T, who *service.Principal, caption string) string {
	t.Helper()
	r := e.call(t, who, "POST", "/api/v1/posts", map[string]any{"caption": caption, "media": []any{
		map[string]any{"media_id": e.upload2(t, who), "alt_text": "front"}, map[string]any{"media_id": e.upload2(t, who), "alt_text": "back"}}})
	if r.Status != 201 {
		t.Fatalf("post: %d %s", r.Status, r.Raw)
	}
	return r.json(t)["id"].(string)
}

func garmentReady(postID, jobID string) map[string]any {
	base := "apparule/test/tryon/garments/" + postID + "/"
	return map[string]any{"job_id": jobID, "post_id": postID, "sketch_id": nil, "status": "ready", "glb_key": base + "garment.glb",
		"preview_key": base + "preview.jpg", "design_key": base + "design.json", "wearer": "female", "base_colour": "#3b4f7a", "reason": nil}
}

func (e *srEnv) adults(t *testing.T, who ...*service.Principal) {
	t.Helper()
	for _, p := range who {
		e.adult(t, p)
	}
}

// jobOf is the job id of the garment request queued for a post.
func (e *srEnv) jobOf(t *testing.T, table, idCol, id string) string {
	t.Helper()
	var job string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT job_id FROM `+table+` WHERE `+idCol+` = $1`, id).Scan(&job)
	})
	return job
}

func TestPublishingAPhotoPostQueuesItFor3DAndAResultTurnsTryOnOn(t *testing.T) {
	e := srSetup(t)
	ada, viewer := e.designer(t, "ada"), e.user(t, "viewer")
	e.adults(t, ada, viewer)

	post := e.garmentPost(t, ada, "Ankara mermaid dress\nhand beaded")
	events := e.outbox(t, kafka.EventTryOnGarmentRequested)
	if len(events) != 1 {
		t.Fatalf("garment requests after one post: %d", len(events))
	}
	req := events[0]
	images, _ := req["images"].([]any)
	if req["post_id"] != post || req["sketch_id"] != nil || req["source"] != "post" || req["wearer_hint"] != nil ||
		req["title"] != "Ankara mermaid dress" || len(images) != 2 || !strings.HasPrefix(images[0].(string), "apparule/test/media/"+post+"/0") {
		t.Fatalf("request: %v", req)
	}
	job := req["job_id"].(string)

	// Queued: the look answers with the status and no files, the post is not try-on ready.
	r := e.call(t, viewer, "GET", "/api/v1/posts/"+post+"/try-on", nil)
	g, _ := r.json(t)["garment_3d"].(map[string]any)
	if r.Status != 200 || g["status"] != "queued" || g["kind"] != "post" || g["glb_url"] != nil || g["preview_url"] != nil {
		t.Fatalf("queued look: %d %s", r.Status, r.Raw)
	}
	if got := e.call(t, viewer, "GET", "/api/v1/posts/"+post, nil).json(t); got["try_on_ready"] != false {
		t.Fatalf("queued post: %v", got["try_on_ready"])
	}

	// A result for another job, or naming files outside this environment, never turns it on.
	e.deliverAs(t, kafka.EventTryOnGarmentResult, "other-1", garmentReady(post, "00000000-0000-4000-8000-00000000dead"), e.s.OnGarmentResult)
	if n := e.scalar(t, `SELECT count(*) FROM post_garment3d WHERE post_id = $1 AND status = 'queued'`, post); n != 1 {
		t.Fatalf("a stale job's result changed the row: %d", n)
	}

	e.deliverAs(t, kafka.EventTryOnGarmentResult, job, garmentReady(post, job), e.s.OnGarmentResult)
	r = e.call(t, viewer, "GET", "/api/v1/posts/"+post+"/try-on", nil)
	g, _ = r.json(t)["garment_3d"].(map[string]any)
	if g["status"] != "ready" || g["wearer"] != "female" || g["base_colour"] != "#3b4f7a" ||
		!strings.Contains(g["glb_url"].(string), "garment.glb") || !strings.Contains(g["preview_url"].(string), "preview.jpg") {
		t.Fatalf("ready look: %s", r.Raw)
	}
	// No fabrics or colours were described: Try On still answers, with empty options.
	if body := r.json(t); len(body["fabrics"].([]any)) != 0 || len(body["colours"].([]any)) != 0 {
		t.Fatalf("options: %v", body)
	}
	for _, path := range []string{"/api/v1/posts/" + post, "/api/v1/explore", "/api/v1/profiles/" + ada.Username + "/posts"} {
		body := e.call(t, viewer, "GET", path, nil).json(t)
		var posts []map[string]any
		if items, ok := body["items"].([]any); ok {
			for _, it := range items {
				posts = append(posts, it.(map[string]any))
			}
		} else {
			posts = append(posts, body)
		}
		found := false
		for _, p := range posts {
			if p["id"] == post {
				found = true
				if p["try_on_ready"] != true {
					t.Errorf("%s: try_on_ready = %v", path, p["try_on_ready"])
				}
			}
		}
		if !found {
			t.Errorf("%s did not list the post", path)
		}
	}

	// A later failed result for the same job changes nothing.
	failed := map[string]any{"job_id": job, "post_id": post, "status": "failed", "reason": "late"}
	e.deliverAs(t, kafka.EventTryOnGarmentResult, "late-1", failed, e.s.OnGarmentResult)
	if n := e.scalar(t, `SELECT count(*) FROM post_garment3d WHERE post_id = $1 AND status = 'ready'`, post); n != 1 {
		t.Fatalf("a repeated result changed a ready garment: %d", n)
	}
}

func TestAResultNamingForeignFilesFailsTheGarment(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	post := e.garmentPost(t, ada, "Linen set")
	job := e.outbox(t, kafka.EventTryOnGarmentRequested)[0]["job_id"].(string)
	bad := garmentReady(post, job)
	bad["glb_key"] = "someone-else/garment.glb"
	e.deliverAs(t, kafka.EventTryOnGarmentResult, job, bad, e.s.OnGarmentResult)
	if n := e.scalar(t, `SELECT count(*) FROM post_garment3d WHERE post_id = $1 AND status = 'failed' AND reason = 'result_rejected' AND glb_key IS NULL`, post); n != 1 {
		t.Fatalf("foreign key kept: %d", n)
	}
	// A worker's own failure is stored with its reason and no files.
	post2 := e.garmentPost(t, ada, "Wrap dress")
	job2 := e.outbox(t, kafka.EventTryOnGarmentRequested)[0]["job_id"].(string)
	e.deliverAs(t, kafka.EventTryOnGarmentResult, job2, map[string]any{"job_id": job2, "post_id": post2, "status": "failed", "reason": "No garment found"}, e.s.OnGarmentResult)
	if n := e.scalar(t, `SELECT count(*) FROM post_garment3d WHERE post_id = $1 AND status = 'failed' AND reason = 'No garment found'`, post2); n != 1 {
		t.Fatalf("failure not stored: %d", n)
	}
	// A result that could not be applied fails the open job.
	post3 := e.garmentPost(t, ada, "Kaftan")
	job3 := e.outbox(t, kafka.EventTryOnGarmentRequested)[0]["job_id"].(string)
	if err := e.s.OnGarmentResultFailed(context.Background(), []byte(`{"job_id":"`+job3+`"}`), errors.New("boom")); err != nil {
		t.Fatal(err)
	}
	if n := e.scalar(t, `SELECT count(*) FROM post_garment3d WHERE post_id = $1 AND status = 'failed'`, post3); n != 1 {
		t.Fatalf("unapplied result left the job open: %d", n)
	}
}

func TestBackfillQueuesEveryPublishedPhotoPostOnceAndNothingElse(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	has := e.garmentPost(t, ada, "Already queued")
	e.outbox(t, kafka.EventTryOnGarmentRequested)

	// Three older posts with pictures but no garment row, one hidden, one with no pictures, one Reel.
	var old [3]string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		for i := range old {
			if err := tx.QueryRow(ctx, `INSERT INTO post (designer_id, caption, turnaround_days) VALUES ($1, $2, 7) RETURNING id`, *ada.DesignerID, "old look").Scan(&old[i]); err != nil {
				return err
			}
			if _, err := tx.Exec(ctx, `INSERT INTO post_media (post_id, position, object_key, alt_text, width, height) VALUES ($1, 0, $2, 'x', 10, 10), ($1, 1, $3, 'x', 10, 10)`,
				old[i], "apparule/test/media/"+old[i]+"/0.jpg", "apparule/test/media/"+old[i]+"/1.jpg"); err != nil {
				return err
			}
		}
		_, err := tx.Exec(ctx, `UPDATE post SET hidden_at = now() WHERE id = $1`, old[2])
		return err
	})
	e.exec(t, `INSERT INTO post (designer_id, caption, turnaround_days) VALUES ($1, 'no pictures', 7)`, *ada.DesignerID)
	if err := e.s.Garment3DBackfill(context.Background()); err != nil {
		t.Fatal(err)
	}
	got := e.outbox(t, kafka.EventTryOnGarmentRequested)
	if len(got) != 2 {
		t.Fatalf("backfill queued %d, want the 2 visible old posts", len(got))
	}
	for _, g := range got {
		if g["post_id"] == has || g["post_id"] == old[2] || len(g["images"].([]any)) != 2 {
			t.Fatalf("backfilled %v", g)
		}
	}
	if err := e.s.Garment3DBackfill(context.Background()); err != nil {
		t.Fatal(err)
	}
	if again := e.outbox(t, kafka.EventTryOnGarmentRequested); len(again) != 0 {
		t.Fatalf("a second pass queued %d", len(again))
	}
}

func TestBackfillRequeuesOpenGarmentsOnlyWhenAsked(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	lost := e.garmentPost(t, ada, "Request the worker dropped")
	done := e.garmentPost(t, ada, "Already converted")
	first := e.outbox(t, kafka.EventTryOnGarmentRequested)
	if len(first) != 2 {
		t.Fatalf("two posts queued %d", len(first))
	}
	oldJob := map[string]string{}
	for _, g := range first {
		oldJob[g["post_id"].(string)] = g["job_id"].(string)
	}
	e.deliverAs(t, kafka.EventTryOnGarmentResult, oldJob[done], garmentReady(done, oldJob[done]), e.s.OnGarmentResult)

	if err := e.s.Garment3DBackfill(context.Background()); err != nil {
		t.Fatal(err)
	}
	if got := e.outbox(t, kafka.EventTryOnGarmentRequested); len(got) != 0 {
		t.Fatalf("a backfill that was not asked to requeue queued %d", len(got))
	}

	e.s.Config.TryOn.RequeueGarments = "queued"
	defer func() { e.s.Config.TryOn.RequeueGarments = "" }()
	if err := e.s.Garment3DBackfill(context.Background()); err != nil {
		t.Fatal(err)
	}
	got := e.outbox(t, kafka.EventTryOnGarmentRequested)
	if len(got) != 1 || got[0]["post_id"] != lost || got[0]["job_id"] == oldJob[lost] {
		t.Fatalf("requeue sent %v, want one new job for %s", got, lost)
	}
	newJob := got[0]["job_id"].(string)
	if n := e.scalar(t, `SELECT count(*) FROM post_garment3d WHERE post_id = $1 AND status = 'queued' AND job_id = $2`, lost, newJob); n != 1 {
		t.Fatalf("the row does not hold the new job: %d", n)
	}
	if n := e.scalar(t, `SELECT count(*) FROM post_garment3d WHERE post_id = $1 AND status = 'ready'`, done); n != 1 {
		t.Fatalf("a ready garment was touched: %d", n)
	}
	e.deliverAs(t, kafka.EventTryOnGarmentResult, oldJob[lost], garmentReady(lost, oldJob[lost]), e.s.OnGarmentResult)
	if n := e.scalar(t, `SELECT count(*) FROM post_garment3d WHERE post_id = $1 AND status = 'queued'`, lost); n != 1 {
		t.Fatalf("the dropped job's late result changed the row: %d", n)
	}
	e.deliverAs(t, kafka.EventTryOnGarmentResult, newJob, garmentReady(lost, newJob), e.s.OnGarmentResult)
	if n := e.scalar(t, `SELECT count(*) FROM post_garment3d WHERE post_id = $1 AND status = 'ready'`, lost); n != 1 {
		t.Fatalf("the new job's result did not finish the row: %d", n)
	}

	broken := e.garmentPost(t, ada, "Failed to start")
	brokenJob := e.outbox(t, kafka.EventTryOnGarmentRequested)[0]["job_id"].(string)
	e.exec(t, `UPDATE post_garment3d SET status = 'failed', reason = 'StageError' WHERE post_id = $1 AND job_id = $2`, broken, brokenJob)
	if err := e.s.Garment3DBackfill(context.Background()); err != nil {
		t.Fatal(err)
	}
	if got := e.outbox(t, kafka.EventTryOnGarmentRequested); len(got) != 0 {
		t.Fatalf("queued mode sent a failed garment again: %d", len(got))
	}
	e.s.Config.TryOn.RequeueGarments = "failed"
	if err := e.s.Garment3DBackfill(context.Background()); err != nil {
		t.Fatal(err)
	}
	got = e.outbox(t, kafka.EventTryOnGarmentRequested)
	if len(got) != 1 || got[0]["post_id"] != broken {
		t.Fatalf("failed mode sent %v, want the failed post only", got)
	}
	if n := e.scalar(t, `SELECT count(*) FROM post_garment3d WHERE post_id = $1 AND status = 'queued' AND reason IS NULL`, broken); n != 1 {
		t.Fatalf("the failed row was not reopened: %d", n)
	}

	// ready: a redrape of every garment after a pipeline fix, the ready ones included.
	if n := e.scalar(t, `SELECT count(*) FROM post_garment3d WHERE post_id = $1 AND status = 'ready'`, done); n != 1 {
		t.Fatalf("failed mode touched a ready garment: %d", n)
	}
	e.s.Config.TryOn.RequeueGarments = "ready"
	if err := e.s.Garment3DBackfill(context.Background()); err != nil {
		t.Fatal(err)
	}
	sent := map[string]bool{}
	for _, g := range e.outbox(t, kafka.EventTryOnGarmentRequested) {
		sent[g["post_id"].(string)] = true
	}
	if !sent[done] || !sent[lost] || !sent[broken] {
		t.Fatalf("ready mode sent %v, want the ready posts and the open one", sent)
	}
	if n := e.scalar(t, `SELECT count(*) FROM post_garment3d WHERE post_id = $1 AND status = 'queued' AND job_id <> $2`, done, oldJob[done]); n != 1 {
		t.Fatalf("the ready row did not take a new job: %d", n)
	}
}

func TestFitFollowsTheCallersMeasurementsAndCachesPerMeasurements(t *testing.T) {
	e := srSetup(t)
	ada, viewer := e.designer(t, "ada"), e.user(t, "viewer")
	e.adults(t, ada, viewer)
	fake := &tryon.Fake{}
	e.s.TryOnFitter = fake
	post := e.garmentPost(t, ada, "Ankara mermaid dress")
	job := e.outbox(t, kafka.EventTryOnGarmentRequested)[0]["job_id"].(string)

	fit := func(who *service.Principal) srReply {
		return e.call(t, who, "POST", "/api/v1/posts/"+post+"/try-on/fit", nil)
	}
	if r := fit(viewer); r.Status != 404 {
		t.Fatalf("a post with no ready garment: %d %s", r.Status, r.Raw)
	}
	e.deliverAs(t, kafka.EventTryOnGarmentResult, job, garmentReady(post, job), e.s.OnGarmentResult)
	if r := fit(viewer); r.Status != 409 || r.errCode(t) != "no_measurements" {
		t.Fatalf("no measurements: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, nil, "POST", "/api/v1/posts/"+post+"/try-on/fit", nil); r.Status != 401 {
		t.Fatalf("signed out: %d", r.Status)
	}

	ready(e.env, t, viewer)
	height := 170.0
	measure := func(bust float64) {
		if _, err := e.s.CreateManualSession(context.Background(), viewer, []service.ManualInput{{Name: "bust", ValueCM: bust}, {Name: "waist", ValueCM: 74}, {Name: "hip", ValueCM: 100}}, &height, nil, ""); err != nil {
			t.Fatal(err)
		}
	}
	measure(92)
	r := fit(viewer)
	body := r.json(t)
	if r.Status != 200 || body["status"] != "ready" || body["body_included"] != true || !strings.HasPrefix(body["glb_url"].(string), "https://signed.test/fit/") {
		t.Fatalf("first fit: %d %s", r.Status, r.Raw)
	}
	calls := fake.Calls()
	if len(calls) != 1 || calls[0].PostID != post || calls[0].GarmentGLBKey != "apparule/test/tryon/garments/"+post+"/garment.glb" ||
		calls[0].Wearer != "female" || calls[0].Measures["bust"] != 92 || calls[0].Measures["waist"] != 74 || calls[0].Measures["hips"] != 100 || calls[0].Measures["height"] != 170 || len(calls[0].MeasuresHash) < 32 {
		t.Fatalf("worker call: %+v", calls)
	}
	// The same measurements come from the cache.
	if r := fit(viewer); r.Status != 200 || len(fake.Calls()) != 1 || e.scalar(t, `SELECT count(*) FROM garment_fit WHERE post_id = $1 AND account_id = $2`, post, viewer.AccountID) != 1 {
		t.Fatalf("cached fit: %d %s, %d calls", r.Status, r.Raw, len(fake.Calls()))
	}
	// A newer session without the girths does not hide the measured one: the fit stays on it.
	if _, err := e.s.CreateManualSession(context.Background(), viewer, []service.ManualInput{{Name: "shoulder", ValueCM: 40}}, &height, nil, ""); err != nil {
		t.Fatal(err)
	}
	if r := fit(viewer); r.Status != 200 || len(fake.Calls()) != 1 {
		t.Fatalf("a newer partial session hid the measured one: %d %s, %d calls", r.Status, r.Raw, len(fake.Calls()))
	}
	// The fit carries the look the Measure body wears, and a new hairstyle is a new fit.
	if calls[0].Look == nil || calls[0].Look.Hair == "" || calls[0].Look.HairColour == "" || calls[0].Look.SkinTone == "" {
		t.Fatalf("the fit request names no hair or skin tone: %+v", calls[0].Look)
	}
	if r := e.call(t, viewer, "PUT", "/api/v1/me/body/look", map[string]any{"hair": "afro", "hair_colour": "black"}); r.Status != 200 {
		t.Fatalf("choose a hairstyle: %d %s", r.Status, r.Raw)
	}
	if r := fit(viewer); r.Status != 200 || len(fake.Calls()) != 2 || fake.Calls()[1].MeasuresHash == calls[0].MeasuresHash || fake.Calls()[1].Look == nil || *fake.Calls()[1].Look != (tryon.Look{Hair: "afro", HairColour: "black", SkinTone: "medium"}) {
		t.Fatalf("new hairstyle: %d, %d calls", r.Status, len(fake.Calls()))
	}
	// The shopper's skin tone reaches the fit, and a new tone is a new fit.
	if r := e.call(t, viewer, "PUT", "/api/v1/me/body/look", map[string]any{"skin_tone": "ebony"}); r.Status != 200 {
		t.Fatalf("choose a skin tone: %d %s", r.Status, r.Raw)
	}
	if r := fit(viewer); r.Status != 200 || len(fake.Calls()) != 3 || fake.Calls()[2].MeasuresHash == fake.Calls()[1].MeasuresHash || fake.Calls()[2].Look == nil || fake.Calls()[2].Look.SkinTone != "ebony" {
		t.Fatalf("new skin tone: %d, %d calls", r.Status, len(fake.Calls()))
	}
	// New measurements are a new fit.
	measure(95)
	if r := fit(viewer); r.Status != 200 || len(fake.Calls()) != 4 || fake.Calls()[3].MeasuresHash == calls[0].MeasuresHash {
		t.Fatalf("new measurements: %d, %d calls", r.Status, len(fake.Calls()))
	}
	// The worker still working answers 202 and caches nothing; a failing worker 503.
	measure(99)
	fake.Answer = func(tryon.FitRequest) (*tryon.FitResult, error) { return &tryon.FitResult{Status: "processing"}, nil }
	if r := fit(viewer); r.Status != 202 || r.json(t)["status"] != "processing" || e.scalar(t, `SELECT count(*) FROM garment_fit WHERE account_id = $1`, viewer.AccountID) != 4 {
		t.Fatalf("processing: %d %s", r.Status, r.Raw)
	}
	fake.Answer = func(tryon.FitRequest) (*tryon.FitResult, error) { return nil, tryon.ErrUnavailable }
	if r := fit(viewer); r.Status != 503 || r.errCode(t) != "tryon_unavailable" {
		t.Fatalf("worker down: %d %s", r.Status, r.Raw)
	}
	// Each account's fits are its own.
	if e.scalar(t, `SELECT count(*) FROM garment_fit WHERE account_id <> $1`, viewer.AccountID) != 0 {
		t.Fatal("a fit belongs to someone else")
	}
	// Where the worker is not deployed the capability is off.
	off := capability.All()
	off.TryOn3D = false
	e.s.Capabilities = &off
	if r := fit(viewer); r.Status != 503 || r.errCode(t) != "capability_unavailable" {
		t.Fatalf("capability off: %d %s", r.Status, r.Raw)
	}
	e.s.Capabilities = nil
	// A blocked designer's post has no fit.
	e.block(t, viewer, ada)
	if r := fit(viewer); r.Status != 404 {
		t.Fatalf("blocked designer: %d", r.Status)
	}
}

// Try On is the shopper in the garment: the body is the shopper's own character, whatever the garment's wearer is.
func TestFitUsesTheShoppersBodyNeverTheGarmentsWearer(t *testing.T) {
	e := srSetup(t)
	ada, viewer := e.designer(t, "ada"), e.user(t, "viewer")
	e.adults(t, ada, viewer)
	fake := &tryon.Fake{}
	e.s.TryOnFitter = fake
	ready(e.env, t, viewer)
	height := 170.0
	if _, err := e.s.CreateManualSession(context.Background(), viewer, []service.ManualInput{{Name: "bust", ValueCM: 92}, {Name: "waist", ValueCM: 74}, {Name: "hip", ValueCM: 100}}, &height, nil, ""); err != nil {
		t.Fatal(err)
	}
	for _, c := range []struct{ garment, choice, want string }{
		{"male", "women", "female"},
		{"female", "men", "male"},
		{"male", "men", "male"},
		{"female", "women", "female"},
	} {
		post := e.garmentPost(t, ada, "A "+c.garment+" piece for "+c.choice)
		ev := e.outbox(t, kafka.EventTryOnGarmentRequested)
		job := ev[len(ev)-1]["job_id"].(string)
		res := garmentReady(post, job)
		res["wearer"] = c.garment
		e.deliverAs(t, kafka.EventTryOnGarmentResult, job, res, e.s.OnGarmentResult)
		if r := e.call(t, viewer, "PATCH", "/api/v1/me", map[string]any{"body_choice": c.choice}); r.Status != 200 {
			t.Fatalf("choose %s: %d %s", c.choice, r.Status, r.Raw)
		}
		before := len(fake.Calls())
		if r := e.call(t, viewer, "POST", "/api/v1/posts/"+post+"/try-on/fit", nil); r.Status != 200 {
			t.Fatalf("fit: %d %s", r.Status, r.Raw)
		}
		calls := fake.Calls()
		if len(calls) != before+1 || calls[before].Wearer != c.want || calls[before].Measures["bust"] != 92 || calls[before].Measures["hips"] != 100 {
			t.Fatalf("a %s garment on a %s shopper: %+v", c.garment, c.choice, calls[before:])
		}
	}
}

func TestSketchToGarmentAttachesToAPost(t *testing.T) {
	e := srSetup(t)
	ada, bola, viewer := e.designer(t, "ada"), e.designer(t, "bola"), e.user(t, "viewer")
	e.adults(t, ada, bola, viewer)
	post := e.garmentPost(t, ada, "Wrap dress")
	postJob := e.outbox(t, kafka.EventTryOnGarmentRequested)[0]["job_id"].(string)

	if r := e.call(t, viewer, "POST", "/api/v1/media/tickets", map[string]any{"kind": "sketch", "count": 1}); r.Status != 403 {
		t.Fatalf("a customer's sketch ticket: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, ada, "POST", "/api/v1/media/tickets", map[string]any{"kind": "sketch", "count": 2}); r.Status != 422 {
		t.Fatalf("two sketches in one ticket: %d", r.Status)
	}
	media := e.upload(t, ada, "sketch", 0)
	create := func(who *service.Principal, body map[string]any) srReply {
		return e.call(t, who, "POST", "/api/v1/designer/garment-sketches", body)
	}

	if r := create(viewer, map[string]any{"image_key": media}); r.Status != 403 {
		t.Fatalf("a customer sketches: %d", r.Status)
	}
	if r := create(bola, map[string]any{"image_key": media}); r.Status != 422 {
		t.Fatalf("another designer's upload: %d %s", r.Status, r.Raw)
	}
	if r := create(ada, map[string]any{"image_key": media, "wearer_hint": "child"}); r.Status != 422 {
		t.Fatalf("bad wearer_hint: %d", r.Status)
	}
	if r := create(ada, map[string]any{"image_key": "not-an-upload"}); r.Status != 422 {
		t.Fatalf("unknown upload: %d", r.Status)
	}
	if r := create(ada, map[string]any{"image_key": media, "title": strings.Repeat("x", 81)}); r.Status != 422 {
		t.Fatalf("long title: %d", r.Status)
	}
	r := create(ada, map[string]any{"image_key": media, "title": "Wrap dress sketch", "wearer_hint": "female"})
	sketch := r.json(t)
	if r.Status != 201 || sketch["status"] != "queued" || sketch["title"] != "Wrap dress sketch" || sketch["wearer_hint"] != "female" || sketch["glb_url"] != nil {
		t.Fatalf("sketch: %d %s", r.Status, r.Raw)
	}
	sketchID := sketch["id"].(string)
	ev := e.outbox(t, kafka.EventTryOnGarmentRequested)
	if len(ev) != 1 || ev[0]["sketch_id"] != sketchID || ev[0]["post_id"] != nil || ev[0]["source"] != "sketch" || ev[0]["wearer_hint"] != "female" ||
		ev[0]["images"].([]any)[0] != "apparule/test/media/sketch/"+sketchID+"/source.jpg" {
		t.Fatalf("sketch request: %v", ev)
	}
	if r := create(ada, map[string]any{"image_key": media}); r.Status != 422 {
		t.Fatalf("an upload used twice: %d", r.Status)
	}
	// An upload can also be named by its stored key.
	second := e.upload(t, ada, "sketch", 0)
	var key string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT object_key FROM media WHERE id = $1`, second).Scan(&key)
	})
	if r := create(ada, map[string]any{"image_key": key}); r.Status != 201 {
		t.Fatalf("by key: %d %s", r.Status, r.Raw)
	}
	e.outbox(t, kafka.EventTryOnGarmentRequested)

	attach := func(who *service.Principal, sketch string) srReply {
		return e.call(t, who, "POST", "/api/v1/posts/"+post+"/garment-3d", map[string]any{"sketch_id": sketch})
	}
	if r := attach(ada, sketchID); r.Status != 409 || r.errCode(t) != "sketch_not_ready" {
		t.Fatalf("attach before ready: %d %s", r.Status, r.Raw)
	}
	job := e.jobOf(t, "designer_garment_sketch", "id", sketchID)
	e.deliverAs(t, kafka.EventTryOnGarmentResult, job, map[string]any{"job_id": job, "post_id": nil, "sketch_id": sketchID, "status": "ready",
		"glb_key": "apparule/test/tryon/garments/s/garment.glb", "preview_key": "apparule/test/tryon/garments/s/preview.jpg", "design_key": nil,
		"wearer": "female", "base_colour": "#aa5500", "reason": nil}, e.s.OnGarmentResult)

	list := e.call(t, ada, "GET", "/api/v1/designer/garment-sketches", nil).items(t)
	if len(list) != 2 {
		t.Fatalf("sketches: %v", list)
	}
	var ready map[string]any
	for _, it := range list {
		if it["id"] == sketchID {
			ready = it
		}
	}
	if ready["status"] != "ready" || ready["base_colour"] != "#aa5500" || !strings.Contains(ready["glb_url"].(string), "garment.glb") || !strings.Contains(ready["preview_url"].(string), "preview.jpg") {
		t.Fatalf("ready sketch: %v", ready)
	}
	if r := e.call(t, viewer, "GET", "/api/v1/designer/garment-sketches", nil); r.Status != 403 {
		t.Fatalf("a customer lists sketches: %d", r.Status)
	}
	if got := e.call(t, bola, "GET", "/api/v1/designer/garment-sketches", nil).items(t); len(got) != 0 {
		t.Fatalf("another designer's sketches: %v", got)
	}

	if r := attach(bola, sketchID); r.Status != 404 {
		t.Fatalf("another designer attaches: %d %s", r.Status, r.Raw)
	}
	if r := attach(ada, "00000000-0000-4000-8000-00000000beef"); r.Status != 422 {
		t.Fatalf("unknown sketch: %d", r.Status)
	}
	r = attach(ada, sketchID)
	g := r.json(t)
	if r.Status != 200 || g["status"] != "ready" || g["kind"] != "sketch" || g["wearer"] != "female" || !strings.Contains(g["glb_url"].(string), "garment.glb") {
		t.Fatalf("attach: %d %s", r.Status, r.Raw)
	}
	look := e.call(t, viewer, "GET", "/api/v1/posts/"+post+"/try-on", nil).json(t)["garment_3d"].(map[string]any)
	if look["kind"] != "sketch" || look["status"] != "ready" {
		t.Fatalf("look after attach: %v", look)
	}
	if e.call(t, viewer, "GET", "/api/v1/posts/"+post, nil).json(t)["try_on_ready"] != true {
		t.Fatal("post not try-on ready after attach")
	}
	// The conversion made from the post's pictures arriving late does not undo the choice.
	e.deliverAs(t, kafka.EventTryOnGarmentResult, postJob, garmentReady(post, postJob), e.s.OnGarmentResult)
	if n := e.scalar(t, `SELECT count(*) FROM post_garment3d WHERE post_id = $1 AND source = 'sketch' AND glb_key LIKE '%/s/garment.glb'`, post); n != 1 {
		t.Fatalf("a late post result replaced the attached sketch: %d", n)
	}
}

func TestReelsCarryTryOnReadyToo(t *testing.T) {
	e := srSetup(t)
	ada, viewer := e.designer(t, "ada"), e.user(t, "viewer")
	e.adults(t, ada, viewer)
	reel := e.reel(t, ada, "Runway", 12_000)
	e.transcoded(t, reel, "ready", "tr-1")
	if n := len(e.outbox(t, kafka.EventTryOnGarmentRequested)); n != 0 {
		t.Fatalf("a Reel was queued for 3D: %d", n)
	}
	find := func() map[string]any {
		for _, it := range e.call(t, viewer, "GET", "/api/v1/reels", nil).items(t) {
			if it["id"] == reel {
				return it
			}
		}
		t.Fatal("the Reel is not listed")
		return nil
	}
	if v := find()["try_on_ready"]; v != false {
		t.Fatalf("a Reel with no garment: try_on_ready = %v", v)
	}
	e.exec(t, `INSERT INTO post_garment3d (post_id, source, status, job_id, glb_key, preview_key, wearer, ready_at)
		VALUES ($1, 'sketch', 'ready', 'j', 'apparule/test/g.glb', 'apparule/test/p.jpg', 'male', now())`, reel)
	if v := find()["try_on_ready"]; v != true {
		t.Fatalf("a Reel with a ready garment: try_on_ready = %v", v)
	}
}

func (e *srEnv) garmentPostWithLength(t *testing.T, who *service.Principal, caption string, length any) srReply {
	t.Helper()
	body := map[string]any{"caption": caption, "media": []any{map[string]any{"media_id": e.upload2(t, who), "alt_text": "front"}}}
	if length != nil {
		body["garment_length_cm"] = length
	}
	return e.call(t, who, "POST", "/api/v1/posts", body)
}

func TestTheSellersGarmentLengthIsStoredAndSentToTheReader(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	r := e.garmentPostWithLength(t, ada, "Floor-length ankara gown", 142.46)
	if r.Status != 201 {
		t.Fatalf("post: %d %s", r.Status, r.Raw)
	}
	post := r.json(t)
	id := post["id"].(string)
	if post["garment_length_cm"] != 142.5 || post["garment_length_wanted"] != false {
		t.Fatalf("the length is stored to one decimal and returned: %v", post["garment_length_cm"])
	}
	if got := e.scalar(t, `SELECT count(*) FROM post WHERE id = $1 AND garment_length_cm = 142.5`, id); got != 1 {
		t.Fatalf("the length was not stored: %d", got)
	}
	sent := e.outbox(t, kafka.EventTryOnGarmentRequested)
	if len(sent) != 1 || sent[0]["garment_length_cm"] != 142.5 {
		t.Fatalf("the reader's request must carry the length: %v", sent)
	}

	none := e.garmentPostWithLength(t, ada, "No length", nil)
	if none.Status != 201 || none.json(t)["garment_length_cm"] != nil {
		t.Fatalf("the length is optional: %d %s", none.Status, none.Raw)
	}
	for _, bad := range []any{5, 301, 0, -10} {
		if r := e.garmentPostWithLength(t, ada, "Bad length", bad); r.Status != 422 && r.Status != 400 {
			t.Fatalf("a length of %v must be refused: %d %s", bad, r.Status, r.Raw)
		}
	}
}

func TestAPostWhosePicturesShowOnlyTheBackAsksItsSellerForAFrontPhoto(t *testing.T) {
	// Staging 894a3fda: a gown photographed from behind was drawn as the front of a dress. The reader now refuses it with a plain reason, so the post has no
	// Try On, and the seller is asked for a photo of the front.
	e := srSetup(t)
	ada := e.designer(t, "ada")
	r := e.garmentPostWithLength(t, ada, "A black column gown with a draped back", nil)
	id := r.json(t)["id"].(string)
	job := e.outbox(t, kafka.EventTryOnGarmentRequested)[0]["job_id"].(string)
	e.deliverAs(t, kafka.EventTryOnGarmentResult, job, map[string]any{"job_id": job, "post_id": id, "status": "failed", "reason": "Only the back of the garment is shown. Add a photo of its front."}, e.s.OnGarmentResult)
	got := e.call(t, ada, "GET", "/api/v1/posts/"+id, nil).json(t)
	if got["front_photo_wanted"] != true || got["try_on_ready"] != false {
		t.Fatalf("a back-only post asks for a front photo and has no Try On: %v %v", got["front_photo_wanted"], got["try_on_ready"])
	}
	other := e.garmentPostWithLength(t, ada, "Wrap dress", nil)
	otherID := other.json(t)["id"].(string)
	otherJob := e.outbox(t, kafka.EventTryOnGarmentRequested)[0]["job_id"].(string)
	e.deliverAs(t, kafka.EventTryOnGarmentResult, otherJob, map[string]any{"job_id": otherJob, "post_id": otherID, "status": "failed", "reason": "No garment found"}, e.s.OnGarmentResult)
	if e.call(t, ada, "GET", "/api/v1/posts/"+otherID, nil).json(t)["front_photo_wanted"] != false {
		t.Fatal("another failure must not ask for a front photo")
	}
}

func TestTheReaderFlagsACutHemAndAddingTheLengthRedrawsWithIt(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	r := e.garmentPostWithLength(t, ada, "A gown cropped at the knee", nil)
	id := r.json(t)["id"].(string)
	first := e.outbox(t, kafka.EventTryOnGarmentRequested)
	if len(first) != 1 || first[0]["garment_length_cm"] != nil {
		t.Fatalf("no length given, none sent: %v", first)
	}
	job := first[0]["job_id"].(string)
	ready := garmentReady(id, job)
	ready["hem_cut"] = true
	e.deliverAs(t, kafka.EventTryOnGarmentResult, job, ready, e.s.OnGarmentResult)
	got := e.call(t, ada, "GET", "/api/v1/posts/"+id, nil).json(t)
	if got["garment_length_wanted"] != true {
		t.Fatalf("a cut hem with no length asks the seller for it: %v", got["garment_length_wanted"])
	}

	patch := e.call(t, ada, "PATCH", "/api/v1/posts/"+id, map[string]any{"garment_length_cm": 138})
	if patch.Status != 200 {
		t.Fatalf("patch: %d %s", patch.Status, patch.Raw)
	}
	pj := patch.json(t)
	if pj["garment_length_cm"] != 138.0 || pj["garment_length_wanted"] != false {
		t.Fatalf("the length is saved and no longer asked for: %v", pj)
	}
	again := e.outbox(t, kafka.EventTryOnGarmentRequested)
	if len(again) != 1 || again[0]["garment_length_cm"] != 138.0 || again[0]["job_id"] == job {
		t.Fatalf("adding the length must redraw the garment with it: %v", again)
	}
	if got := e.scalar(t, `SELECT count(*) FROM post_garment3d WHERE post_id = $1 AND status = 'queued'`, id); got != 1 {
		t.Fatalf("the garment was not queued again: %d", got)
	}

	if bad := e.call(t, ada, "PATCH", "/api/v1/posts/"+id, map[string]any{"garment_length_cm": 1000}); bad.Status == 200 {
		t.Fatalf("a length out of range must be refused: %s", bad.Raw)
	}
	e.call(t, ada, "PATCH", "/api/v1/posts/"+id, map[string]any{"caption": "New caption"})
	if left := e.outbox(t, kafka.EventTryOnGarmentRequested); len(left) != 0 {
		t.Fatalf("an edit that leaves the length alone must not redraw: %v", left)
	}
}

func TestASecondRapidLengthEditDoesNotQueueAnotherGarmentJob(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	id := e.garmentPostWithLength(t, ada, "A gown", nil).json(t)["id"].(string)
	first := e.outbox(t, kafka.EventTryOnGarmentRequested)
	job := first[0]["job_id"].(string)
	e.deliverAs(t, kafka.EventTryOnGarmentResult, job, garmentReady(id, job), e.s.OnGarmentResult)

	if r := e.call(t, ada, "PATCH", "/api/v1/posts/"+id, map[string]any{"garment_length_cm": 130}); r.Status != 200 {
		t.Fatalf("first edit: %d %s", r.Status, r.Raw)
	}
	if got := e.outbox(t, kafka.EventTryOnGarmentRequested); len(got) != 1 {
		t.Fatalf("the first edit redraws once: %v", got)
	}
	// the redraw is still queued: a second edit stores its length and queues nothing
	if r := e.call(t, ada, "PATCH", "/api/v1/posts/"+id, map[string]any{"garment_length_cm": 131}); r.Status != 200 {
		t.Fatalf("second edit: %d %s", r.Status, r.Raw)
	}
	if got := e.outbox(t, kafka.EventTryOnGarmentRequested); len(got) != 0 {
		t.Fatalf("a job is already queued: a second edit must not enqueue another: %v", got)
	}
	if got := e.scalar(t, `SELECT count(*) FROM post WHERE id = $1 AND garment_length_cm = 131`, id); got != 1 {
		t.Fatalf("the second length must still be stored: %d", got)
	}
}

func TestLengthEditsOnOnePostAreLimitedPerHour(t *testing.T) {
	e := srSetup(t)
	mr := miniredis.RunT(t)
	e.s.Limiter = ratelimit.New(config.Redis{Host: mr.Host(), Port: mr.Port()})
	ada := e.designer(t, "ada")
	id := e.garmentPostWithLength(t, ada, "A gown", nil).json(t)["id"].(string)
	e.outbox(t, kafka.EventTryOnGarmentRequested)
	limited := 0
	for i := 0; i < 6; i++ {
		r := e.call(t, ada, "PATCH", "/api/v1/posts/"+id, map[string]any{"garment_length_cm": 100 + i})
		if r.Status == 429 {
			limited++
		}
	}
	if limited == 0 {
		t.Fatal("looping length edits on one post must be rate limited")
	}
}

func TestAHiddenOrNotReadyPostGetsNoGarmentJob(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	for name, setup := range map[string]string{
		"hidden":    `UPDATE post SET hidden_at = now() WHERE id = $1`,
		"not ready": `UPDATE post SET playback_state = 'processing' WHERE id = $1`,
	} {
		id := e.garmentPostWithLength(t, ada, "A gown "+name, nil).json(t)["id"].(string)
		e.outbox(t, kafka.EventTryOnGarmentRequested)
		e.exec(t, `DELETE FROM post_garment3d WHERE post_id = $1`, id) // a post with no garment row yet
		e.exec(t, setup, id)
		// the owner can still edit a hidden post; the edit stores the length and queues nothing
		r := e.call(t, ada, "PATCH", "/api/v1/posts/"+id, map[string]any{"garment_length_cm": 120})
		if r.Status != 200 && r.Status != 404 {
			t.Fatalf("%s: edit: %d %s", name, r.Status, r.Raw)
		}
		if got := e.outbox(t, kafka.EventTryOnGarmentRequested); len(got) != 0 {
			t.Fatalf("%s post must not be queued: %v", name, got)
		}
		if got := e.scalar(t, `SELECT count(*) FROM post_garment3d WHERE post_id = $1`, id); got != 0 {
			t.Fatalf("%s post got a garment row: %d", name, got)
		}
	}
}

func TestARedrawOfAnUnchangedPostKeepsItsCategoryAndAChangedPostStartsOver(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	post := e.garmentPost(t, ada, "The workbench")
	first := e.outbox(t, kafka.EventTryOnGarmentRequested)
	if len(first) != 1 || first[0]["category"] != nil || first[0]["context"] == nil {
		t.Fatalf("a first request carries the post's words and no category: %v", first)
	}
	job := first[0]["job_id"].(string)
	ready := garmentReady(post, job)
	ready["category"] = "bottom"
	e.deliverAs(t, kafka.EventTryOnGarmentResult, job, ready, e.s.OnGarmentResult)
	if got := e.scalar(t, `SELECT count(*) FROM post_garment3d WHERE post_id = $1 AND category = 'bottom'`, post); got != 1 {
		t.Fatalf("the worker's category was not stored: %d", got)
	}

	e.s.Config.TryOn.RequeueGarments = "ready"
	defer func() { e.s.Config.TryOn.RequeueGarments = "" }()
	if err := e.s.Garment3DBackfill(context.Background()); err != nil {
		t.Fatal(err)
	}
	again := e.outbox(t, kafka.EventTryOnGarmentRequested)
	if len(again) != 1 || again[0]["category"] != "bottom" {
		t.Fatalf("a redraw of an unchanged post must carry its category: %v", again)
	}

	e.exec(t, `UPDATE post SET caption = 'The workbench, now a jacket' WHERE id = $1`, post)
	if err := e.s.Garment3DBackfill(context.Background()); err != nil {
		t.Fatal(err)
	}
	changed := e.outbox(t, kafka.EventTryOnGarmentRequested)
	if len(changed) != 1 || changed[0]["category"] != nil {
		t.Fatalf("a post whose caption changed must be read afresh: %v", changed)
	}
	if got := e.scalar(t, `SELECT count(*) FROM post_garment3d WHERE post_id = $1 AND category IS NULL`, post); got != 1 {
		t.Fatalf("the stored category was not cleared by the change: %d", got)
	}
}

// A request queued behind a busy backlog (a bulk redraw answers one garment after another for hours) is not lost: only a day, or three hours with
// nothing answered for an hour, fails it, and a sketch is treated the same as a post.
func TestExpiryLeavesARequestBehindAnActiveBacklogAlone(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	e.adults(t, ada)
	waiting, answered, lost := e.garmentPost(t, ada, "waiting"), e.garmentPost(t, ada, "answered"), e.garmentPost(t, ada, "lost")
	age := func(id, status string, ago time.Duration) {
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			_, err := tx.Exec(ctx, `UPDATE post_garment3d SET status = $2, glb_key = CASE WHEN $2 = 'ready' THEN 'k.glb' END, updated_at = now() - make_interval(secs => $3) WHERE post_id = $1`, id, status, ago.Seconds())
			return err
		})
	}
	expire := func() {
		now := time.Now()
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			_, _, err := repository.ExpireOpenGarment3D(ctx, tx, now.Add(-24*time.Hour), now.Add(-3*time.Hour), now.Add(-time.Hour))
			return err
		})
	}
	status := func(id string) string {
		var s string
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			return tx.QueryRow(ctx, `SELECT status FROM post_garment3d WHERE post_id = $1`, id).Scan(&s)
		})
		return s
	}

	age(waiting, "queued", 4*time.Hour)    // queued behind a backlog for 4 h
	age(answered, "ready", 10*time.Minute) // the backlog is answering requests
	age(lost, "queued", 25*time.Hour)
	expire()
	if got := status(waiting); got != "queued" {
		t.Fatalf("a request queued 4 h behind an active backlog was %s", got)
	}
	if got := status(lost); got != "failed" {
		t.Fatalf("a request open 25 h was %s", got)
	}

	age(answered, "ready", 2*time.Hour) // nothing answered for an hour: the queue is idle
	expire()
	if got := status(waiting); got != "failed" {
		t.Fatalf("a request open 4 h on an idle queue was %s", got)
	}
}
