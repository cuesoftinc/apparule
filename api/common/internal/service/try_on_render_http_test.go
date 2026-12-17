package service_test

import (
	"context"
	"io"
	"log/slog"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/capability"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// renderEnv is a designer's post with a ready 3D garment and two shoppers.
type renderEnv struct {
	*srEnv
	ada, viewer, other *service.Principal
	post               string
}

func renderSetup(t *testing.T) *renderEnv {
	t.Helper()
	e := srSetup(t)
	ada, viewer, other := e.designer(t, "ada"), e.user(t, "viewer"), e.user(t, "other")
	e.adults(t, ada, viewer, other)
	post := e.garmentPost(t, ada, "Ankara mermaid dress")
	job := e.outbox(t, kafka.EventTryOnGarmentRequested)[0]["job_id"].(string)
	e.deliverAs(t, kafka.EventTryOnGarmentResult, job, garmentReady(post, job), e.s.OnGarmentResult)
	describe := map[string]any{"fabrics": []map[string]any{{"id": "ankara", "name": "Ankara"}, {"id": "lace", "name": "Lace"}},
		"colours": []map[string]any{{"id": "indigo", "name": "Indigo Mist", "tone": "indigo"}, {"id": "rose", "name": "Rose", "tone": "rose"}}}
	if r := e.call(t, ada, "PUT", "/api/v1/posts/"+post+"/try-on", describe); r.Status != 200 {
		t.Fatalf("describe: %d %s", r.Status, r.Raw)
	}
	return &renderEnv{srEnv: e, ada: ada, viewer: viewer, other: other, post: post}
}

// chooseBody records who's body choice (Settings > Body), as a portrait needs.
func (e *renderEnv) chooseBody(t *testing.T, who *service.Principal, choice string) {
	t.Helper()
	e.exec(t, `UPDATE account SET body_choice = $2 WHERE id = $1`, who.AccountID, choice)
}

// vaultSession saves a complete scan for who: height 168, bust 92, waist 74,
// hip 100, and a confirmed front photo when frontKey is set.
func (e *srEnv) vaultSession(t *testing.T, who *service.Principal, frontKey string) {
	t.Helper()
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		var id string
		if err := tx.QueryRow(ctx, `INSERT INTO measurement_session (workspace_id, customer_id, method, input_height_cm, status, template)
			VALUES ($1, $2, 'mediapipe_2d_v2', 168, 'complete', 'women') RETURNING id`, who.WorkspaceID, who.SelfCustomerID).Scan(&id); err != nil {
			return err
		}
		for i, m := range []struct {
			name string
			cm   float64
		}{{"bust", 92}, {"waist", 74}, {"hip", 100}} {
			if _, err := tx.Exec(ctx, `INSERT INTO measurement (session_id, workspace_id, position, name, value_cm, source) VALUES ($1, $2, $3, $4, $5, 'pipeline')`,
				id, who.WorkspaceID, i, m.name, m.cm); err != nil {
				return err
			}
		}
		if frontKey == "" {
			return nil
		}
		_, err := tx.Exec(ctx, `INSERT INTO capture_asset (session_id, workspace_id, pose, object_key, width, height, stage) VALUES ($1, $2, 'front', $3, 10, 10, 'confirmed')`,
			id, who.WorkspaceID, frontKey)
		return err
	})
	if frontKey != "" {
		e.store.objects[frontKey] = []byte("front photo")
	}
	e.chooseLook(t, who, "deep", "bob")
}

// chooseLook saves the body look the shopper picked: the skin tone, the hair style and a hair colour.
func (e *srEnv) chooseLook(t *testing.T, who *service.Principal, skin, hair string) {
	t.Helper()
	e.exec(t, `UPDATE customer SET body_skin_tone = $2, body_hair = $3, body_hair_colour = 'black' WHERE id = $1`, who.SelfCustomerID, skin, hair)
}

func (e *renderEnv) render(t *testing.T, who *service.Principal, body map[string]any) srReply {
	t.Helper()
	return e.call(t, who, "POST", "/api/v1/posts/"+e.post+"/try-on/render", body)
}

func (e *renderEnv) renderOf(t *testing.T, who *service.Principal) any {
	t.Helper()
	return e.call(t, who, "GET", "/api/v1/posts/"+e.post+"/try-on", nil).json(t)["render"]
}

// finish delivers the worker's ready result for a render request and returns the file's key.
func (e *srEnv) finish(t *testing.T, ev map[string]any) string {
	t.Helper()
	job, account := ev["job_id"].(string), ev["account_id"].(string)
	key := "apparule/test/media/tryon-render/" + account + "/" + job + ".jpg"
	e.store.objects[key] = []byte("render")
	e.deliverAs(t, kafka.EventTryOnRenderResult, job, map[string]any{"job_id": job, "post_id": ev["post_id"], "account_id": account, "status": "ready", "image_key": key, "reason": nil}, e.s.OnTryOnRenderResult)
	return key
}

func TestARenderChoosesTheShoppersPersonAndAnswersFromItsCache(t *testing.T) {
	e := renderSetup(t)
	v := e.viewer

	if r := e.call(t, nil, "POST", "/api/v1/posts/"+e.post+"/try-on/render", nil); r.Status != 401 {
		t.Fatalf("signed out: %d", r.Status)
	}
	// No measurements at all, then tape values with no height: the app hands off to Measure.
	if r := e.render(t, v, nil); r.Status != 409 || r.errCode(t) != "no_person" || !strings.Contains(string(r.Raw), "capture_photo") {
		t.Fatalf("nobody: %d %s", r.Status, r.Raw)
	}
	ready(e.env, t, v)
	e.tape(t, v, 74)
	if r := e.render(t, v, nil); r.Status != 409 || r.errCode(t) != "no_person" || !strings.Contains(string(r.Raw), "capture_photo") {
		t.Fatalf("tape only: %d %s", r.Status, r.Raw)
	}

	// A scan with a photo but no consent: the body is rendered, the photo stays home.
	front := "apparule/test/captures/viewer-front.jpg"
	e.vaultSession(t, v, front)
	r := e.render(t, v, nil)
	if r.Status != 202 || r.json(t)["status"] != "rendering" || r.json(t)["person_kind"] != "body" || r.json(t)["image_url"] != nil {
		t.Fatalf("body render: %d %s", r.Status, r.Raw)
	}
	events := e.outbox(t, kafka.EventTryOnRenderRequested)
	if len(events) != 1 {
		t.Fatalf("requests: %d", len(events))
	}
	ev := events[0]
	person, _ := ev["person"].(map[string]any)
	measures, _ := ev["measures"].(map[string]any)
	if look, _ := ev["look"].(map[string]any); look["sex"] != "female" || look["hair"] != "bob" || look["hair_colour"] != "black" || look["skin_tone"] != "deep" {
		t.Fatalf("look: %v", ev["look"])
	}
	if ev["purpose"] != "try_on" || ev["post_id"] != e.post || ev["account_id"] != v.AccountID || person["kind"] != "body" || measures["height"] != float64(168) ||
		measures["bust"] != float64(92) || measures["waist"] != float64(74) || measures["hips"] != float64(100) || ev["wearer"] != "female" ||
		ev["garment_glb_key"] != "apparule/test/tryon/garments/"+e.post+"/garment.glb" || !strings.HasPrefix(ev["garment_image_key"].(string), "apparule/test/media/"+e.post+"/0") ||
		ev["fabric_id"] != nil || ev["colour_hex"] != nil {
		t.Fatalf("event: %v", ev)
	}
	if strings.Contains(string(r.Raw), front) || strings.Contains(person["key"].(string), "/") {
		t.Fatalf("a body person is an id, never a key: %s", r.Raw)
	}
	// Asking again while it renders answers 202 and sends nothing.
	if r := e.render(t, v, nil); r.Status != 202 || len(e.outbox(t, kafka.EventTryOnRenderRequested)) != 0 {
		t.Fatalf("second ask: %d", r.Status)
	}
	if rr, _ := e.renderOf(t, v).(map[string]any); rr["status"] != "rendering" || rr["person_kind"] != "body" || rr["image_url"] != nil {
		t.Fatalf("look while rendering: %v", rr)
	}

	// The result turns the look ready; asking again is a cache hit.
	key := e.finish(t, ev)
	r = e.render(t, v, nil)
	if r.Status != 200 || r.json(t)["status"] != "ready" || r.json(t)["person_kind"] != "body" || r.json(t)["image_url"] != "https://signed.test/"+key {
		t.Fatalf("ready: %d %s", r.Status, r.Raw)
	}
	if len(e.outbox(t, kafka.EventTryOnRenderRequested)) != 0 {
		t.Fatal("a cache hit sent a request")
	}
	if rr, _ := e.renderOf(t, v).(map[string]any); rr["status"] != "ready" || rr["image_url"] != "https://signed.test/"+key {
		t.Fatalf("look when ready: %v", rr)
	}

	// Consent to the photo: a new person source, so a new picture, made from the photo.
	if r := e.call(t, v, "PUT", "/api/v1/me/try-on-consent", map[string]any{"try_on_photo_consent": true}); r.Status != 200 || r.json(t)["try_on_photo_consent"] != true || r.json(t)["updated_at"] == nil {
		t.Fatalf("consent: %d %s", r.Status, r.Raw)
	}
	r = e.render(t, v, nil)
	if r.Status != 202 || r.json(t)["person_kind"] != "photo" || strings.Contains(string(r.Raw), front) {
		t.Fatalf("photo render: %d %s", r.Status, r.Raw)
	}
	ev = e.outbox(t, kafka.EventTryOnRenderRequested)[0]
	if p, _ := ev["person"].(map[string]any); p["kind"] != "photo" || p["key"] != front || ev["measures"] != nil || ev["look"] != nil {
		t.Fatalf("photo event: %v", ev)
	}
	// The photo never reaches the client, in any response.
	if body := e.call(t, v, "GET", "/api/v1/posts/"+e.post+"/try-on", nil); strings.Contains(string(body.Raw), "front") {
		t.Fatalf("the look names the photo: %s", body.Raw)
	}

	// Withdrawing the photo consent puts the body back: that picture is the cached one.
	if r := e.call(t, v, "PUT", "/api/v1/me/try-on-consent", map[string]any{"try_on_photo_consent": false}); r.Status != 200 {
		t.Fatalf("withdraw: %d %s", r.Status, r.Raw)
	}
	if r := e.render(t, v, nil); r.Status != 200 || r.json(t)["person_kind"] != "body" {
		t.Fatalf("photo consent withdrawn: %d %s", r.Status, r.Raw)
	}
}

func TestRenderChoicesAreTheLooksOwnAndEachIsItsOwnPicture(t *testing.T) {
	e := renderSetup(t)
	e.vaultSession(t, e.viewer, "")
	if r := e.render(t, e.viewer, map[string]any{"fabric_id": "silk"}); r.Status != 422 {
		t.Fatalf("a fabric the look does not offer: %d %s", r.Status, r.Raw)
	}
	if r := e.render(t, e.viewer, map[string]any{"colour_id": "teal"}); r.Status != 422 {
		t.Fatalf("a colour the look does not offer: %d %s", r.Status, r.Raw)
	}
	if r := e.render(t, e.viewer, map[string]any{"fabric_id": "ankara", "colour_id": "rose"}); r.Status != 202 {
		t.Fatalf("a choice: %d %s", r.Status, r.Raw)
	}
	ev := e.outbox(t, kafka.EventTryOnRenderRequested)[0]
	if ev["fabric_id"] != "ankara" || ev["colour_id"] != "rose" || ev["colour_hex"] != "#D9A7A8" {
		t.Fatalf("event: %v", ev)
	}
	if r := e.render(t, e.viewer, map[string]any{"fabric_id": "ankara", "colour_id": "rose"}); r.Status != 202 || len(e.outbox(t, kafka.EventTryOnRenderRequested)) != 0 {
		t.Fatalf("same choice asks again: %d", r.Status)
	}
	if r := e.render(t, e.viewer, map[string]any{"fabric_id": "lace", "colour_id": "rose"}); r.Status != 202 || len(e.outbox(t, kafka.EventTryOnRenderRequested)) != 1 {
		t.Fatalf("another fabric is another picture: %d", r.Status)
	}
	if n := e.scalar(t, `SELECT count(*) FROM try_on_render WHERE account_id = $1`, e.viewer.AccountID); n != 2 {
		t.Fatalf("rows: %d", n)
	}
}

func TestARenderNeedsAVisiblePostWithAReadyGarment(t *testing.T) {
	e := renderSetup(t)
	e.vaultSession(t, e.viewer, "")
	bare := e.garmentPost(t, e.ada, "Linen set")
	if r := e.call(t, e.viewer, "POST", "/api/v1/posts/"+bare+"/try-on/render", nil); r.Status != 404 || r.errCode(t) != "garment_not_ready" {
		t.Fatalf("garment not ready: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, e.viewer, "POST", "/api/v1/posts/00000000-0000-4000-8000-0000000000aa/try-on/render", nil); r.Status != 404 {
		t.Fatalf("no such post: %d", r.Status)
	}
	if r := e.call(t, e.viewer, "POST", "/api/v1/posts/not-an-id/try-on/render", nil); r.Status != 404 {
		t.Fatalf("a bad id: %d", r.Status)
	}
	e.exec(t, `UPDATE post SET hidden_at = now() WHERE id = $1`, e.post)
	if r := e.render(t, e.viewer, nil); r.Status != 404 {
		t.Fatalf("hidden post: %d", r.Status)
	}
	e.exec(t, `UPDATE post SET hidden_at = NULL WHERE id = $1`, e.post)
	e.block(t, e.viewer, e.ada)
	if r := e.render(t, e.viewer, nil); r.Status != 404 {
		t.Fatalf("blocked designer: %d", r.Status)
	}
	if n := e.scalar(t, `SELECT count(*) FROM try_on_render`); n != 0 {
		t.Fatalf("rows: %d", n)
	}
}

func TestRenderLimitsAnswer429WithRetryAfter(t *testing.T) {
	e := renderSetup(t)
	e.vaultSession(t, e.viewer, "")
	e.s.Config.TryOn.RendersPerPostHour = 2
	e.s.Config.TryOn.RendersPerDay = 3
	for _, fabric := range []string{"ankara", "lace"} {
		if r := e.render(t, e.viewer, map[string]any{"fabric_id": fabric}); r.Status != 202 {
			t.Fatalf("render %s: %d %s", fabric, r.Status, r.Raw)
		}
	}
	r := e.render(t, e.viewer, map[string]any{"colour_id": "rose"})
	if r.Status != 429 || r.Header.Get("Retry-After") == "" || r.errCode(t) != "rate_limited" {
		t.Fatalf("third for one post in an hour: %d %v %s", r.Status, r.Header, r.Raw)
	}
	assertLimitDetails(t, r, "render_post_hour_limit", 2, 3600)
	// A cache hit costs nothing; another post has its own hour.
	if r := e.render(t, e.viewer, map[string]any{"fabric_id": "ankara"}); r.Status != 202 {
		t.Fatalf("a cache hit over the limit: %d", r.Status)
	}
	second := e.garmentPost(t, e.ada, "Wrap dress")
	job := e.outbox(t, kafka.EventTryOnGarmentRequested)[0]["job_id"].(string)
	e.deliverAs(t, kafka.EventTryOnGarmentResult, job, garmentReady(second, job), e.s.OnGarmentResult)
	if r := e.call(t, e.viewer, "POST", "/api/v1/posts/"+second+"/try-on/render", nil); r.Status != 202 {
		t.Fatalf("another post: %d %s", r.Status, r.Raw)
	}
	third := e.garmentPost(t, e.ada, "Kaftan")
	job = e.outbox(t, kafka.EventTryOnGarmentRequested)[0]["job_id"].(string)
	e.deliverAs(t, kafka.EventTryOnGarmentResult, job, garmentReady(third, job), e.s.OnGarmentResult)
	if r := e.call(t, e.viewer, "POST", "/api/v1/posts/"+third+"/try-on/render", nil); r.Status != 429 || r.Header.Get("Retry-After") == "" {
		t.Fatalf("fourth in 24 hours: %d %s", r.Status, r.Raw)
	} else {
		assertLimitDetails(t, r, "render_day_limit", 3, 86400)
	}
	// Deleting pictures does not give the budget back.
	e.call(t, e.viewer, "DELETE", "/api/v1/posts/"+e.post+"/try-on/render", nil)
	if r := e.call(t, e.viewer, "POST", "/api/v1/posts/"+third+"/try-on/render", nil); r.Status != 429 {
		t.Fatalf("after deleting: %d", r.Status)
	}
	// Another shopper is not held to this one's count.
	e.vaultSession(t, e.other, "")
	if r := e.render(t, e.other, nil); r.Status != 202 {
		t.Fatalf("another shopper: %d %s", r.Status, r.Raw)
	}
}

// The store review account is one login on every device and for every reviewer, so it is
// not locked out by the limits one shopper is held to (the 17 Dec click-through hit the day limit).
func TestReviewAccountRenderLimitsAreWider(t *testing.T) {
	e := renderSetup(t)
	e.vaultSession(t, e.viewer, "")
	e.s.Config.TryOn.RendersPerPostHour = 1
	e.s.Config.TryOn.RendersPerDay = 1
	e.exec(t, `UPDATE account SET review_account = true, google_sub = NULL, apple_sub = NULL WHERE id = $1`, e.viewer.AccountID)
	for _, fabric := range []string{"ankara", "lace"} {
		if r := e.render(t, e.viewer, map[string]any{"fabric_id": fabric}); r.Status != 202 {
			t.Fatalf("review account render %s: %d %s", fabric, r.Status, r.Raw)
		}
	}
}

func TestRendersAreThePrivatePropertyOfTheirOwner(t *testing.T) {
	e := renderSetup(t)
	e.vaultSession(t, e.viewer, "")
	e.vaultSession(t, e.other, "")
	e.render(t, e.viewer, nil)
	key := e.finish(t, e.outbox(t, kafka.EventTryOnRenderRequested)[0])

	// Nobody else sees it: not another shopper, not the designer, not anyone signed out.
	for name, who := range map[string]*service.Principal{"another shopper": e.other, "the designer": e.ada} {
		if got := e.renderOf(t, who); got != nil {
			t.Errorf("%s reads %v", name, got)
		}
	}
	for _, path := range []string{"/api/v1/posts/" + e.post, "/api/v1/explore", "/api/v1/profiles/" + e.ada.Username + "/posts", "/api/v1/posts/" + e.post + "/try-on"} {
		for _, who := range []*service.Principal{e.other, e.ada, nil} {
			if r := e.call(t, who, "GET", path, nil); strings.Contains(string(r.Raw), key) || strings.Contains(string(r.Raw), "tryon-render") {
				t.Errorf("%s leaks the picture to %v: %s", path, who != nil, r.Raw)
			}
		}
	}
	// Row-level security keeps the rows to their owner, whatever the query asks.
	count := func(who *service.Principal) (n int) {
		if err := e.db.AsAccount(context.Background(), who.AccountID, func(tx pgx.Tx) error {
			return tx.QueryRow(context.Background(), `SELECT count(*) FROM try_on_render`).Scan(&n)
		}); err != nil {
			t.Fatal(err)
		}
		return n
	}
	if count(e.viewer) != 1 || count(e.other) != 0 || count(e.ada) != 0 {
		t.Fatalf("rows seen: owner %d, other %d, designer %d", count(e.viewer), count(e.other), count(e.ada))
	}
	if err := e.db.AsAccount(context.Background(), e.other.AccountID, func(tx pgx.Tx) error {
		_, err := tx.Exec(context.Background(), `INSERT INTO try_on_render (account_id, post_id, variant_hash, job_id, person_kind)
			VALUES ($1, $2, 'aaaaaaaaaaaaaaaaaaaa', 'j', 'body')`, e.viewer.AccountID, e.post)
		return err
	}); err == nil {
		t.Fatal("an account wrote a row for another account")
	}
	// Another account's delete leaves the picture and its file.
	if r := e.call(t, e.other, "DELETE", "/api/v1/posts/"+e.post+"/try-on/render", nil); r.Status != 204 {
		t.Fatalf("another account's delete: %d", r.Status)
	}
	if n := e.scalar(t, `SELECT count(*) FROM try_on_render WHERE account_id = $1 AND status = 'ready'`, e.viewer.AccountID); n != 1 || e.store.objects[key] == nil {
		t.Fatalf("another account deleted the picture: %d rows, file %v", n, e.store.objects[key] != nil)
	}
	// The owner's delete removes the rows and the files; nothing is left to read.
	if r := e.call(t, e.viewer, "DELETE", "/api/v1/posts/"+e.post+"/try-on/render", nil); r.Status != 204 {
		t.Fatalf("delete: %d", r.Status)
	}
	if n := e.scalar(t, `SELECT count(*) FROM try_on_render`); n != 0 || e.store.objects[key] != nil || e.renderOf(t, e.viewer) != nil {
		t.Fatalf("after delete: %d rows, file %v", n, e.store.objects[key] != nil)
	}
	// A late result for a deleted picture deletes its file and changes nothing.
	e.render(t, e.viewer, map[string]any{"fabric_id": "ankara"})
	ev := e.outbox(t, kafka.EventTryOnRenderRequested)[0]
	e.call(t, e.viewer, "DELETE", "/api/v1/posts/"+e.post+"/try-on/render", nil)
	late := e.finish(t, ev)
	if e.store.objects[late] != nil || e.scalar(t, `SELECT count(*) FROM try_on_render`) != 0 {
		t.Fatal("a late result for a deleted picture was kept")
	}
}

func TestRenderResultsAreHeldToTheirJobAndTheEnvironment(t *testing.T) {
	e := renderSetup(t)
	e.vaultSession(t, e.viewer, "")
	e.render(t, e.viewer, nil)
	ev := e.outbox(t, kafka.EventTryOnRenderRequested)[0]
	job := ev["job_id"].(string)
	res := func(job, account, key string) map[string]any {
		return map[string]any{"job_id": job, "post_id": e.post, "account_id": account, "status": "ready", "image_key": key, "reason": nil}
	}
	good := "apparule/test/media/tryon-render/" + e.viewer.AccountID + "/" + job + ".jpg"
	state := func() string {
		var s string
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			return tx.QueryRow(ctx, `SELECT status || ':' || coalesce(reason, '') || ':' || (image_key IS NOT NULL)::text FROM try_on_render WHERE account_id = $1`, e.viewer.AccountID).Scan(&s)
		})
		return s
	}

	// A stale job id, another account's id and a repeated request change nothing.
	e.store.objects[good] = []byte("render")
	e.deliverAs(t, kafka.EventTryOnRenderResult, "stale-1", res("00000000-0000-4000-8000-00000000dead", e.viewer.AccountID, good), e.s.OnTryOnRenderResult)
	e.deliverAs(t, kafka.EventTryOnRenderResult, "other-1", res(job, e.other.AccountID, good), e.s.OnTryOnRenderResult)
	if got := state(); got != "queued::false" {
		t.Fatalf("a stale or foreign result changed the row: %s", got)
	}
	// A picture outside this environment fails the render and is never stored.
	e.deliverAs(t, kafka.EventTryOnRenderResult, job, res(job, e.viewer.AccountID, "someone-else/render.jpg"), e.s.OnTryOnRenderResult)
	if got := state(); got != "failed:result_rejected:false" {
		t.Fatalf("a foreign key: %s", got)
	}
	// The first result per request wins: a later good one for the same request is dropped.
	e.deliverAs(t, kafka.EventTryOnRenderResult, job, res(job, e.viewer.AccountID, good), e.s.OnTryOnRenderResult)
	if got := state(); got != "failed:result_rejected:false" {
		t.Fatalf("a second result for the request: %s", got)
	}
	if r := e.render(t, e.viewer, nil); r.Status != 202 || r.json(t)["status"] != "rendering" {
		t.Fatalf("failed render asked again: %d %s", r.Status, r.Raw)
	}
	again := e.outbox(t, kafka.EventTryOnRenderRequested)
	if len(again) != 1 || again[0]["job_id"] == job {
		t.Fatalf("a failed render is queued again under a new job: %v", again)
	}
	// The old job's late result is ignored; the new job's own failure carries its reason.
	e.deliverAs(t, kafka.EventTryOnRenderResult, "old-2", res(job, e.viewer.AccountID, good), e.s.OnTryOnRenderResult)
	if got := state(); got != "queued::false" {
		t.Fatalf("the old job's result applied: %s", got)
	}
	next := again[0]["job_id"].(string)
	e.deliverAs(t, kafka.EventTryOnRenderResult, next, map[string]any{"job_id": next, "post_id": e.post, "account_id": e.viewer.AccountID, "status": "failed", "image_key": nil, "reason": "no_person_found"}, e.s.OnTryOnRenderResult)
	if rr, _ := e.renderOf(t, e.viewer).(map[string]any); rr["status"] != "failed" || rr["reason"] != "no_person_found" || rr["image_url"] != nil {
		t.Fatalf("failed look: %v", rr)
	}
	// A result that cannot be applied fails its open job.
	e.render(t, e.viewer, nil)
	last := e.outbox(t, kafka.EventTryOnRenderRequested)[0]["job_id"].(string)
	if err := e.s.OnTryOnRenderResultFailed(context.Background(), []byte(`{"job_id":"`+last+`"}`), context.Canceled); err != nil {
		t.Fatal(err)
	}
	if got := state(); got != "failed:result_not_applied:false" {
		t.Fatalf("an unapplied result: %s", got)
	}
}

func TestARenderOpenForTooLongReadsAsFailedAndMayBeAskedAgain(t *testing.T) {
	e := renderSetup(t)
	e.vaultSession(t, e.viewer, "")
	e.render(t, e.viewer, nil)
	old := e.outbox(t, kafka.EventTryOnRenderRequested)[0]
	e.exec(t, `UPDATE try_on_render SET requested_at = now() - interval '20 minutes'`)
	if rr, _ := e.renderOf(t, e.viewer).(map[string]any); rr["status"] != "failed" || rr["reason"] != "timed_out" {
		t.Fatalf("stuck render: %v", rr)
	}
	if r := e.render(t, e.viewer, nil); r.Status != 202 {
		t.Fatalf("asked again: %d", r.Status)
	}
	fresh := e.outbox(t, kafka.EventTryOnRenderRequested)
	if len(fresh) != 1 || fresh[0]["job_id"] == old["job_id"] {
		t.Fatalf("a stuck render is sent again under a new job: %v", fresh)
	}
	// The stuck job's late picture is ignored and removed.
	late := e.finish(t, old)
	if e.store.objects[late] != nil || e.scalar(t, `SELECT count(*) FROM try_on_render WHERE status = 'queued'`) != 1 {
		t.Fatal("a late result from the stuck job was applied or kept")
	}
}

func TestRenderNeedsItsCapabilityButNeverBlocksDeletingOne(t *testing.T) {
	e := renderSetup(t)
	e.vaultSession(t, e.viewer, "")
	e.render(t, e.viewer, nil)
	key := e.finish(t, e.outbox(t, kafka.EventTryOnRenderRequested)[0])
	off := capability.All()
	off.TryOnRender = false
	e.s.Capabilities = &off
	for _, r := range []srReply{e.render(t, e.viewer, nil), e.call(t, e.viewer, "POST", "/api/v1/me/measure/portrait", nil)} {
		if r.Status != 503 || r.errCode(t) != "capability_unavailable" || !strings.Contains(string(r.Raw), "try_on_render") {
			t.Fatalf("capability off: %d %s", r.Status, r.Raw)
		}
	}
	if rr, _ := e.renderOf(t, e.viewer).(map[string]any); rr["status"] != "ready" {
		t.Fatalf("existing picture while off: %v", rr)
	}
	if r := e.call(t, e.viewer, "DELETE", "/api/v1/posts/"+e.post+"/try-on/render", nil); r.Status != 204 || e.store.objects[key] != nil {
		t.Fatalf("delete while off: %d", r.Status)
	}
	if got := e.call(t, e.viewer, "GET", "/api/v1/capabilities", nil).json(t); got["try_on_render"] != false {
		t.Fatalf("capabilities: %v", got)
	}
}

func TestWithdrawingConsentDeletesThePicturesMadeFromThePhoto(t *testing.T) {
	e := renderSetup(t)
	front := "apparule/test/captures/v.jpg"
	e.vaultSession(t, e.viewer, front)
	consent := func(on bool) srReply {
		return e.call(t, e.viewer, "PUT", "/api/v1/me/try-on-consent", map[string]any{"try_on_photo_consent": on})
	}
	if r := e.call(t, e.viewer, "GET", "/api/v1/me/try-on-consent", nil); r.Status != 200 || r.json(t)["try_on_photo_consent"] != false || r.json(t)["updated_at"] != nil {
		t.Fatalf("default: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, e.viewer, "PUT", "/api/v1/me/try-on-consent", map[string]any{}); r.Status != 422 {
		t.Fatalf("no value: %d", r.Status)
	}
	if r := e.call(t, nil, "GET", "/api/v1/me/try-on-consent", nil); r.Status != 401 {
		t.Fatalf("signed out: %d", r.Status)
	}
	// One picture from the body, one from the photo, one portrait.
	e.render(t, e.viewer, nil)
	body := e.finish(t, e.outbox(t, kafka.EventTryOnRenderRequested)[0])
	consent(true)
	e.render(t, e.viewer, nil)
	photo := e.finish(t, e.outbox(t, kafka.EventTryOnRenderRequested)[0])
	e.chooseBody(t, e.viewer, "women")
	e.call(t, e.viewer, "POST", "/api/v1/me/measure/portrait", nil)
	portrait := e.finish(t, e.outbox(t, kafka.EventTryOnRenderRequested)[0])
	if r := consent(false); r.Status != 200 || r.json(t)["try_on_photo_consent"] != false {
		t.Fatalf("withdraw: %d %s", r.Status, r.Raw)
	}
	if e.store.objects[photo] != nil || e.store.objects[portrait] != nil || e.store.objects[body] == nil {
		t.Fatalf("files after withdrawing: photo %v, portrait %v, body %v", e.store.objects[photo] != nil, e.store.objects[portrait] != nil, e.store.objects[body] != nil)
	}
	if n := e.scalar(t, `SELECT count(*) FROM try_on_render WHERE person_kind = 'photo'`); n != 0 {
		t.Fatalf("photo rows left: %d", n)
	}
	if n := e.scalar(t, `SELECT count(*) FROM try_on_render WHERE person_kind = 'body'`); n != 1 {
		t.Fatalf("body rows: %d", n)
	}
}

func TestErasingAnAccountDeletesItsPicturesAndAPostDeletesEveryonesOfIt(t *testing.T) {
	e := renderSetup(t)
	e.vaultSession(t, e.viewer, "apparule/test/captures/v.jpg")
	e.vaultSession(t, e.other, "")
	e.call(t, e.viewer, "PUT", "/api/v1/me/try-on-consent", map[string]any{"try_on_photo_consent": true})
	e.render(t, e.viewer, nil)
	viewerPic := e.finish(t, e.outbox(t, kafka.EventTryOnRenderRequested)[0])
	e.chooseBody(t, e.viewer, "women")
	e.call(t, e.viewer, "POST", "/api/v1/me/measure/portrait", nil)
	viewerPortrait := e.finish(t, e.outbox(t, kafka.EventTryOnRenderRequested)[0])
	e.render(t, e.other, nil)
	otherPic := e.finish(t, e.outbox(t, kafka.EventTryOnRenderRequested)[0])

	e.deleteAndAge(t, e.viewer)
	if err := e.sweeper().Retention(context.Background()); err != nil {
		t.Fatalf("retention: %v", err)
	}
	if e.store.objects[viewerPic] != nil || e.store.objects[viewerPortrait] != nil || e.store.objects[otherPic] == nil {
		t.Fatalf("files after the purge: %v %v, the other's %v", e.store.objects[viewerPic] != nil, e.store.objects[viewerPortrait] != nil, e.store.objects[otherPic] != nil)
	}
	if n := e.scalar(t, `SELECT count(*) FROM try_on_render WHERE account_id = $1`, e.viewer.AccountID); n != 0 {
		t.Fatalf("rows left for the erased account: %d", n)
	}
	if n := e.scalar(t, `SELECT count(*) FROM try_on_render_request WHERE account_id = $1`, e.viewer.AccountID); n != 0 {
		t.Fatalf("request log left for the erased account: %d", n)
	}

	// The designer deleting the post takes every shopper's picture of it, rows and files.
	if r := e.call(t, e.ada, "DELETE", "/api/v1/posts/"+e.post, nil); r.Status != 204 {
		t.Fatalf("delete post: %d %s", r.Status, r.Raw)
	}
	if e.store.objects[otherPic] != nil || e.scalar(t, `SELECT count(*) FROM try_on_render WHERE post_id IS NOT NULL`) != 0 {
		t.Fatal("a shopper's picture of a deleted post was kept")
	}
}

func TestErasingADesignerDeletesEveryShoppersPicturesOfTheirPosts(t *testing.T) {
	e := renderSetup(t)
	e.vaultSession(t, e.other, "")
	e.render(t, e.other, nil)
	pic := e.finish(t, e.outbox(t, kafka.EventTryOnRenderRequested)[0])
	e.deleteAndAge(t, e.ada)
	if err := e.sweeper().Retention(context.Background()); err != nil {
		t.Fatalf("retention: %v", err)
	}
	if e.store.objects[pic] != nil || e.scalar(t, `SELECT count(*) FROM try_on_render`) != 0 {
		t.Fatalf("a picture of an erased designer's post was kept: file %v", e.store.objects[pic] != nil)
	}
}

func TestLogsNameNoKeysOrURLs(t *testing.T) {
	e := renderSetup(t)
	e.vaultSession(t, e.viewer, "apparule/test/captures/secret-front.jpg")
	var logs strings.Builder
	restore := captureLogs(&logs)
	defer restore()
	e.call(t, e.viewer, "PUT", "/api/v1/me/try-on-consent", map[string]any{"try_on_photo_consent": true})
	e.render(t, e.viewer, nil)
	ev := e.outbox(t, kafka.EventTryOnRenderRequested)[0]
	job := ev["job_id"].(string)
	e.deliverAs(t, kafka.EventTryOnRenderResult, job, map[string]any{"job_id": job, "post_id": e.post, "account_id": e.viewer.AccountID, "status": "ready", "image_key": "elsewhere/secret-render.jpg", "reason": nil}, e.s.OnTryOnRenderResult)
	if out := logs.String(); strings.Contains(out, "secret-") || strings.Contains(out, "https://") || strings.Contains(out, "captures/") {
		t.Fatalf("logs carry a key or url: %s", out)
	}
}

// captureLogs sends the default logger to w until the returned function runs.
func captureLogs(w io.Writer) func() {
	prev := slog.Default()
	slog.SetDefault(slog.New(slog.NewJSONHandler(w, &slog.HandlerOptions{Level: slog.LevelDebug})))
	return func() { slog.SetDefault(prev) }
}

func TestAPortraitIsMadeFromTheFrontPhotoOnlyAndNeverTheBody(t *testing.T) {
	e := renderSetup(t)
	v := e.viewer
	// This app asks which body to show when the API needs it.
	portrait := func(method string) srReply {
		return e.call(t, v, method, "/api/v1/me/measure/portrait", nil, capability.HandlesHeader, capability.AnswerBodyChoiceRequired)
	}

	if r := e.call(t, nil, "POST", "/api/v1/me/measure/portrait", nil); r.Status != 401 {
		t.Fatalf("signed out: %d", r.Status)
	}
	if r := portrait("GET"); r.Status != 200 || strings.TrimSpace(string(r.Raw)) != "null" {
		t.Fatalf("before any: %d %s", r.Status, r.Raw)
	}
	if r := portrait("POST"); r.Status != 409 || r.errCode(t) != "no_person" || !strings.Contains(string(r.Raw), "capture_photo") {
		t.Fatalf("nobody: %d %s", r.Status, r.Raw)
	}
	// A body with measurements but no photo is not enough: portraits never use the body.
	e.vaultSession(t, v, "")
	if r := portrait("POST"); r.Status != 409 || r.errCode(t) != "no_person" {
		t.Fatalf("no photo: %d %s", r.Status, r.Raw)
	}
	front := "apparule/test/captures/portrait-front.jpg"
	e.vaultSession(t, v, front)
	if r := portrait("POST"); r.Status != 409 || r.errCode(t) != "consent_required" || !strings.Contains(string(r.Raw), "try_on_photo") {
		t.Fatalf("no consent: %d %s", r.Status, r.Raw)
	}
	e.call(t, v, "PUT", "/api/v1/me/try-on-consent", map[string]any{"try_on_photo_consent": true})
	// A body never chosen is not guessed from the measurement set: the app asks first.
	e.exec(t, `UPDATE customer SET measurement_template = 'men' WHERE id = $1`, v.SelfCustomerID)
	if r := portrait("POST"); r.Status != 409 || r.errCode(t) != "body_choice_required" {
		t.Fatalf("no body chosen: %d %s", r.Status, r.Raw)
	}
	if n := e.scalar(t, `SELECT count(*) FROM try_on_render`); n != 0 || len(e.outbox(t, kafka.EventTryOnRenderRequested)) != 0 {
		t.Fatalf("a refused portrait left a row or a request: %d", n)
	}
	e.chooseBody(t, v, "women")

	r := portrait("POST")
	if r.Status != 202 || r.json(t)["status"] != "rendering" || r.json(t)["image_url"] != nil || strings.Contains(string(r.Raw), front) {
		t.Fatalf("portrait: %d %s", r.Status, r.Raw)
	}
	events := e.outbox(t, kafka.EventTryOnRenderRequested)
	if len(events) != 1 {
		t.Fatalf("requests: %d", len(events))
	}
	ev := events[0]
	person, _ := ev["person"].(map[string]any)
	if ev["purpose"] != "portrait" || ev["post_id"] != nil || ev["account_id"] != v.AccountID || person["kind"] != "photo" || person["key"] != front ||
		ev["garment_image_key"] != nil || ev["garment_glb_key"] != nil || ev["measures"] != nil || ev["wearer"] != "female" {
		t.Fatalf("event: %v", ev)
	}
	if r := portrait("POST"); r.Status != 202 || len(e.outbox(t, kafka.EventTryOnRenderRequested)) != 0 {
		t.Fatalf("asked again while rendering: %d", r.Status)
	}
	// The body choice picks the wearer over the vault profile, and a new wearer is a new portrait.
	e.chooseBody(t, v, "men")
	if r := portrait("POST"); r.Status != 202 {
		t.Fatalf("men's body: %d", r.Status)
	}
	men := e.outbox(t, kafka.EventTryOnRenderRequested)
	if len(men) != 1 || men[0]["wearer"] != "male" {
		t.Fatalf("wearer: %v", men)
	}

	key := e.finish(t, ev)
	if got := e.scalar(t, `SELECT count(*) FROM try_on_render WHERE purpose = 'portrait' AND status = 'ready' AND post_id IS NULL`); got != 1 {
		t.Fatalf("the portrait is not ready: %d", got)
	}
	// The unisex body wears no set (owner ruling 14 Dec, N215): its own portrait, the photo as taken.
	// It is one more portrait in the hour, so the hour's cap (3) rises by one for it.
	e.s.Config.TryOn.RendersPerPortraitHour = 4
	e.chooseBody(t, v, "neutral")
	if r := portrait("POST"); r.Status != 202 || r.json(t)["status"] != "rendering" {
		t.Fatalf("unisex body: %d %s", r.Status, r.Raw)
	}
	if uni := e.outbox(t, kafka.EventTryOnRenderRequested); len(uni) != 1 || uni[0]["wearer"] != "unisex" {
		t.Fatalf("unisex wearer: %v", uni)
	}
	e.chooseBody(t, v, "women") // back to the women's body: its ready portrait again
	r = portrait("POST")
	if r.Status != 200 || r.json(t)["status"] != "ready" || r.json(t)["image_url"] != "https://signed.test/"+key {
		t.Fatalf("ready: %d %s", r.Status, r.Raw)
	}
	if g := portrait("GET").json(t); g["status"] != "ready" || g["image_url"] != "https://signed.test/"+key {
		t.Fatalf("current portrait: %v", g)
	}
	// The man's portrait still rendering is not the current one while the body is the woman's.
	e.finish(t, men[0])

	// Measuring again with another photo: the old picture is not returned, a new one is asked for.
	e.vaultSession(t, v, "apparule/test/captures/portrait-front-2.jpg")
	if got := portrait("GET"); strings.TrimSpace(string(got.Raw)) != "null" {
		t.Fatalf("a stale portrait after measuring again: %s", got.Raw)
	}
	if r := portrait("POST"); r.Status != 202 || r.json(t)["status"] != "rendering" {
		t.Fatalf("new photo: %d %s", r.Status, r.Raw)
	}
	if again := e.outbox(t, kafka.EventTryOnRenderRequested); len(again) != 1 || again[0]["person"].(map[string]any)["key"] != "apparule/test/captures/portrait-front-2.jpg" {
		t.Fatalf("request for the new photo: %v", again)
	}
	if g := portrait("GET").json(t); g["status"] != "rendering" {
		t.Fatalf("the new portrait: %v", g)
	}
	// A session with no photo leaves no portrait to show.
	e.vaultSession(t, v, "")
	if got := portrait("GET"); strings.TrimSpace(string(got.Raw)) != "null" {
		t.Fatalf("portrait with no photo: %s", got.Raw)
	}
	// The same file captured again is a new photo version: the old picture does not carry over.
	e.vaultSession(t, v, front)
	if got := portrait("GET"); strings.TrimSpace(string(got.Raw)) != "null" {
		t.Fatalf("a portrait of an earlier capture of the same file: %s", got.Raw)
	}
	// A portrait is never another account's, never on a look, and nobody else reads it.
	if got := e.call(t, e.other, "GET", "/api/v1/me/measure/portrait", nil); strings.TrimSpace(string(got.Raw)) != "null" {
		t.Fatalf("another account reads %s", got.Raw)
	}
	if rr := e.renderOf(t, v); rr != nil {
		t.Fatalf("a portrait on a look: %v", rr)
	}
	if r := e.call(t, e.other, "DELETE", "/api/v1/me/measure/portrait", nil); r.Status != 204 || e.store.objects[key] == nil {
		t.Fatalf("another account's delete: %d", r.Status)
	}
	if r := portrait("DELETE"); r.Status != 204 || e.store.objects[key] != nil || strings.TrimSpace(string(portrait("GET").Raw)) != "null" {
		t.Fatalf("delete: %d", r.Status)
	}
}

// An app built before the body question (no X-Apparule-Handles) is never
// answered 409 body_choice_required, which it could not act on: it keeps the
// older portrait, dressed for the measurement set (else the women's set).
func TestAnAppThatCannotAskWhichBodyKeepsTheGuessedPortrait(t *testing.T) {
	e := renderSetup(t)
	v := e.viewer
	e.vaultSession(t, v, "apparule/test/captures/portrait-front.jpg")
	e.call(t, v, "PUT", "/api/v1/me/try-on-consent", map[string]any{"try_on_photo_consent": true})
	e.exec(t, `UPDATE customer SET measurement_template = 'men' WHERE id = $1`, v.SelfCustomerID)

	if r := e.call(t, v, "POST", "/api/v1/me/measure/portrait", nil, capability.HandlesHeader, "something_else, "+capability.AnswerBodyChoiceRequired); r.Status != 409 || r.errCode(t) != "body_choice_required" {
		t.Fatalf("an app that asks: %d %s", r.Status, r.Raw)
	}
	r := e.call(t, v, "POST", "/api/v1/me/measure/portrait", nil)
	if r.Status != 202 || r.json(t)["status"] != "rendering" {
		t.Fatalf("an older app: %d %s", r.Status, r.Raw)
	}
	if ev := e.outbox(t, kafka.EventTryOnRenderRequested); len(ev) != 1 || ev[0]["wearer"] != "male" {
		t.Fatalf("an older app's portrait: %v", ev)
	}
	if n := e.scalar(t, `SELECT count(*) FROM account WHERE id = $1 AND body_choice IS NOT NULL`, v.AccountID); n != 0 {
		t.Fatal("the portrait chose a body for the account")
	}
}

func TestPortraitsShareTheDayLimitAndHaveAnHourLimitOfTheirOwn(t *testing.T) {
	e := renderSetup(t)
	e.vaultSession(t, e.viewer, "apparule/test/captures/limit-front.jpg")
	e.call(t, e.viewer, "PUT", "/api/v1/me/try-on-consent", map[string]any{"try_on_photo_consent": true})
	portrait := func() srReply { return e.call(t, e.viewer, "POST", "/api/v1/me/measure/portrait", nil) }
	// Each change of wearer is a new portrait to ask for.
	for i, choice := range []string{"women", "men", "women"} {
		e.chooseBody(t, e.viewer, choice)
		e.exec(t, `UPDATE try_on_render SET status = 'failed' WHERE purpose = 'portrait'`)
		if r := portrait(); r.Status != 202 {
			t.Fatalf("portrait %d: %d %s", i, r.Status, r.Raw)
		}
	}
	e.chooseBody(t, e.viewer, "men")
	e.exec(t, `UPDATE try_on_render SET status = 'failed' WHERE purpose = 'portrait'`)
	if r := portrait(); r.Status != 429 || r.Header.Get("Retry-After") == "" {
		t.Fatalf("fourth portrait in an hour: %d %s", r.Status, r.Raw)
	} else {
		assertLimitDetails(t, r, "render_portrait_hour_limit", 3, 3600)
	}
	// Portraits count in the account's day limit with the pictures of looks.
	e.s.Config.TryOn.RendersPerDay = 4
	e.vaultSession(t, e.viewer, "apparule/test/captures/limit-front.jpg")
	if r := e.render(t, e.viewer, nil); r.Status != 202 {
		t.Fatalf("a look after three portraits: %d %s", r.Status, r.Raw)
	}
	if r := e.render(t, e.viewer, map[string]any{"fabric_id": "lace"}); r.Status != 429 {
		t.Fatalf("the fifth in 24 hours: %d %s", r.Status, r.Raw)
	}
}

func TestALookPictureMadeFromAnOldPhotoIsNotShownOnceThePhotoChanged(t *testing.T) {
	e := renderSetup(t)
	v := e.viewer
	e.vaultSession(t, v, "apparule/test/captures/old.jpg")
	e.call(t, v, "PUT", "/api/v1/me/try-on-consent", map[string]any{"try_on_photo_consent": true})
	e.render(t, v, nil)
	key := e.finish(t, e.outbox(t, kafka.EventTryOnRenderRequested)[0])
	if rr, _ := e.renderOf(t, v).(map[string]any); rr["status"] != "ready" || rr["person_kind"] != "photo" || rr["image_url"] != "https://signed.test/"+key {
		t.Fatalf("current photo: %v", rr)
	}
	// Measuring again with a new photo: the look shows no picture, and asking makes a new one.
	e.vaultSession(t, v, "apparule/test/captures/new.jpg")
	if got := e.renderOf(t, v); got != nil {
		t.Fatalf("a picture of the old photo: %v", got)
	}
	if r := e.render(t, v, nil); r.Status != 202 || r.json(t)["person_kind"] != "photo" {
		t.Fatalf("new photo: %d %s", r.Status, r.Raw)
	}
	ev := e.outbox(t, kafka.EventTryOnRenderRequested)
	if len(ev) != 1 || ev[0]["person"].(map[string]any)["key"] != "apparule/test/captures/new.jpg" {
		t.Fatalf("request: %v", ev)
	}
	e.finish(t, ev[0])
	if rr, _ := e.renderOf(t, v).(map[string]any); rr["status"] != "ready" {
		t.Fatalf("the new picture: %v", rr)
	}
	// A session with no photo: a picture made from a photo has nothing to match.
	e.vaultSession(t, v, "")
	if got := e.renderOf(t, v); got != nil {
		t.Fatalf("a photo picture with no photo left: %v", got)
	}
}

func TestNotNowOnTheConsentFallsToTheBodyForALookAndToNothingForAPortrait(t *testing.T) {
	e := renderSetup(t)
	v := e.viewer
	e.vaultSession(t, v, "apparule/test/captures/f.jpg")
	e.call(t, v, "PUT", "/api/v1/me/try-on-consent", map[string]any{"try_on_photo_consent": false})
	if r := e.render(t, v, nil); r.Status != 202 || r.json(t)["person_kind"] != "body" {
		t.Fatalf("look, consent false: %d %s", r.Status, r.Raw)
	}
	if ev := e.outbox(t, kafka.EventTryOnRenderRequested); len(ev) != 1 || ev[0]["person"].(map[string]any)["kind"] != "body" {
		t.Fatalf("request: %v", ev)
	}
	if r := e.call(t, v, "POST", "/api/v1/me/measure/portrait", nil); r.Status != 409 || r.errCode(t) != "consent_required" {
		t.Fatalf("portrait, consent false: %d %s", r.Status, r.Raw)
	}
	if len(e.outbox(t, kafka.EventTryOnRenderRequested)) != 0 {
		t.Fatal("a refused portrait sent a request")
	}
}

func TestABodyRenderNeedsTheLookTheShopperChoseAndNeverDrawsADefaultPerson(t *testing.T) {
	e := renderSetup(t)
	v := e.viewer
	front := "apparule/test/captures/look-front.jpg"
	e.vaultSession(t, v, front)
	e.exec(t, `UPDATE customer SET body_skin_tone = NULL, body_hair = NULL, body_hair_colour = NULL WHERE id = $1`, v.SelfCustomerID)
	noPersonNext := func(what, next string) {
		t.Helper()
		r := e.render(t, v, nil)
		details, _ := r.json(t)["error"].(map[string]any)["details"].(map[string]any)
		if r.Status != 409 || r.errCode(t) != "no_person" || details["next"] != next {
			t.Fatalf("%s: %d %s", what, r.Status, r.Raw)
		}
		if n := e.scalar(t, `SELECT count(*) FROM try_on_render`); n != 0 || len(e.outbox(t, kafka.EventTryOnRenderRequested)) != 0 {
			t.Fatalf("%s left a row or a request: %d", what, n)
		}
	}
	// A photo that was not agreed to, and a look that was not chosen: nobody to draw.
	noPersonNext("not consented, no look", "choose_look")
	// Consent given but no photo in the session and no look: still nobody.
	e.call(t, v, "PUT", "/api/v1/me/try-on-consent", map[string]any{"try_on_photo_consent": true})
	e.vaultSession(t, v, "")
	e.exec(t, `UPDATE customer SET body_skin_tone = NULL WHERE id = $1`, v.SelfCustomerID)
	noPersonNext("consented, no photo, no look", "choose_look")
	// A hair style alone is not a chosen look: the skin tone is the choice.
	e.exec(t, `UPDATE customer SET body_hair = 'afro' WHERE id = $1`, v.SelfCustomerID)
	noPersonNext("a hair style but no skin tone", "choose_look")

	// With the look chosen the body path works, and the event carries the look beside the measures.
	e.chooseLook(t, v, "ebony", "afro")
	if r := e.render(t, v, nil); r.Status != 202 || r.json(t)["person_kind"] != "body" {
		t.Fatalf("chosen look: %d %s", r.Status, r.Raw)
	}
	first := e.outbox(t, kafka.EventTryOnRenderRequested)
	if len(first) != 1 {
		t.Fatalf("requests: %d", len(first))
	}
	look, _ := first[0]["look"].(map[string]any)
	if look["sex"] != "female" || look["hair"] != "afro" || look["hair_colour"] != "black" || look["skin_tone"] != "ebony" || first[0]["measures"] == nil || first[0]["wearer"] != "female" {
		t.Fatalf("event: %v", first[0])
	}
	// The vault profile's template is the look's sex, as GET /me/body resolves it.
	e.exec(t, `UPDATE customer SET measurement_template = 'men' WHERE id = $1`, v.SelfCustomerID)
	e.render(t, v, nil)
	if men := e.outbox(t, kafka.EventTryOnRenderRequested); len(men) != 1 || men[0]["look"].(map[string]any)["sex"] != "male" {
		t.Fatalf("men's profile: %v", men)
	}
	e.exec(t, `UPDATE customer SET measurement_template = 'women' WHERE id = $1`, v.SelfCustomerID)
	// The same look is the same picture; a changed look is a new one.
	if r := e.render(t, v, nil); r.Status != 202 || len(e.outbox(t, kafka.EventTryOnRenderRequested)) != 0 {
		t.Fatalf("same look asked again: %d", r.Status)
	}
	for _, change := range []string{`body_skin_tone = 'light'`, `body_hair = 'locs'`, `body_hair_colour = 'brown'`} {
		e.exec(t, `UPDATE customer SET `+change+` WHERE id = $1`, v.SelfCustomerID)
		if r := e.render(t, v, nil); r.Status != 202 || len(e.outbox(t, kafka.EventTryOnRenderRequested)) != 1 {
			t.Fatalf("%s: %d", change, r.Status)
		}
	}
	var hashes int
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(DISTINCT variant_hash) FROM try_on_render WHERE account_id = $1`, v.AccountID).Scan(&hashes)
	})
	if hashes != 5 {
		t.Fatalf("pictures: %d, want 5, one per look (ebony female, ebony male, light, locs, brown)", hashes)
	}
}

func TestALookPictureMadeFromTheBodyIsNotShownOnceTheLookChanged(t *testing.T) {
	e := renderSetup(t)
	v := e.viewer
	e.vaultSession(t, v, "apparule/test/captures/body-front.jpg")
	e.chooseLook(t, v, "deep", "afro")
	if r := e.render(t, v, nil); r.Status != 202 || r.json(t)["person_kind"] != "body" {
		t.Fatalf("body render: %d %s", r.Status, r.Raw)
	}
	key := e.finish(t, e.outbox(t, kafka.EventTryOnRenderRequested)[0])
	if rr, _ := e.renderOf(t, v).(map[string]any); rr["status"] != "ready" || rr["person_kind"] != "body" || rr["image_url"] != "https://signed.test/"+key {
		t.Fatalf("current look: %v", rr)
	}
	for _, change := range []string{`body_skin_tone = 'light'`, `body_hair = 'locs'`, `body_hair_colour = 'brown'`} {
		e.exec(t, `UPDATE customer SET `+change+` WHERE id = $1`, v.SelfCustomerID)
		if got := e.renderOf(t, v); got != nil {
			t.Fatalf("%s: the old look's picture is still shown: %v", change, got)
		}
		e.exec(t, `UPDATE customer SET body_skin_tone = 'deep', body_hair = 'afro', body_hair_colour = 'black' WHERE id = $1`, v.SelfCustomerID)
		if rr, _ := e.renderOf(t, v).(map[string]any); rr == nil || rr["status"] != "ready" {
			t.Fatalf("back to the look it was made for the picture is current again: %v", rr)
		}
	}
	// The sex of the profile is part of the look.
	e.exec(t, `UPDATE customer SET measurement_template = 'men' WHERE id = $1`, v.SelfCustomerID)
	if got := e.renderOf(t, v); got != nil {
		t.Fatalf("a picture of the other sex: %v", got)
	}
	e.exec(t, `UPDATE customer SET measurement_template = 'women' WHERE id = $1`, v.SelfCustomerID)
	// A photo that becomes usable supersedes the body picture: the person to show is now the photo.
	e.call(t, v, "PUT", "/api/v1/me/try-on-consent", map[string]any{"try_on_photo_consent": true})
	if got := e.renderOf(t, v); got != nil {
		t.Fatalf("a body picture once a photo is the person: %v", got)
	}
	// Asking makes the new one, and it shows when it lands.
	if r := e.render(t, v, nil); r.Status != 202 || r.json(t)["person_kind"] != "photo" {
		t.Fatalf("photo now: %d %s", r.Status, r.Raw)
	}
}

func TestTheBodyChoiceIsWhoTheTryOnPictureIsMadeOn(t *testing.T) {
	e := renderSetup(t)
	v := e.viewer
	e.vaultSession(t, v, "apparule/test/captures/choice-front.jpg")
	choose := func(choice string) {
		t.Helper()
		if r := e.call(t, v, "PATCH", "/api/v1/me", map[string]any{"body_choice": choice}); r.Status != 200 {
			t.Fatalf("choose %s: %d %s", choice, r.Status, r.Raw)
		}
	}
	sexOfRequest := func(choice string) any {
		t.Helper()
		choose(choice)
		if r := e.render(t, v, nil); r.Status != 202 || r.json(t)["person_kind"] != "body" {
			t.Fatalf("%s: %d %s", choice, r.Status, r.Raw)
		}
		events := e.outbox(t, kafka.EventTryOnRenderRequested)
		if len(events) != 1 {
			t.Fatalf("%s requests: %d", choice, len(events))
		}
		look, _ := events[0]["look"].(map[string]any)
		return look["sex"]
	}
	// The scan's own template is women; the account's choice is who the picture is made on.
	if got := sexOfRequest("men"); got != "male" {
		t.Fatalf("a man's body: %v", got)
	}
	if got := sexOfRequest("women"); got != "female" {
		t.Fatalf("a woman's body: %v", got)
	}
	if n := e.scalar(t, `SELECT count(DISTINCT variant_hash) FROM try_on_render WHERE account_id = $1`, v.AccountID); n != 2 {
		t.Fatalf("pictures: %d, want 2, one per body", n)
	}
	// The unisex body has no sex to draw the stand-in with: nobody to draw until a photo is agreed to.
	choose("neutral")
	if r := e.render(t, v, nil); r.Status != 409 || r.errCode(t) != "no_person" {
		t.Fatalf("unisex: %d %s", r.Status, r.Raw)
	}
}

// A 429 on a render names which limit it was and when it lifts, so the apps say the real reason.
func assertLimitDetails(t *testing.T, r srReply, reason string, limit, window int) {
	t.Helper()
	d, _ := r.json(t)["error"].(map[string]any)["details"].(map[string]any)
	if d["reason"] != reason || int(d["limit"].(float64)) != limit || int(d["window_seconds"].(float64)) != window {
		t.Fatalf("429 details = %v, want %s limit %d window %d", d, reason, limit, window)
	}
	at, err := time.Parse(time.RFC3339, d["reset_at"].(string))
	if err != nil || !at.After(time.Now()) || at.After(time.Now().Add(time.Duration(window)*time.Second+time.Minute)) {
		t.Fatalf("reset_at %v (%v) is not within the next %d s", d["reset_at"], err, window)
	}
}

// The photographed stand-in of a body (the tryon worker's standin-<digest>.png)
// is named by no row, so each delete of body, Try On or consent data removes
// every one of the caller's, and never another account's.
func TestEveryDeleteOfBodyTryOnOrConsentDataRemovesTheStandIns(t *testing.T) {
	e := renderSetup(t)
	e.vaultSession(t, e.viewer, "")
	mine := service.StandInPrefix(e.store, e.viewer.AccountID) + "0123456789abcdef.png"
	theirs := service.StandInPrefix(e.store, e.other.AccountID) + "fedcba9876543210.png"
	e.store.objects[theirs] = []byte("png")
	for name, del := range map[string]func() srReply{
		"withdrawing the photo consent": func() srReply {
			return e.call(t, e.viewer, "PUT", "/api/v1/me/try-on-consent", map[string]any{"try_on_photo_consent": false})
		},
		"deleting a Try On picture": func() srReply {
			return e.call(t, e.viewer, "DELETE", "/api/v1/posts/"+e.post+"/try-on/render", nil)
		},
		"deleting the measurement session": func() srReply {
			var id string
			e.system(t, func(ctx context.Context, tx pgx.Tx) error {
				return tx.QueryRow(ctx, `SELECT id::text FROM measurement_session WHERE customer_id = $1 LIMIT 1`, e.viewer.SelfCustomerID).Scan(&id)
			})
			return e.call(t, e.viewer, "DELETE", "/api/v1/sessions/"+id, nil)
		},
	} {
		e.store.objects[mine] = []byte("png")
		if r := del(); r.Status >= 300 {
			t.Fatalf("%s: %d %s", name, r.Status, r.Raw)
		}
		if _, ok := e.store.objects[mine]; ok {
			t.Fatalf("%s left the stand-in of the body", name)
		}
		if _, ok := e.store.objects[theirs]; !ok {
			t.Fatalf("%s deleted another account's stand-in", name)
		}
	}
}
