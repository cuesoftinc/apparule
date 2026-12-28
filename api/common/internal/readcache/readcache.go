// Package readcache is the Valkey read cache for the hot reads: the feed, the
// explore grid, profiles and post detail (N280). It reuses the one client the
// rate limiter opened, so it adds no connection pool.
//
// An entry is cache-aside: read, and on a miss the caller reads the database
// and puts the answer back for a short TTL. Every entry carries two
// generations, read in the same round trip as the entry:
//
//   - the content generation, bumped by every write that can change what any
//     reader sees (posts, profiles, follows, blocks, moderation, consent,
//     account deletion, the jobs and consumers that apply them);
//   - the viewer generation, bumped by the viewer's own like, save and
//     not-interested, so the viewer sees their own change at once.
//
// An entry whose generations differ from the current ones is a miss, so a
// write invalidates every key it could touch without a scan or a delete by
// pattern. A reader who is not signed in shares one key per request; a signed-in
// reader always has a key of their own, so nothing viewer-specific is shared.
//
// It fails open: when Valkey errors, the read goes to the database and one
// warning is logged (at most one every few seconds).
package readcache

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"log/slog"
	"maps"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/redis/go-redis/v9"
)

const (
	// opTimeout bounds each Valkey call: a slow cache never costs more than a database read.
	opTimeout = 300 * time.Millisecond
	// genTTL is how long a generation key lives after its last bump. Entries live at most maxTTL, far less,
	// so a generation that expired (and reads as 0 again) can never match an entry made before it.
	genTTL = time.Hour
	// MaxTTL is the longest an entry may live.
	MaxTTL = 2 * time.Minute
	// MaxBody is the largest body that is cached.
	MaxBody = 512 << 10
	// warnEvery spaces the fail-open warnings.
	warnEvery = 10 * time.Second
	// settleMost bounds the owed generations raised in one round trip.
	settleMost = 200
)

var errStillOwed = errors.New("more drops are owed")

// Cache is nil-safe: a nil Cache never hits and never stores.
type Cache struct {
	client   *redis.Client
	prefix   string
	lastWarn atomic.Int64

	// owed are the generations whose raise got no answer. This server raises them before it reads the cache again, so
	// it does not bring back a page or a session its own write had dropped; another server may until the entry's TTL.
	mu     sync.Mutex
	owed   map[string]uint64
	owedN  atomic.Int64
	raises uint64
}

// New is nil where there is no Valkey client (REDIS_HOST unset).
func New(client *redis.Client, prefix string) *Cache {
	if client == nil {
		return nil
	}
	return &Cache{client: client, prefix: prefix}
}

func (c *Cache) key(parts ...string) string {
	k := "rc1:" + strings.Join(parts, ":")
	if c.prefix == "" {
		return k
	}
	return c.prefix + ":" + k
}

func (c *Cache) warn(ctx context.Context, op string, err error) {
	now := time.Now().UnixNano()
	last := c.lastWarn.Load()
	if now-last < int64(warnEvery) || !c.lastWarn.CompareAndSwap(last, now) {
		return
	}
	slog.WarnContext(ctx, "read cache unavailable; reading the database", "step", "readcache", "op", op, "error", err)
}

// Lookup is what Get found, and what Put needs to store the answer.
type Lookup struct {
	// Body is the cached answer when Hit.
	Body []byte
	Hit  bool

	key    string
	cg, vg string
	usable bool
}

// Usable reports whether Put will store: false when Valkey errored or is off.
func (l Lookup) Usable() bool { return l.usable }

// Get reads the entry for (kind, viewer, params) with the current generations.
// viewer is the signed-in account id, or "" for a reader who is not signed in.
func (c *Cache) Get(ctx context.Context, kind, viewer, params string) Lookup {
	if c == nil {
		return Lookup{}
	}
	sum := sha256.Sum256([]byte(params))
	who := viewer
	if who == "" {
		who = "anon"
	}
	l := Lookup{key: c.key(kind, who, hex.EncodeToString(sum[:12]))}
	keys := []string{l.key, c.key("cg")}
	if viewer != "" {
		keys = append(keys, c.key("vg", viewer))
	}
	ctx, cancel := context.WithTimeout(ctx, opTimeout)
	defer cancel()
	if err := c.settleOwed(ctx); err != nil {
		c.warn(ctx, "raise", err)
		note(ctx, "bypass")
		return Lookup{}
	}
	got, err := c.client.MGet(ctx, keys...).Result()
	if err != nil || len(got) != len(keys) {
		if err == nil {
			err = context.DeadlineExceeded
		}
		c.warn(ctx, "get", err)
		note(ctx, "bypass")
		return Lookup{}
	}
	l.usable = true
	l.cg, l.vg = gen(got[1]), "0"
	if viewer != "" {
		l.vg = gen(got[2])
	}
	if raw, ok := got[0].(string); ok {
		if cg, rest, ok := strings.Cut(raw, "|"); ok {
			if vg, body, ok := strings.Cut(rest, "|"); ok && cg == l.cg && vg == l.vg {
				l.Hit, l.Body = true, []byte(body)
				note(ctx, "hit")
				return l
			}
		}
	}
	note(ctx, "miss")
	return l
}

func gen(v any) string {
	if s, ok := v.(string); ok && s != "" {
		return s
	}
	return "0"
}

// Put stores body under the generations Get read, so a write between the two
// leaves an entry that no longer matches. ttl is capped at MaxTTL.
func (c *Cache) Put(ctx context.Context, l Lookup, ttl time.Duration, body []byte) {
	if c == nil || !l.usable || len(body) > MaxBody {
		return
	}
	if ttl <= 0 || ttl > MaxTTL {
		ttl = MaxTTL
	}
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), opTimeout)
	defer cancel()
	val := make([]byte, 0, len(l.cg)+len(l.vg)+2+len(body))
	val = append(append(append(append(append(val, l.cg...), '|'), l.vg...), '|'), body...)
	if err := c.client.Set(ctx, l.key, val, ttl).Err(); err != nil {
		c.warn(ctx, "put", err)
	}
}

// BumpContent invalidates every entry: call it after a write that can change what any reader sees.
func (c *Cache) BumpContent(ctx context.Context) {
	if c != nil {
		c.bump(ctx, "page", c.key("cg"))
	}
}

// BumpViewer invalidates one signed-in viewer's entries.
func (c *Cache) BumpViewer(ctx context.Context, viewer string) {
	if c != nil && viewer != "" {
		c.bump(ctx, "viewer", c.key("vg", viewer))
	}
}

// raise moves generations on, so what was stored under the old ones is no longer read.
func (c *Cache) raise(ctx context.Context, keys ...string) error {
	_, err := c.client.Pipelined(ctx, func(p redis.Pipeliner) error {
		for _, key := range keys {
			p.Incr(ctx, key)
			p.Expire(ctx, key, genTTL)
		}
		return nil
	})
	return err
}

func (c *Cache) owe(key string) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.owed == nil {
		c.owed = map[string]uint64{}
	}
	c.raises++
	c.owed[key] = c.raises
	c.owedN.Store(int64(len(c.owed)))
}

// settleOwed raises what is owed; one owed again meanwhile stays owed.
func (c *Cache) settleOwed(ctx context.Context) error {
	if c.owedN.Load() == 0 {
		return nil
	}
	owed := map[string]uint64{}
	c.mu.Lock()
	for key, n := range c.owed {
		if owed[key] = n; len(owed) == settleMost {
			break
		}
	}
	c.mu.Unlock()
	if len(owed) == 0 {
		return nil
	}
	if err := c.raise(ctx, slices.Collect(maps.Keys(owed))...); err != nil {
		return err
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	for key, n := range owed {
		if c.owed[key] == n {
			delete(c.owed, key)
		}
	}
	c.owedN.Store(int64(len(c.owed)))
	if len(c.owed) > 0 {
		return errStillOwed
	}
	return nil
}

// bump retries once: a bump that is lost leaves entries to the TTL, which the warning makes visible.
func (c *Cache) bump(ctx context.Context, kind, key string) {
	ctx = context.WithoutCancel(ctx)
	var err error
	for range 2 {
		cctx, cancel := context.WithTimeout(ctx, opTimeout)
		err = c.raise(cctx, key)
		cancel()
		if err == nil {
			return
		}
	}
	c.owe(key)
	slog.WarnContext(ctx, "read cache not invalidated yet; this server reads the database until it is", "step", "readcache", "kind", kind, "error", err)
}

// ── Per-request note: whether the read hit, for the response header and the request line ──

type noteKey struct{}

// Note is the outcome of the request's cache reads.
type Note struct{ state atomic.Value }

// WithNote makes ctx carry a Note that Get fills in.
func WithNote(ctx context.Context) (context.Context, *Note) {
	n := &Note{}
	return context.WithValue(ctx, noteKey{}, n), n
}

func note(ctx context.Context, state string) {
	if n, ok := ctx.Value(noteKey{}).(*Note); ok {
		n.state.Store(state)
	}
}

// State is "hit", "miss", "bypass" (Valkey errored) or "" (no cache read happened).
func (n *Note) State() string {
	if n == nil {
		return ""
	}
	s, _ := n.state.Load().(string)
	return s
}
