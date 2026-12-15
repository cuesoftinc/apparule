package service_test

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/alicebob/miniredis/v2"
	"github.com/redis/go-redis/v9"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/middleware"
	"github.com/cuesoftinc/apparule/api/common/internal/readcache"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/router"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// cached is the glue harness behind the Valkey read cache (N280): the real router, the real session
// middleware, and a Valkey stand-in.
type cached struct {
	*glue
	mr *miniredis.Miniredis
}

func cacheSetup(t *testing.T) *cached {
	t.Helper()
	e := signinSetup(t)
	mr := miniredis.RunT(t)
	e.s.ReadCache = readcache.New(redis.NewClient(&redis.Options{Addr: mr.Addr()}), "test")
	repository.SetAuthHook(e.s.ReadCache.BumpAuth) // as app.New does
	t.Cleanup(func() { repository.SetAuthHook(nil) })
	h := router.New(&handler.Handlers{S: e.s}, nil, middleware.Authenticate(e.s.Config, e.s), nil,
		func(context.Context) error { return nil }, &handler.Jobs{}, nil)
	srv := httptest.NewServer(h)
	t.Cleanup(srv.Close)
	return &cached{glue: &glue{signinEnv: e, srv: srv, tokens: map[string]string{}}, mr: mr}
}

// read is GET path as who (nil: not signed in): the status, the body and whether the cache answered it.
func (c *cached) read(t *testing.T, who *service.Principal, path string) (int, map[string]any, string) {
	t.Helper()
	req, _ := http.NewRequest("GET", c.srv.URL+"/api/v1"+path, nil)
	if who != nil {
		tok, err := c.s.IssueSession(context.Background(), who.AccountID)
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
	var out map[string]any
	_ = json.NewDecoder(resp.Body).Decode(&out)
	return resp.StatusCode, out, resp.Header.Get("X-Read-Cache")
}

func (c *cached) want(t *testing.T, who *service.Principal, path string, status int, state string) map[string]any {
	t.Helper()
	st, body, got := c.read(t, who, path)
	if st != status || got != state {
		t.Fatalf("GET %s: %d cache=%q, want %d cache=%q: %v", path, st, got, status, state, body)
	}
	return body
}

func (c *cached) write(t *testing.T, who *service.Principal, method, path string, body any) {
	t.Helper()
	if st, b := c.call(t, who, method, path, body); st >= 300 {
		t.Fatalf("%s %s: %d %v", method, path, st, b)
	}
}

// A second read of the same page is answered by the cache, for the post, the profile, its looks, Explore and the
// feed; a reader who is not signed in has a key of their own.
func TestReadCacheAnswersARepeatedRead(t *testing.T) {
	c := cacheSetup(t)
	ada, sam := c.maker(t, "ada"), c.person(t, "sam")
	post := c.post(t, ada, "ankara dress", 2)
	c.postMedia(t, post)
	c.follow(t, sam, ada)
	for _, path := range []string{"/posts/" + post, "/profiles/" + ada.Username, "/profiles/" + ada.Username + "/posts", "/explore", "/feed"} {
		for _, who := range []*service.Principal{sam, nil} {
			if who == nil && (path == "/explore" || path == "/feed") {
				continue
			}
			c.want(t, who, path, 200, "miss")
			c.want(t, who, path, 200, "hit")
		}
	}
}

// Nothing viewer-specific is shared: Sam's like shows on Sam's read at once, never on a stranger's or an
// anonymous one, and a cached anonymous answer carries no viewer state.
func TestReadCacheNeverSharesViewerState(t *testing.T) {
	c := cacheSetup(t)
	ada, sam, rita := c.maker(t, "ada"), c.person(t, "sam"), c.person(t, "rita")
	post := c.post(t, ada, "ankara dress", 2)
	c.postMedia(t, post)

	c.want(t, nil, "/posts/"+post, 200, "miss")
	c.want(t, sam, "/posts/"+post, 200, "miss")
	c.want(t, rita, "/posts/"+post, 200, "miss")
	c.write(t, sam, "POST", "/posts/"+post+"/like", nil)

	if b := c.want(t, sam, "/posts/"+post, 200, "miss"); b["liked"] != true {
		t.Fatalf("Sam does not see their own like: %v", b)
	}
	if b := c.want(t, rita, "/posts/"+post, 200, "hit"); b["liked"] != false {
		t.Fatalf("Sam's like leaked to Rita: %v", b)
	}
	if b := c.want(t, nil, "/posts/"+post, 200, "hit"); b["liked"] != false || b["saved"] != false {
		t.Fatalf("viewer state in the anonymous answer: %v", b)
	}
}

// Content that must stop being shown is gone on the very next read, for every reader, from every cached read.
func TestReadCacheDropsWhatMustDisappear(t *testing.T) {
	t.Run("a deleted post", func(t *testing.T) {
		c := cacheSetup(t)
		ada, sam := c.maker(t, "ada"), c.person(t, "sam")
		post := c.post(t, ada, "ankara dress", 2)
		c.postMedia(t, post)
		for _, who := range []*service.Principal{sam, nil} {
			c.want(t, who, "/posts/"+post, 200, "miss")
			c.want(t, who, "/posts/"+post, 200, "hit")
			c.want(t, who, "/profiles/"+ada.Username+"/posts", 200, "miss")
		}
		c.write(t, ada, "DELETE", "/posts/"+post, nil)
		for _, who := range []*service.Principal{sam, nil} {
			c.want(t, who, "/posts/"+post, 404, "miss")
			if b := c.want(t, who, "/profiles/"+ada.Username+"/posts", 200, "miss"); len(glueItems(t, b)) != 0 {
				t.Fatalf("the deleted post is still on the profile: %v", b)
			}
		}
	})

	t.Run("a block, either way round", func(t *testing.T) {
		c := cacheSetup(t)
		ada, sam := c.maker(t, "ada"), c.maker(t, "sam")
		adaPost, samPost := c.post(t, ada, "ada look", 3), c.post(t, sam, "sam look", 2)
		c.postMedia(t, adaPost)
		c.postMedia(t, samPost)
		reads := func(state string, status int) {
			c.want(t, sam, "/posts/"+adaPost, status, state)
			c.want(t, sam, "/profiles/"+ada.Username, status, state)
			c.want(t, ada, "/posts/"+samPost, status, state)
			c.want(t, ada, "/profiles/"+sam.Username, status, state)
		}
		reads("miss", 200)
		reads("hit", 200)
		c.write(t, ada, "POST", "/blocks/"+sam.AccountID, nil)
		reads("miss", 404)
		c.write(t, ada, "DELETE", "/blocks/"+sam.AccountID, nil)
		reads("miss", 200)
	})

	t.Run("an account on its way out", func(t *testing.T) {
		c := cacheSetup(t)
		ada, sam := c.maker(t, "ada"), c.person(t, "sam")
		post := c.post(t, ada, "ankara dress", 2)
		c.postMedia(t, post)
		c.want(t, nil, "/profiles/"+ada.Username, 200, "miss")
		c.want(t, nil, "/profiles/"+ada.Username, 200, "hit")
		c.want(t, nil, "/posts/"+post, 200, "miss")
		c.want(t, nil, "/posts/"+post, 200, "hit")
		c.write(t, ada, "POST", "/me/deletion", map[string]any{})
		c.want(t, nil, "/profiles/"+ada.Username, 404, "miss")
		c.want(t, nil, "/posts/"+post, 404, "miss")
		_ = sam
	})

	t.Run("a post a moderation decision hides, after a consumer ran", func(t *testing.T) {
		c := cacheSetup(t)
		ada := c.maker(t, "ada")
		post := c.post(t, ada, "ankara dress", 2)
		c.postMedia(t, post)
		c.want(t, nil, "/posts/"+post, 200, "miss")
		c.want(t, nil, "/posts/"+post, 200, "hit")
		// What a consumer or a job does: it writes the row, then drops the cache (app.Consumers, app.Jobs).
		c.exec(t, `UPDATE post SET hidden_at = now() WHERE id = $1`, post)
		c.s.ReadCache.BumpContent(context.Background())
		c.want(t, nil, "/posts/"+post, 404, "miss")
	})
}

// A profile edit, a follow and an unfollow show on the next read; a new look shows in the feed.
func TestReadCacheDropsOnProfileFollowAndPostWrites(t *testing.T) {
	c := cacheSetup(t)
	ada, sam := c.maker(t, "ada"), c.person(t, "sam")
	c.post(t, ada, "first look", 5)

	c.want(t, sam, "/profiles/"+ada.Username, 200, "miss")
	c.want(t, sam, "/profiles/"+ada.Username, 200, "hit")
	c.write(t, ada, "PATCH", "/me", map[string]any{"bio": "made in Lagos"})
	if b := c.want(t, sam, "/profiles/"+ada.Username, 200, "miss"); b["designer"].(map[string]any)["bio"] != "made in Lagos" {
		t.Fatalf("bio edit not shown: %v", b)
	}

	c.write(t, sam, "POST", "/follows/"+ada.Username, nil)
	if b := c.want(t, sam, "/profiles/"+ada.Username, 200, "miss"); b["viewer_follows"] != true {
		t.Fatalf("follow not shown: %v", b)
	}
	c.write(t, sam, "DELETE", "/follows/"+ada.Username, nil)
	if b := c.want(t, sam, "/profiles/"+ada.Username, 200, "miss"); b["viewer_follows"] != false {
		t.Fatalf("unfollow not shown: %v", b)
	}

	c.write(t, sam, "POST", "/follows/"+ada.Username, nil)
	c.want(t, sam, "/feed?tab=following", 200, "miss")
	c.want(t, sam, "/feed?tab=following", 200, "hit")
	c.want(t, sam, "/profiles/"+ada.Username+"/posts", 200, "miss")
	c.want(t, sam, "/profiles/"+ada.Username+"/posts", 200, "hit")
	c.write(t, ada, "PATCH", "/posts/"+glueIDs(glueItems(t, c.want(t, sam, "/profiles/"+ada.Username+"/posts", 200, "hit")))[0], map[string]any{"caption": "first look, edited"})
	if b := c.want(t, sam, "/profiles/"+ada.Username+"/posts", 200, "miss"); glueItems(t, b)[0]["caption"] != "first look, edited" {
		t.Fatalf("post edit not shown: %v", b)
	}
	c.want(t, sam, "/feed?tab=following", 200, "miss")
}

// Valkey failing must not fail a read: it is answered from the database.
func TestReadCacheFailsOpen(t *testing.T) {
	c := cacheSetup(t)
	ada, sam := c.maker(t, "ada"), c.person(t, "sam")
	post := c.post(t, ada, "ankara dress", 2)
	c.postMedia(t, post)
	c.mr.Close()
	for _, path := range []string{"/posts/" + post, "/profiles/" + ada.Username, "/feed", "/explore"} {
		c.want(t, sam, path, 200, "bypass")
	}
	c.want(t, nil, "/posts/"+post, 200, "bypass")
	c.write(t, ada, "PATCH", "/me", map[string]any{"bio": "still writes"})
}
