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
	"log/slog"
	"strings"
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
)

// Cache is nil-safe: a nil Cache never hits and never stores.
type Cache struct {
	client   *redis.Client
	prefix   string
	lastWarn atomic.Int64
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
		c.bump(ctx, c.key("cg"))
	}
}

// BumpViewer invalidates one signed-in viewer's entries.
func (c *Cache) BumpViewer(ctx context.Context, viewer string) {
	if c != nil && viewer != "" {
		c.bump(ctx, c.key("vg", viewer))
	}
}

// bump retries once: a bump that is lost leaves entries to the TTL, which the warning makes visible.
func (c *Cache) bump(ctx context.Context, key string) {
	ctx = context.WithoutCancel(ctx)
	var err error
	for range 2 {
		cctx, cancel := context.WithTimeout(ctx, opTimeout)
		_, err = c.client.Pipelined(cctx, func(p redis.Pipeliner) error {
			p.Incr(cctx, key)
			p.Expire(cctx, key, genTTL)
			return nil
		})
		cancel()
		if err == nil {
			return
		}
	}
	slog.WarnContext(ctx, "read cache not invalidated; entries expire on their TTL", "step", "readcache", "key", key[strings.LastIndex(key, ":")+1:], "error", err)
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
