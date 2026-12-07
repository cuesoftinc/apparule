package ratelimit

import (
	"container/heap"
	"context"
	"fmt"
	"log/slog"
	"sync"
	"time"

	"github.com/redis/go-redis/v9"
)

// ProofGuard remembers which proofs were spent and meters the checks a source
// asks for. Like the SSO store it fails closed: a call it cannot record is
// refused by the caller.
type ProofGuard interface {
	// ClaimOnce reports whether key was unseen, and remembers it for ttl.
	ClaimOnce(ctx context.Context, key string, ttl time.Duration) (bool, error)
	// Hit counts one use of key in the window that holds now and reports
	// whether it is still within max.
	Hit(ctx context.Context, key string, max int, window time.Duration) (bool, error)
}

// NewProofGuard is Redis-backed when a limiter exists, in-process otherwise.
func NewProofGuard(l *Limiter) ProofGuard {
	if l == nil {
		return NewMemoryProofGuard()
	}
	return &redisProofGuard{l: l}
}

type redisProofGuard struct{ l *Limiter }

func (g *redisProofGuard) key(kind, k string) string {
	out := "auth:proof:" + kind + ":" + k
	if g.l.prefix == "" {
		return out
	}
	return g.l.prefix + ":" + out
}

func (g *redisProofGuard) ClaimOnce(ctx context.Context, key string, ttl time.Duration) (bool, error) {
	ok, err := g.l.client.SetNX(ctx, g.key("once", key), 1, ttl).Result()
	if err != nil {
		return false, fmt.Errorf("ratelimit: claim proof: %w", err)
	}
	return ok, nil
}

var hitScript = redis.NewScript(`
local n = redis.call("INCR", KEYS[1])
if n == 1 then redis.call("PEXPIRE", KEYS[1], ARGV[1]) end
return n
`)

func (g *redisProofGuard) Hit(ctx context.Context, key string, max int, window time.Duration) (bool, error) {
	slot := time.Now().UnixMilli() / window.Milliseconds()
	n, err := hitScript.Run(ctx, g.l.client, []string{g.key("hit", fmt.Sprintf("%s:%d", key, slot))}, window.Milliseconds()).Int()
	if err != nil {
		return false, fmt.Errorf("ratelimit: count proof check: %w", err)
	}
	return n <= max, nil
}

// MemoryProofGuard is the single-instance guard used when Redis is not
// configured. It keeps at most max live entries in each table and holds them in
// a heap ordered by expiry, so dropping what has expired costs nothing per
// request beyond the entries that expired. A table full of live entries admits
// a new key uncounted, with a warning at most once a minute, and never forgets
// an entry it holds: the proof check itself still gates every request, and a
// flood must not reset a target's count or lock a new caller out.
type MemoryProofGuard struct {
	mu   sync.Mutex
	once expiring
	hits expiring
	max  int
	now  func() time.Time
	log  *slog.Logger

	lastWarn  time.Time
	uncounted int
}

// maxMemoryHits bounds the entries each table of the in-process guard keeps.
const maxMemoryHits = 10000

// fullWarnEvery spaces the warning a full table logs.
const fullWarnEvery = time.Minute

func NewMemoryProofGuard() *MemoryProofGuard {
	return &MemoryProofGuard{once: newExpiring(), hits: newExpiring(), max: maxMemoryHits, now: time.Now}
}

func (m *MemoryProofGuard) ClaimOnce(ctx context.Context, key string, ttl time.Duration) (bool, error) {
	if err := ctx.Err(); err != nil {
		return false, err
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	now := m.now()
	m.once.drop(now)
	if _, seen := m.once.byKey[key]; seen {
		return false, nil
	}
	if m.once.len() >= m.max {
		m.admitUncounted(ctx, "once", now)
		return true, nil
	}
	m.once.add(key, now.Add(ttl))
	return true, nil
}

func (m *MemoryProofGuard) Hit(ctx context.Context, key string, max int, window time.Duration) (bool, error) {
	if err := ctx.Err(); err != nil {
		return false, err
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	now := m.now()
	m.hits.drop(now)
	slot := fmt.Sprintf("%s:%d", key, now.UnixMilli()/window.Milliseconds())
	e, ok := m.hits.byKey[slot]
	if !ok {
		if m.hits.len() >= m.max {
			m.admitUncounted(ctx, "hit", now)
			return true, nil
		}
		e = m.hits.add(slot, time.UnixMilli((now.UnixMilli()/window.Milliseconds()+1)*window.Milliseconds()))
	}
	e.n++
	return e.n <= max, nil
}

// admitUncounted notes that a full table let a new key through uncounted.
func (m *MemoryProofGuard) admitUncounted(ctx context.Context, table string, now time.Time) {
	m.uncounted++
	if !m.lastWarn.IsZero() && now.Sub(m.lastWarn) < fullWarnEvery {
		return
	}
	log := m.log
	if log == nil {
		log = slog.Default()
	}
	log.WarnContext(ctx, "proof guard full: admitting new keys uncounted",
		"event", "proof_guard.full", "table", table, "limit", m.max, "uncounted", m.uncounted)
	m.lastWarn, m.uncounted = now, 0
}

// expiring is a table of entries that each expire at a fixed time, with the
// earliest expiry at the top of a heap.
type expiring struct {
	byKey map[string]*entry
	order entryHeap
}

type entry struct {
	key string
	n   int
	end time.Time
}

func newExpiring() expiring { return expiring{byKey: map[string]*entry{}} }

func (t *expiring) len() int { return len(t.byKey) }

func (t *expiring) add(key string, end time.Time) *entry {
	e := &entry{key: key, end: end}
	t.byKey[key] = e
	heap.Push(&t.order, e)
	return e
}

// drop removes every entry that has expired at now.
func (t *expiring) drop(now time.Time) {
	for len(t.order) > 0 && now.After(t.order[0].end) {
		delete(t.byKey, heap.Pop(&t.order).(*entry).key)
	}
}

type entryHeap []*entry

func (h entryHeap) Len() int           { return len(h) }
func (h entryHeap) Less(i, j int) bool { return h[i].end.Before(h[j].end) }
func (h entryHeap) Swap(i, j int)      { h[i], h[j] = h[j], h[i] }
func (h *entryHeap) Push(x any)        { *h = append(*h, x.(*entry)) }
func (h *entryHeap) Pop() any {
	old := *h
	e := old[len(old)-1]
	old[len(old)-1] = nil
	*h = old[:len(old)-1]
	return e
}
