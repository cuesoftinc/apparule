package ratelimit

import (
	"context"
	"fmt"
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

// MemoryProofGuard is the single-instance guard used when Redis is not configured.
type MemoryProofGuard struct {
	mu   sync.Mutex
	once map[string]time.Time
	hits map[string]*memoryHit
	max  int
	now  func() time.Time
}

type memoryHit struct {
	n   int
	end time.Time
}

// maxMemoryHits bounds the counters the in-process guard keeps.
const maxMemoryHits = 10000

func NewMemoryProofGuard() *MemoryProofGuard {
	return &MemoryProofGuard{once: map[string]time.Time{}, hits: map[string]*memoryHit{}, max: maxMemoryHits, now: time.Now}
}

func (m *MemoryProofGuard) ClaimOnce(ctx context.Context, key string, ttl time.Duration) (bool, error) {
	if err := ctx.Err(); err != nil {
		return false, err
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	now := m.now()
	for k, exp := range m.once {
		if now.After(exp) {
			delete(m.once, k)
		}
	}
	if _, seen := m.once[key]; seen {
		return false, nil
	}
	m.once[key] = now.Add(ttl)
	return true, nil
}

func (m *MemoryProofGuard) Hit(ctx context.Context, key string, max int, window time.Duration) (bool, error) {
	if err := ctx.Err(); err != nil {
		return false, err
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	now := m.now()
	slot := fmt.Sprintf("%s:%d", key, now.UnixMilli()/window.Milliseconds())
	h, ok := m.hits[slot]
	if !ok {
		if len(m.hits) >= m.max {
			for k, v := range m.hits {
				if now.After(v.end) {
					delete(m.hits, k)
				}
			}
		}
		if len(m.hits) >= m.max {
			// Full of live counters: refuse a new key, never forget another's.
			return false, nil
		}
		h = &memoryHit{end: time.UnixMilli((now.UnixMilli()/window.Milliseconds() + 1) * window.Milliseconds())}
		m.hits[slot] = h
	}
	h.n++
	return h.n <= max, nil
}
