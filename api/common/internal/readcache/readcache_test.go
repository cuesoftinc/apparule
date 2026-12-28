package readcache

import (
	"bytes"
	"context"
	"log/slog"
	"strings"
	"testing"
	"time"

	"github.com/alicebob/miniredis/v2"
	"github.com/redis/go-redis/v9"
)

func cacheOn(t *testing.T) (*Cache, *miniredis.Miniredis) {
	t.Helper()
	mr := miniredis.RunT(t)
	return New(redis.NewClient(&redis.Options{Addr: mr.Addr()}), "t"), mr
}

func TestMissThenHit(t *testing.T) {
	c, _ := cacheOn(t)
	ctx := context.Background()
	l := c.Get(ctx, "post", "", "p1")
	if l.Hit || !l.Usable() {
		t.Fatalf("first read: %+v", l)
	}
	c.Put(ctx, l, time.Minute, []byte(`{"a":1}`))
	if l = c.Get(ctx, "post", "", "p1"); !l.Hit || string(l.Body) != `{"a":1}` {
		t.Fatalf("second read: %+v", l)
	}
	if c.Get(ctx, "post", "", "p2").Hit {
		t.Fatal("another page hit")
	}
}

func TestViewersAndTheAnonymousReaderShareNothing(t *testing.T) {
	c, _ := cacheOn(t)
	ctx := context.Background()
	for who, body := range map[string]string{"": "anon", "ada": "ada's", "bola": "bola's"} {
		c.Put(ctx, c.Get(ctx, "post", who, "p"), time.Minute, []byte(body))
	}
	for who, body := range map[string]string{"": "anon", "ada": "ada's", "bola": "bola's"} {
		if l := c.Get(ctx, "post", who, "p"); !l.Hit || string(l.Body) != body {
			t.Fatalf("%q read %q", who, l.Body)
		}
	}
}

func TestBumpsDropEntries(t *testing.T) {
	c, _ := cacheOn(t)
	ctx := context.Background()
	for _, who := range []string{"", "ada", "bola"} {
		c.Put(ctx, c.Get(ctx, "post", who, "p"), time.Minute, []byte("x"))
	}
	c.BumpViewer(ctx, "ada")
	if c.Get(ctx, "post", "ada", "p").Hit || !c.Get(ctx, "post", "bola", "p").Hit || !c.Get(ctx, "post", "", "p").Hit {
		t.Fatal("a viewer bump must drop only that viewer")
	}
	c.BumpContent(ctx)
	for _, who := range []string{"", "ada", "bola"} {
		if c.Get(ctx, "post", who, "p").Hit {
			t.Fatalf("%q still hit after a content bump", who)
		}
	}
}

// A load that began before a write must not store an answer that outlives it.
func TestAnswerReadBeforeAWriteIsNotServedAfterIt(t *testing.T) {
	c, _ := cacheOn(t)
	ctx := context.Background()
	l := c.Get(ctx, "post", "", "p")
	c.BumpContent(ctx) // the write lands while the database is being read
	c.Put(ctx, l, time.Minute, []byte("stale"))
	if c.Get(ctx, "post", "", "p").Hit {
		t.Fatal("served an answer from before the write")
	}
}

func TestEntriesExpireOnTheirTTL(t *testing.T) {
	c, mr := cacheOn(t)
	ctx := context.Background()
	c.Put(ctx, c.Get(ctx, "post", "", "p"), 30*time.Second, []byte("x"))
	mr.FastForward(31 * time.Second)
	if c.Get(ctx, "post", "", "p").Hit {
		t.Fatal("hit after the TTL")
	}
}

func TestFailsOpen(t *testing.T) {
	c, mr := cacheOn(t)
	ctx, note := WithNote(context.Background())
	mr.Close()
	l := c.Get(ctx, "post", "ada", "p")
	if l.Hit || l.Usable() || note.State() != "bypass" {
		t.Fatalf("lookup on a dead Valkey: %+v, %q", l, note.State())
	}
	c.Put(ctx, l, time.Minute, []byte("x")) // no panic, no store
	c.BumpContent(ctx)
	c.BumpViewer(ctx, "ada")
}

func TestANilCacheIsAPassThrough(t *testing.T) {
	var c *Cache
	ctx := context.Background()
	if l := c.Get(ctx, "post", "", "p"); l.Hit || l.Usable() {
		t.Fatal("nil cache hit")
	}
	c.Put(ctx, Lookup{}, time.Minute, nil)
	c.BumpContent(ctx)
	c.BumpViewer(ctx, "ada")
	if New(nil, "p") != nil {
		t.Fatal("no client must give no cache")
	}
}

func TestTTLIsCappedAndBigBodiesAreNotKept(t *testing.T) {
	c, mr := cacheOn(t)
	ctx := context.Background()
	c.Put(ctx, c.Get(ctx, "post", "", "p"), time.Hour, []byte("x"))
	if ttl := mr.TTL(c.Get(ctx, "post", "", "p").key); ttl > MaxTTL {
		t.Fatalf("ttl %v", ttl)
	}
	l := c.Get(ctx, "post", "", "big")
	c.Put(ctx, l, time.Minute, make([]byte, MaxBody+1))
	if c.Get(ctx, "post", "", "big").Hit {
		t.Fatal("kept a body over the cap")
	}
}

func TestADropThatGotNoAnswerIsMadeBeforeTheCacheIsReadAgain(t *testing.T) {
	c, mr := cacheOn(t)
	ctx := context.Background()
	c.Put(ctx, c.Get(ctx, "post", "", "p"), time.Minute, []byte("old"))
	c.PutSession(ctx, c.GetSession(ctx, "ada", "t", 1), []byte("signed in"))
	if !c.Get(ctx, "post", "", "p").Hit || !c.GetSession(ctx, "ada", "t", 1).Hit {
		t.Fatal("nothing was stored")
	}
	mr.SetError("LOADING the cache is not answering")
	var logs bytes.Buffer
	old := slog.Default()
	slog.SetDefault(slog.New(slog.NewJSONHandler(&logs, nil)))
	t.Cleanup(func() { slog.SetDefault(old) })
	c.BumpContent(ctx)
	c.BumpAuth(ctx, "ada")
	if out := logs.String(); !strings.Contains(out, `"kind":"session"`) || strings.Contains(out, "ada") {
		t.Fatalf("the warning must name the kind and never the account: %s", out)
	}
	if l := c.GetSession(ctx, "ada", "t", 1); l.Hit || l.Usable() {
		t.Fatalf("while the drop is owed: %+v", l)
	}
	mr.SetError("")
	if c.GetSession(ctx, "ada", "t", 1).Hit {
		t.Fatal("a session dropped during the outage was served after it")
	}
	if c.Get(ctx, "post", "", "p").Hit {
		t.Fatal("a page dropped during the outage was served after it")
	}
	if c.owedN.Load() != 0 || !c.Get(ctx, "post", "", "p").Usable() {
		t.Fatal("the cache is not used again")
	}
}
