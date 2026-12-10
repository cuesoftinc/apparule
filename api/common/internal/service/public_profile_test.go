package service_test

import (
	"context"
	"io"
	"net/http"
	"testing"
	"time"

	"github.com/alicebob/miniredis/v2"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
)

// A profile and its looks read without a session, for accounts anyone may
// read and no others, with no viewer state; a signed-in reader is unchanged.

func TestProfileIsReadableWithoutSigningIn(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	sam := g.person(t, "sam")
	first := g.post(t, ada, "ankara dress", 3)
	g.postMedia(t, first)
	second := g.post(t, ada, "aso oke cape", 2)
	g.postMedia(t, second)
	g.follow(t, sam, ada)
	for _, path := range []string{"/posts/" + first + "/like", "/posts/" + first + "/save"} {
		if st, b := g.call(t, sam, "POST", path, nil); st != 204 {
			t.Fatalf("%s: %d %v", path, st, b)
		}
	}

	// The signed-in reader sees their own state.
	if st, b := g.call(t, sam, "GET", "/profiles/"+ada.Username, nil); st != 200 || b["viewer_follows"] != true {
		t.Fatalf("signed in profile: %d %v", st, b)
	}
	st, mine := g.call(t, sam, "GET", "/profiles/"+ada.Username+"/posts", nil)
	if items := glueItems(t, mine); st != 200 || len(items) != 2 || items[1]["liked"] != true || items[1]["saved"] != true {
		t.Fatalf("signed in looks: %d %v", st, mine)
	}

	st, b := g.call(t, nil, "GET", "/profiles/"+ada.Username, nil)
	if st != 200 || b["kind"] != "designer" || b["viewer_is_self"] != false {
		t.Fatalf("anonymous profile: %d %v", st, b)
	}
	if _, has := b["viewer_follows"]; has {
		t.Fatalf("follow state leaked: %v", b)
	}
	d := b["designer"].(map[string]any)
	if d["display_name"] != "Ada" || d["followers_count"] != float64(1) || d["posts_count"] != float64(2) {
		t.Fatalf("designer header: %v", d)
	}
	if pa, _ := d["payout_account"].(map[string]any); pa["account_last4"] != nil || pa["bank_name"] != nil || pa["provider_ref"] != nil {
		t.Fatalf("payout details are not public: %v", pa)
	}

	st, c := g.call(t, nil, "GET", "/profiles/"+ada.Username+"/posts", nil)
	items := glueItems(t, c)
	if st != 200 || len(items) != 2 || items[0]["id"] != second || items[1]["id"] != first {
		t.Fatalf("anonymous looks: %d %v", st, c)
	}
	for _, it := range items {
		if it["liked"] != false || it["saved"] != false {
			t.Fatalf("viewer state leaked: %v", it)
		}
		if media, _ := it["media"].([]any); len(media) != 1 || media[0].(map[string]any)["url"] == "" {
			t.Fatalf("media is signed for the reader: %v", it["media"])
		}
	}
	if items[1]["like_count"] != float64(1) || items[1]["save_count"] != float64(1) {
		t.Fatalf("public counts: %v", items[1])
	}
}

func TestProfileOfARegularAccountIsReadableWithoutSigningIn(t *testing.T) {
	g := glueSetup(t)
	sam := g.person(t, "sam")
	st, b := g.call(t, nil, "GET", "/profiles/"+sam.Username, nil)
	if st != 200 || b["kind"] != "user" {
		t.Fatalf("anonymous regular profile: %d %v", st, b)
	}
	if a := b["account"].(map[string]any); a["username"] != sam.Username || a["location"] != nil {
		t.Fatalf("account header: %v", a)
	}
	st, c := g.call(t, nil, "GET", "/profiles/"+sam.Username+"/posts", nil)
	if items := glueItems(t, c); st != 200 || len(items) != 0 {
		t.Fatalf("a regular account has no looks: %d %v", st, c)
	}
}

func TestProfileAnswersAreNotCached(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	for _, path := range []string{"/profiles/" + ada.Username, "/profiles/" + ada.Username + "/posts"} {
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

func TestProfileRefusesWhatIsNotPublic(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	sam := g.person(t, "sam")
	g.post(t, ada, "ankara dress", 2)
	for _, c := range []struct{ name, change string }{
		{"private account", `UPDATE account SET is_private = true WHERE id = $1`},
		{"suspended account", `UPDATE account SET suspended_at = now() WHERE id = $1`},
		{"account being deleted", `UPDATE account SET deletion_state = 'deletion_pending' WHERE id = $1`},
	} {
		for _, who := range []string{ada.Username, sam.Username} {
			target := ada.AccountID
			if who == sam.Username {
				target = sam.AccountID
			}
			g.exec(t, c.change, target)
			for _, path := range []string{"/profiles/" + who, "/profiles/" + who + "/posts"} {
				if st, b := g.call(t, nil, "GET", path, nil); st != 404 || glueErrCode(b) != "not_found" {
					t.Errorf("%s, anonymous %s: %d %v", c.name, path, st, b)
				}
			}
			g.exec(t, `UPDATE account SET is_private = false, suspended_at = NULL, deletion_state = 'active' WHERE id = $1`, target)
		}
	}
	for _, name := range []string{"nobody.here", "not a name"} {
		for _, path := range []string{"/profiles/" + name, "/profiles/" + name + "/posts"} {
			if st, b := g.call(t, nil, "GET", path, nil); st != 404 || glueErrCode(b) != "not_found" {
				t.Errorf("unknown name, anonymous %s: %d %v", path, st, b)
			}
		}
	}
}

func TestProfileLooksLeaveOutWhatIsNotPublic(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	shown := g.post(t, ada, "ankara dress", 5)
	hiddenByStaff := g.post(t, ada, "hidden by moderation", 4)
	reel := g.post(t, ada, "a reel", 3)
	g.exec(t, `UPDATE post SET hidden_at = now() WHERE id = $1`, hiddenByStaff)
	g.reel(t, reel, "ready")
	st, c := g.call(t, nil, "GET", "/profiles/"+ada.Username+"/posts", nil)
	items := glueItems(t, c)
	if st != 200 || len(items) != 1 || items[0]["id"] != shown {
		t.Fatalf("anonymous looks: %d %v", st, c)
	}
}

func TestProfileOfAPrivateAccountIsStillReadableToSignedInReaders(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	sam := g.person(t, "sam")
	g.post(t, ada, "ankara dress", 2)
	g.exec(t, `UPDATE account SET is_private = true WHERE id = $1`, ada.AccountID)
	for _, path := range []string{"/profiles/" + ada.Username, "/profiles/" + ada.Username + "/posts"} {
		if st, b := g.call(t, nil, "GET", path, nil); st != 404 {
			t.Fatalf("anonymous %s: %d %v", path, st, b)
		}
		for _, who := range []string{"ada", "sam"} {
			p := ada
			if who == "sam" {
				p = sam
			}
			if st, b := g.call(t, p, "GET", path, nil); st != 200 {
				t.Fatalf("signed in %s %s: %d %v", who, path, st, b)
			}
		}
	}
}

func TestBlocksStillApplyToASignedInReaderOfAProfile(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	sam := g.person(t, "sam")
	g.post(t, ada, "ankara dress", 2)
	if st, b := g.call(t, sam, "POST", "/blocks/"+ada.Username, nil); st != 204 {
		t.Fatalf("block: %d %v", st, b)
	}
	for _, path := range []string{"/profiles/" + ada.Username, "/profiles/" + ada.Username + "/posts"} {
		if st, b := g.call(t, sam, "GET", path, nil); st != 404 || glueErrCode(b) != "not_found" {
			t.Errorf("the blocker reads %s: %d %v", path, st, b)
		}
		if st, b := g.call(t, ada, "GET", path, nil); st != 200 {
			t.Errorf("the blocked reads their own %s: %d %v", path, st, b)
		}
		if st, b := g.call(t, nil, "GET", path, nil); st != 200 {
			t.Errorf("a reader who is not signed in reads %s: %d %v", path, st, b)
		}
	}
}

func TestProfileReadsAreLimitedPerCallerAddress(t *testing.T) {
	g := glueSetup(t)
	mr := miniredis.RunT(t)
	g.s.Limiter = ratelimit.New(config.Redis{Host: mr.Host(), Port: mr.Port()})
	const secret = "0123456789abcdef0123456789abcdef"
	g.s.Config.Auth.ClientAddressSecret = secret
	g.s.Config.Limits.PublicReadsPerMin = 2
	ada := g.maker(t, "ada")
	g.post(t, ada, "ankara dress", 2)

	get := func(path, ip string, signedIn bool) int {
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
		return resp.StatusCode
	}
	profile, looks := "/profiles/"+ada.Username, "/profiles/"+ada.Username+"/posts"
	if st := get(profile, "203.0.113.7", false); st != 200 {
		t.Fatalf("first read: %d", st)
	}
	if st := get(looks, "203.0.113.7", false); st != 200 {
		t.Fatalf("second read: %d", st)
	}
	if st := get(profile, "203.0.113.7", false); st != 429 {
		t.Fatalf("past the limit: %d", st)
	}
	if st := get(looks, "203.0.113.7", false); st != 429 {
		t.Fatalf("the looks share the allowance: %d", st)
	}
	if st := get(profile, "203.0.113.8", false); st != 200 {
		t.Fatalf("another address has its own allowance: %d", st)
	}
	if st := get(profile, "203.0.113.7", true); st != 200 {
		t.Fatalf("a signed-in reader is not held to the anonymous limit: %d", st)
	}
}
