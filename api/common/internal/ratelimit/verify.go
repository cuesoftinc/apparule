package ratelimit

import (
	"context"
	"fmt"
	"time"

	"github.com/redis/go-redis/v9"
)

// VerifyLimits bound email-code verify calls per Window. SourceMax is how many
// calls one source may have admitted that did not redeem a code: each is
// counted when it is admitted, a right code gives its count back, so a burst of
// parallel wrong guesses from one source is admitted at most SourceMax times,
// and a right code from any other source still redeems. GlobalMax counts every
// call, right or wrong, and is a high circuit breaker that sheds a flood before
// it reaches the database.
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

var refundVerifyScript = redis.NewScript(`
local source = tonumber(redis.call("GET", KEYS[1]) or "0")
if source > 0 then
	redis.call("DECR", KEYS[1])
end
return source
`)

func (s *redisSSOStore) verifyKeys(sourceHash string, now time.Time, window time.Duration) (source, global string) {
	w := fmt.Sprint(windowIndex(now, window))
	return s.key("verify", w, "source", sourceBucket(sourceHash)), s.key("verify", w, "global")
}

// AllowVerify admits one verify call unless its source already has SourceMax
// admitted calls that did not redeem a code this window or the service has taken
// GlobalMax calls, and counts an admitted call against both in the same step, so
// calls in flight together cannot slip past a limit. An unattributed source
// shares one bucket.
func (s *redisSSOStore) AllowVerify(ctx context.Context, sourceHash string, now time.Time, limits VerifyLimits) (bool, error) {
	if err := limits.validate(); err != nil {
		return false, err
	}
	source, global := s.verifyKeys(sourceHash, now, limits.Window)
	result, err := allowVerifyScript.Run(ctx, s.l.client, []string{source, global},
		limits.SourceMax, limits.GlobalMax, 2*limits.Window.Milliseconds()).Int()
	if err != nil {
		return false, fmt.Errorf("ratelimit: count verify call: %w", err)
	}
	return result == 1, nil
}

// RefundVerify gives back the source count of a call AllowVerify admitted at
// now, once the call turned out not to be a wrong code. The overall count stays.
func (s *redisSSOStore) RefundVerify(ctx context.Context, sourceHash string, now time.Time, limits VerifyLimits) error {
	if err := limits.validate(); err != nil {
		return err
	}
	source, _ := s.verifyKeys(sourceHash, now, limits.Window)
	if err := refundVerifyScript.Run(ctx, s.l.client, []string{source}).Err(); err != nil {
		return fmt.Errorf("ratelimit: refund verify call: %w", err)
	}
	return nil
}

// memoryVerify holds the counts of the current fixed window.
type memoryVerify struct {
	window int64
	source map[string]int
	global int
}

func (m *MemorySSOStore) verifyWindow(now time.Time, limits VerifyLimits) {
	if w := windowIndex(now, limits.Window); m.verify.source == nil || m.verify.window != w {
		m.verify = memoryVerify{window: w, source: map[string]int{}}
	}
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
	m.verifyWindow(now, limits)
	bucket := sourceBucket(sourceHash)
	if m.verify.source[bucket] >= limits.SourceMax || m.verify.global >= limits.GlobalMax {
		return false, nil
	}
	m.verify.source[bucket]++
	m.verify.global++
	return true, nil
}

// RefundVerify is the in-process counterpart of the Redis refund.
func (m *MemorySSOStore) RefundVerify(ctx context.Context, sourceHash string, now time.Time, limits VerifyLimits) error {
	if err := limits.validate(); err != nil {
		return err
	}
	if err := ctx.Err(); err != nil {
		return err
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.verify.source == nil || m.verify.window != windowIndex(now, limits.Window) {
		return nil
	}
	if bucket := sourceBucket(sourceHash); m.verify.source[bucket] > 0 {
		m.verify.source[bucket]--
	}
	return nil
}
