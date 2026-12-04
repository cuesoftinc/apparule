package ratelimit

import (
	"context"
	"fmt"
	"time"

	"github.com/redis/go-redis/v9"
)

// VerifyLimits bound email-code verify calls per Window. SourceMax is how many
// wrong codes one source may send: a source that has sent that many is refused
// until the window ends, and a right code from any other source still
// redeems. GlobalMax counts every call, right or wrong, and is a high circuit
// breaker that sheds a flood before it reaches the database.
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
redis.call("INCR", KEYS[2])
redis.call("PEXPIRE", KEYS[2], ARGV[3])
return 1
`)

func (s *redisSSOStore) verifyKeys(sourceHash string, now time.Time, window time.Duration) (wrong, global string) {
	w := fmt.Sprint(windowIndex(now, window))
	return s.key("verify", w, "wrong", sourceBucket(sourceHash)), s.key("verify", w, "global")
}

// AllowVerify admits one verify call unless its source has sent SourceMax wrong
// codes this window or the service has taken GlobalMax calls; an admitted call
// counts toward the overall figure. An unattributed source shares one bucket.
func (s *redisSSOStore) AllowVerify(ctx context.Context, sourceHash string, now time.Time, limits VerifyLimits) (bool, error) {
	if err := limits.validate(); err != nil {
		return false, err
	}
	wrong, global := s.verifyKeys(sourceHash, now, limits.Window)
	result, err := allowVerifyScript.Run(ctx, s.l.client, []string{wrong, global},
		limits.SourceMax, limits.GlobalMax, 2*limits.Window.Milliseconds()).Int()
	if err != nil {
		return false, fmt.Errorf("ratelimit: count verify call: %w", err)
	}
	return result == 1, nil
}

// RecordVerifyFailure counts one wrong code against its source.
func (s *redisSSOStore) RecordVerifyFailure(ctx context.Context, sourceHash string, now time.Time, limits VerifyLimits) error {
	if err := limits.validate(); err != nil {
		return err
	}
	wrong, _ := s.verifyKeys(sourceHash, now, limits.Window)
	pipe := s.l.client.TxPipeline()
	pipe.Incr(ctx, wrong)
	pipe.PExpire(ctx, wrong, 2*limits.Window)
	if _, err := pipe.Exec(ctx); err != nil {
		return fmt.Errorf("ratelimit: count wrong verify: %w", err)
	}
	return nil
}

// memoryVerify holds the counts of the current fixed window.
type memoryVerify struct {
	window int64
	wrong  map[string]int
	global int
}

func (m *MemorySSOStore) verifyWindow(now time.Time, limits VerifyLimits) {
	if w := windowIndex(now, limits.Window); m.verify.wrong == nil || m.verify.window != w {
		m.verify = memoryVerify{window: w, wrong: map[string]int{}}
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
	if m.verify.wrong[sourceBucket(sourceHash)] >= limits.SourceMax || m.verify.global >= limits.GlobalMax {
		return false, nil
	}
	m.verify.global++
	return true, nil
}

// RecordVerifyFailure is the in-process counterpart of the Redis count.
func (m *MemorySSOStore) RecordVerifyFailure(ctx context.Context, sourceHash string, now time.Time, limits VerifyLimits) error {
	if err := limits.validate(); err != nil {
		return err
	}
	if err := ctx.Err(); err != nil {
		return err
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	m.verifyWindow(now, limits)
	m.verify.wrong[sourceBucket(sourceHash)]++
	return nil
}
