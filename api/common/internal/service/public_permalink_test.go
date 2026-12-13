package service_test

import (
	"context"
	"io"
	"net/http"
	"testing"
	"time"

	"github.com/alicebob/miniredis/v2"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// The share permalink /p/{id} reads the post and its comments without a
// session, for posts anyone may read and no others.

func (g *glue) postMedia(t *testing.T, post string) {
	t.Helper()
	g.exec(t, `INSERT INTO post_media (post_id, position, object_key, alt_text, width, height) VALUES ($1, 0, 'apparule/test/look.jpg', 'A look', 800, 1000)`, post)
}

func TestPermalinkIsReadableWithoutSigningIn(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	sam := g.person(t, "sam")
	rita := g.person(t, "rita")
	post := g.post(t, ada, "ankara dress", 2)
	g.postMedia(t, post)
	top := g.comment(t, sam, post, "does it come in my size?", nil)
	g.comment(t, ada, post, "yes, made to measure", top)
	if st, b := g.call(t, sam, "POST", "/posts/"+post+"/like", nil); st != 204 {
		t.Fatalf("like: %d %v", st, b)
	}
	if st, b := g.call(t, sam, "POST", "/posts/"+post+"/save", nil); st != 204 {
		t.Fatalf("save: %d %v", st, b)
	}
	if st, b := g.call(t, rita, "POST", "/comments/"+top+"/like", nil); st != 200 {
		t.Fatalf("comment like: %d %v", st, b)
	}

	// The signed-in reader sees their own state.
	if st, b := g.call(t, sam, "GET", "/posts/"+post, nil); st != 200 || b["liked"] != true || b["saved"] != true {
		t.Fatalf("signed in: %d %v", st, b)
	}

	st, b := g.call(t, nil, "GET", "/posts/"+post, nil)
	if st != 200 {
		t.Fatalf("anonymous post: %d %v", st, b)
	}
	if b["id"] != post || b["caption"] != "ankara dress" || b["kind"] != "image" {
		t.Fatalf("anonymous post body: %v", b)
	}
	if d := b["designer"].(map[string]any); d["username"] != ada.Username || d["display_name"] != "Ada" {
		t.Fatalf("designer header: %v", d)
	}
	if b["liked"] != false || b["saved"] != false || b["reposted"] != false {
		t.Fatalf("viewer fields leaked: liked=%v saved=%v reposted=%v", b["liked"], b["saved"], b["reposted"])
	}
	if b["like_count"] != float64(1) || b["comment_count"] != float64(2) {
		t.Fatalf("public counts: %v", b)
	}
	media, _ := b["media"].([]any)
	if len(media) != 1 || media[0].(map[string]any)["url"] == "" {
		t.Fatalf("media is signed for the reader: %v", b["media"])
	}

	st, c := g.call(t, nil, "GET", "/posts/"+post+"/comments", nil)
	if st != 200 {
		t.Fatalf("anonymous comments: %d %v", st, c)
	}
	items := glueItems(t, c)
	if len(items) != 2 || items[0]["body"] != "does it come in my size?" || items[1]["parent_id"] != top {
		t.Fatalf("comments: %v", items)
	}
	if items[0]["like_count"] != float64(1) {
		t.Fatalf("comment like count: %v", items[0])
	}
	for _, it := range items {
		if it["liked"] != false {
			t.Fatalf("comment liked leaked: %v", it)
		}
	}
}

func TestPermalinkAnswersAreNotCached(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	post := g.post(t, ada, "ankara dress", 2)
	for _, path := range []string{"/posts/" + post, "/posts/" + post + "/comments"} {
		req, _ := http.NewRequest("GET", g.srv.URL+"/api/v1"+path, nil)
		resp, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		_, _ = io.Copy(io.Discard, resp.Body)
		resp.Body.Close()
		if resp.StatusCode != 200 || resp.Header.Get("Cache-Control") != "no-store" {
			t.Fatalf("%s: %d cache-control %q", path, resp.StatusCode, resp.Header.Get("Cache-Control"))
		}
	}
}

func TestPermalinkOfAReelAnswersWithItsPlaybackAndNoViewerState(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	sam := g.person(t, "sam")
	post := g.post(t, ada, "runway walk", 2)
	g.reel(t, post, "ready")
	if st, b := g.call(t, sam, "POST", "/posts/"+post+"/like", nil); st != 204 {
		t.Fatalf("like: %d %v", st, b)
	}
	st, b := g.call(t, nil, "GET", "/posts/"+post, nil)
	if st != 200 || b["kind"] != "reel" || b["liked"] != false || b["saved"] != false || b["reposted"] != false {
		t.Fatalf("anonymous reel: %d %v", st, b)
	}
	if pb, _ := b["playback"].(map[string]any); pb["state"] != "ready" {
		t.Fatalf("playback: %v", b["playback"])
	}

	g.reel(t, post, "processing")
	if st, b := g.call(t, nil, "GET", "/posts/"+post, nil); st != 404 {
		t.Fatalf("a Reel that is not ready: %d %v", st, b)
	}
	if st, b := g.call(t, ada, "GET", "/posts/"+post, nil); st != 200 {
		t.Fatalf("its author still sees it: %d %v", st, b)
	}
}

func TestPermalinkRefusesWhatIsNotPublic(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	sam := g.person(t, "sam")
	for _, c := range []struct {
		name     string
		change   string // $1 is the post, or the author's account when onAuthor
		onAuthor bool
	}{
		{"hidden by moderation", `UPDATE post SET hidden_at = now() WHERE id = $1`, false},
		{"deleted", `DELETE FROM post WHERE id = $1`, false},
		{"private account", `UPDATE account SET is_private = true WHERE id = $1`, true},
		{"suspended author", `UPDATE account SET suspended_at = now() WHERE id = $1`, true},
		{"author deleting the account", `UPDATE account SET deletion_state = 'deletion_pending' WHERE id = $1`, true},
		{"not ready", `UPDATE post SET kind = 'reel', duration_ms = 9000, playback_state = 'processing' WHERE id = $1`, false},
	} {
		post := g.post(t, ada, "ankara dress "+c.name, 2)
		g.comment(t, sam, post, "lovely", nil)
		target := post
		if c.onAuthor {
			target = ada.AccountID
		}
		g.exec(t, c.change, target)
		for _, path := range []string{"/posts/" + post, "/posts/" + post + "/comments"} {
			st, b := g.call(t, nil, "GET", path, nil)
			if st != 404 || glueErrCode(b) != "not_found" {
				t.Errorf("%s, anonymous %s: %d %v", c.name, path, st, b)
			}
		}
		g.exec(t, `UPDATE account SET is_private = false, suspended_at = NULL, deletion_state = 'active' WHERE id = $1`, ada.AccountID)
	}

	for _, id := range []string{"00000000-0000-4000-8000-000000000001", "not-a-uuid", "1"} {
		for _, path := range []string{"/posts/" + id, "/posts/" + id + "/comments"} {
			if st, b := g.call(t, nil, "GET", path, nil); st != 404 || glueErrCode(b) != "not_found" {
				t.Errorf("unknown id, anonymous %s: %d %v", path, st, b)
			}
		}
	}
}

func TestPermalinkOfAPrivateAccountIsStillReadableToSignedInReaders(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	sam := g.person(t, "sam")
	post := g.post(t, ada, "ankara dress", 2)
	g.exec(t, `UPDATE account SET is_private = true WHERE id = $1`, ada.AccountID)
	if st, b := g.call(t, nil, "GET", "/posts/"+post, nil); st != 404 {
		t.Fatalf("anonymous: %d %v", st, b)
	}
	for _, who := range []*service.Principal{ada, sam} {
		if st, b := g.call(t, who, "GET", "/posts/"+post, nil); st != 200 {
			t.Fatalf("signed in %s: %d %v", who.Username, st, b)
		}
	}
}

func TestAnonymousReadsStopAtThePublicPages(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	post := g.post(t, ada, "ankara dress", 2)
	top := g.comment(t, ada, post, "first", nil)
	for _, c := range []struct{ method, path string }{
		{"POST", "/posts/" + post + "/like"},
		{"DELETE", "/posts/" + post + "/like"},
		{"POST", "/posts/" + post + "/save"},
		{"POST", "/posts/" + post + "/comments"},
		{"POST", "/posts/" + post + "/share"},
		{"POST", "/posts/" + post + "/repost"},
		{"POST", "/posts/" + post + "/requests"},
		{"DELETE", "/posts/" + post},
		{"POST", "/comments/" + top + "/like"},
		{"GET", "/posts/" + post + "/views"},
		{"GET", "/feed"},
		{"GET", "/explore"},
		{"GET", "/profiles/" + ada.Username + "/followers"},
		{"GET", "/profiles/" + ada.Username + "/following"},
		{"GET", "/profiles/" + ada.Username + "/reels"},
		{"GET", "/me"},
	} {
		if st, b := g.call(t, nil, c.method, c.path, nil); st != 401 {
			t.Errorf("%s %s anonymously: %d %v", c.method, c.path, st, b)
		}
	}
	// A bad token on a public read is refused, not read as anonymous.
	req, _ := http.NewRequest("GET", g.srv.URL+"/api/v1/posts/"+post, nil)
	req.Header.Set("Authorization", "Bearer not-a-token")
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	resp.Body.Close()
	if resp.StatusCode != 401 {
		t.Fatalf("a bad token: %d", resp.StatusCode)
	}
}

func TestAnonymousTransactionIsReadOnlyAndSeesNoPrivateRows(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	post := g.post(t, ada, "ankara dress", 2)
	g.exec(t, `INSERT INTO device_token (token, account_id, platform) VALUES ('tok-1', $1, 'ios')`, ada.AccountID)
	if n := g.count(t, `SELECT count(*) FROM device_token`); n != 1 {
		t.Fatalf("the system sees the token: %d", n)
	}
	err := g.db.AsAnonymous(context.Background(), func(tx pgx.Tx) error {
		var n int
		if err := tx.QueryRow(context.Background(), `SELECT count(*) FROM device_token`).Scan(&n); err != nil || n != 0 {
			t.Errorf("an anonymous reader sees %d private rows (err %v)", n, err)
		}
		if err := tx.QueryRow(context.Background(), `SELECT count(*) FROM post WHERE id = $1`, post).Scan(&n); err != nil || n != 1 {
			t.Errorf("the public post table is readable: %d (err %v)", n, err)
		}
		_, err := tx.Exec(context.Background(), `UPDATE post SET caption = 'changed' WHERE id = $1`, post)
		return err
	})
	if err == nil {
		t.Fatal("an anonymous transaction wrote")
	}
	if c := g.count(t, `SELECT count(*) FROM post WHERE caption = 'changed'`); c != 0 {
		t.Fatalf("the write landed: %d", c)
	}
}

func TestPermalinkReadsAreLimitedPerCallerAddress(t *testing.T) {
	g := glueSetup(t)
	mr := miniredis.RunT(t)
	g.s.Limiter = ratelimit.New(config.Redis{Host: mr.Host(), Port: mr.Port()})
	const secret = "0123456789abcdef0123456789abcdef"
	g.s.Config.Auth.ClientAddressSecret = secret
	g.s.Config.Limits.PublicReadsPerMin = 3
	ada := g.maker(t, "ada")
	post := g.post(t, ada, "ankara dress", 2)

	get := func(path, ip string, signedIn bool) (int, string) {
		req, _ := http.NewRequest("GET", g.srv.URL+"/api/v1"+path, nil)
		req.Header.Set(handler.ClientAddressHeader, handler.SignClientAddress(secret, ip, time.Now()))
		if signedIn {
			tok, err := g.s.IssueSession(context.Background(), ada.AccountID)
			if err != nil {
				t.Fatal(err)
			}
			req.Header.Set("Authorization", "Bearer "+tok)
		}
		resp, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		defer resp.Body.Close()
		_, _ = io.Copy(io.Discard, resp.Body)
		return resp.StatusCode, resp.Header.Get("Retry-After")
	}

	for i := 0; i < 3; i++ {
		if st, _ := get("/posts/"+post, "203.0.113.7", false); st != 200 {
			t.Fatalf("read %d: %d", i, st)
		}
	}
	if st, wait := get("/posts/"+post, "203.0.113.7", false); st != 429 || wait == "" {
		t.Fatalf("past the limit: %d retry-after %q", st, wait)
	}
	if st, _ := get("/posts/"+post+"/comments", "203.0.113.7", false); st != 429 {
		t.Fatalf("the comments share the allowance: %d", st)
	}
	if st, _ := get("/posts/"+post, "203.0.113.8", false); st != 200 {
		t.Fatalf("another address has its own allowance: %d", st)
	}
	if st, _ := get("/posts/"+post, "203.0.113.7", true); st != 200 {
		t.Fatalf("a signed-in reader is not held to the anonymous limit: %d", st)
	}
}

func TestPermalinkHidesCommentsByPrivateOrLeavingAccounts(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	sam := g.person(t, "sam")
	pia := g.person(t, "pia")
	lee := g.person(t, "lee")
	post := g.post(t, ada, "ankara dress", 2)
	g.postMedia(t, post)
	open := g.comment(t, sam, post, "lovely", nil)
	g.comment(t, pia, post, "private voice", nil)
	g.comment(t, pia, post, "private reply", &open)
	top := g.comment(t, lee, post, "leaving soon", nil)
	g.comment(t, sam, post, "reply under a leaving author", &top)
	g.exec(t, `UPDATE account SET is_private = true WHERE id = $1`, pia.AccountID)
	g.exec(t, `UPDATE account SET deletion_state = 'deletion_pending' WHERE id = $1`, lee.AccountID)

	st, c := g.call(t, nil, "GET", "/posts/"+post+"/comments", nil)
	if st != 200 {
		t.Fatalf("anonymous comments: %d %v", st, c)
	}
	items := glueItems(t, c)
	if len(items) != 1 || items[0]["body"] != "lovely" {
		t.Fatalf("anonymous reader saw comments it may not: %v", items)
	}
	if st, c := g.call(t, sam, "GET", "/posts/"+post+"/comments", nil); st != 200 || len(glueItems(t, c)) < 3 {
		t.Fatalf("signed-in reader lost comments: %d %v", st, c)
	}
}
