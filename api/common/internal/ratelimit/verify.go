package ratelimit

import (
	"context"
	"fmt"
	"time"

	"github.com/redis/go-redis/v9"
)

// VerifyLimits bound email-code verify calls per Window: SourceMax for one
// source and GlobalMax overall, whatever the calls' outcome. Every call counts,
// so a flood is refused before it reaches the database.
type VerifyLimits struct {
	Window    time.Duration
	SourceMax int
	GlobalMax int
}

func (l VerifyLimits) validate() error {
	if l.Window <= 0 || l.SourceMax <= 0 || l.GlobalMax <= 0 {
		return fmt.Errorf("ratelimit: invalid verify limits")
	}
	return nil
}

// windowIndex numbers the fixed window now falls in.
func windowIndex(now time.Time, window time.Duration) int64 {
	return now.UnixMilli() / window.Milliseconds()
}

var allowVerifyScript = redis.NewScript(`
local source = tonumber(redis.call("GET", KEYS[1]) or "0")
local global = tonumber(redis.call("GET", KEYS[2]) or "0")
if source >= tonumber(ARGV[1]) or global >= tonumber(ARGV[2]) then
	return 0
end
redis.call("INCR", KEYS[1])
redis.call("PEXPIRE", KEYS[1], ARGV[3])
redis.call("INCR", KEYS[2])
redis.call("PEXPIRE", KEYS[2], ARGV[3])
return 1
`)

// AllowVerify counts one verify call against its source and the whole service.
// An unattributed source shares one constant bucket.
func (s *redisSSOStore) AllowVerify(ctx context.Context, sourceHash string, now time.Time, limits VerifyLimits) (bool, error) {
	if err := limits.validate(); err != nil {
		return false, err
	}
	w := windowIndex(now, limits.Window)
	keys := []string{
		s.key("verify", fmt.Sprint(w), "source", sourceBucket(sourceHash)),
		s.key("verify", fmt.Sprint(w), "global"),
	}
	result, err := allowVerifyScript.Run(ctx, s.l.client, keys,
		limits.SourceMax, limits.GlobalMax, 2*limits.Window.Milliseconds()).Int()
	if err != nil {
		return false, fmt.Errorf("ratelimit: count verify call: %w", err)
	}
	return result == 1, nil
}

// memoryVerify holds the counts of the current fixed window.
type memoryVerify struct {
	window int64
	source map[string]int
	global int
}

// AllowVerify is the in-process counterpart of the Redis count.
func (m *MemorySSOStore) AllowVerify(ctx context.Context, sourceHash string, now time.Time, limits VerifyLimits) (bool, error) {
	if err := limits.validate(); err != nil {
		return false, err
	}
	if err := ctx.Err(); err != nil {
		return false, err
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	if w := windowIndex(now, limits.Window); m.verify.source == nil || m.verify.window != w {
		m.verify = memoryVerify{window: w, source: map[string]int{}}
	}
	source := sourceBucket(sourceHash)
	if m.verify.source[source] >= limits.SourceMax || m.verify.global >= limits.GlobalMax {
		return false, nil
	}
	m.verify.source[source]++
	m.verify.global++
	return true, nil
}
