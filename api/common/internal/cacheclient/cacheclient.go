// Package cacheclient opens the one kind of Valkey client common uses. A call that gets no answer gives up inside
// CallLimit, retries included. When calls fail, one separate check with its own time decides whether the cache is down:
// a slow answer is still an answer. While it is down calls fail at once, so a page that can do without the cache does
// not wait for it and a caller that needs it refuses quickly.
package cacheclient

import (
	"context"
	"crypto/tls"
	"errors"
	"io"
	"log/slog"
	"net"
	"strings"
	"sync"
	"syscall"
	"time"

	"github.com/redis/go-redis/v9"
	"github.com/redis/go-redis/v9/maintnotifications"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
)

const (
	// CallLimit is the longest one call or pipeline may take, its dials and retries included.
	CallLimit = 5 * time.Second
	// ioTimeout bounds one dial, read or write. A dial that lost its first packet is answered after 1 s.
	ioTimeout = 2 * time.Second
	// downFor without one answer to the check marks the cache down.
	downFor = 2 * time.Second
	// checkEvery spaces the pings of that check, and probeEvery those sent while the cache is down.
	checkEvery = 200 * time.Millisecond
	probeEvery = 2 * time.Second
	// logEvery spaces the cache_unavailable lines of one server.
	logEvery = time.Minute
)

// ErrDown is what a call gets while the cache is marked down: it was not sent.
var ErrDown = errors.New("cache is down")

// New opens a client. Every client of one address shares what is known about its health.
func New(cfg config.Redis) *redis.Client {
	addr := net.JoinHostPort(cfg.Host, cfg.Port)
	opts := &redis.Options{
		Addr: addr, Username: cfg.Username, Password: cfg.Password, DB: cfg.DB,
		DialTimeout: ioTimeout, ReadTimeout: ioTimeout, WriteTimeout: ioTimeout, PoolTimeout: ioTimeout,
		DialerRetries: 2, MaxRetries: 1,
		// Without it a caller's own deadline does not end a read that is waiting.
		ContextTimeoutEnabled: true,
		// Aiven Valkey refuses CLIENT MAINT_NOTIFICATIONS.
		MaintNotificationsConfig: &maintnotifications.Config{Mode: maintnotifications.ModeDisabled},
	}
	if cfg.TLS {
		opts.TLSConfig = &tls.Config{MinVersion: tls.VersionTLS12}
	}
	client := redis.NewClient(opts)
	h, _ := healths.LoadOrStore(addr, &health{})
	client.AddHook(hook{h: h.(*health), ping: func(ctx context.Context) error { return client.Ping(ctx).Err() }})
	return client
}

// The client's own logger prints addresses; what it would say is in the errors its calls return.
func init() { redis.SetLogger(quiet{}) }

type quiet struct{}

func (quiet) Printf(context.Context, string, ...interface{}) {}

var healths sync.Map // address -> *health

// health is what this server knows of one cache.
type health struct {
	mu        sync.Mutex
	checking  bool
	downSince time.Time // zero while up
	nextProbe time.Time
	lastLog   time.Time
	announced bool
}

type ping func(context.Context) error

// admit says whether a call may be sent. While down, one call every probeEvery first asks the cache, and waits for that
// answer only as long as it has time itself.
func (h *health) admit(ctx context.Context, ask ping) bool {
	h.mu.Lock()
	if h.downSince.IsZero() {
		h.mu.Unlock()
		return true
	}
	if h.checking || time.Now().Before(h.nextProbe) {
		h.mu.Unlock()
		return false
	}
	h.checking = true
	h.mu.Unlock()
	up := make(chan bool, 1)
	go func() {
		err := h.ask(ctx, ask, ioTimeout)
		h.settle(ctx, err)
		up <- err == nil
	}()
	select {
	case ok := <-up:
		return ok
	case <-ctx.Done():
		return false
	}
}

// failed starts the check after a call got no answer.
func (h *health) failed(ctx context.Context, ask ping) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.checking || !h.downSince.IsZero() {
		return
	}
	h.checking = true
	go func() {
		until := time.Now().Add(downFor)
		for {
			err := h.ask(ctx, ask, max(time.Until(until), checkEvery))
			if err == nil || !time.Now().Before(until) {
				h.settle(ctx, err)
				return
			}
			time.Sleep(checkEvery)
		}
	}()
}

// ask pings outside the limits and the counting of the calls it speaks for.
func (h *health) ask(ctx context.Context, ask ping, limit time.Duration) error {
	ctx, cancel := context.WithTimeout(context.WithValue(context.WithoutCancel(ctx), admitted{}, true), limit)
	defer cancel()
	return ask(ctx)
}

// settle takes the answer of a check.
func (h *health) settle(ctx context.Context, err error) {
	h.mu.Lock()
	defer h.mu.Unlock()
	h.checking = false
	now := time.Now()
	reason := reasonOf(err)
	if reason == "" {
		if h.announced {
			slog.InfoContext(ctx, "cache_available", "event", "cache_available", "downSeconds", int(now.Sub(h.downSince).Seconds()))
		}
		h.downSince, h.announced = time.Time{}, false
		return
	}
	if h.downSince.IsZero() {
		h.downSince = now
	}
	h.nextProbe = now.Add(probeEvery)
	if h.lastLog.IsZero() || now.Sub(h.lastLog) >= logEvery {
		h.lastLog, h.announced = now, true
		slog.ErrorContext(ctx, "cache_unavailable", "event", "cache_unavailable", "reason", reason)
	}
}

// reasonOf is why the cache gave no answer, from a fixed list; "" when it answered, even with a refusal of the command.
func reasonOf(err error) string {
	var refusal redis.Error
	var ne net.Error
	switch {
	case err == nil:
		return ""
	case errors.As(err, &refusal):
		word, _, _ := strings.Cut(refusal.Error(), " ")
		switch word {
		case "WRONGPASS", "NOAUTH":
			return "login_refused"
		case "LOADING", "MASTERDOWN":
			return "not_ready"
		}
		return ""
	case errors.Is(err, syscall.ECONNREFUSED):
		return "refused"
	case errors.Is(err, redis.ErrPoolTimeout), errors.Is(err, redis.ErrPoolExhausted):
		return "pool_timeout"
	case errors.Is(err, context.DeadlineExceeded), errors.As(err, &ne) && ne.Timeout():
		return "timeout"
	case errors.Is(err, io.EOF), errors.Is(err, io.ErrUnexpectedEOF), errors.Is(err, net.ErrClosed), errors.Is(err, syscall.ECONNRESET), errors.Is(err, syscall.EPIPE):
		return "connection_lost"
	case errors.As(err, &ne):
		return "unreachable"
	}
	return "other"
}

// noAnswer is a failed call in our own words: the client's text can name an address or a key.
type noAnswer struct {
	reason string
	err    error
}

func (e *noAnswer) Error() string { return "cache gave no answer: " + e.reason }
func (e *noAnswer) Unwrap() error { return e.err }

type admitted struct{}

type hook struct {
	h    *health
	ping ping
}

func (k hook) call(ctx context.Context, send func(context.Context) error) error {
	// A new connection's handshake and the check run inside what admitted them.
	if ctx.Value(admitted{}) != nil {
		return send(ctx)
	}
	if !k.h.admit(ctx, k.ping) {
		return ErrDown
	}
	limited, cancel := context.WithTimeout(context.WithValue(ctx, admitted{}, true), CallLimit)
	defer cancel()
	err := send(limited)
	reason := reasonOf(err)
	if reason == "" {
		return err
	}
	if !errors.Is(ctx.Err(), context.Canceled) { // a caller that left says nothing about the cache
		k.h.failed(ctx, k.ping)
	}
	return &noAnswer{reason: reason, err: err}
}

func ours(err error) bool {
	var n *noAnswer
	return errors.Is(err, ErrDown) || errors.As(err, &n)
}

func (hook) DialHook(next redis.DialHook) redis.DialHook { return next }

func (k hook) ProcessHook(next redis.ProcessHook) redis.ProcessHook {
	return func(ctx context.Context, cmd redis.Cmder) error {
		err := k.call(ctx, func(ctx context.Context) error { return next(ctx, cmd) })
		if ours(err) {
			cmd.SetErr(err)
		}
		return err
	}
}

func (k hook) ProcessPipelineHook(next redis.ProcessPipelineHook) redis.ProcessPipelineHook {
	return func(ctx context.Context, cmds []redis.Cmder) error {
		err := k.call(ctx, func(ctx context.Context) error { return next(ctx, cmds) })
		if ours(err) {
			for _, c := range cmds {
				if c.Err() != nil || errors.Is(err, ErrDown) {
					c.SetErr(err)
				}
			}
		}
		return err
	}
}

// Up asks the cache for a short answer.
func Up(ctx context.Context, client *redis.Client) bool {
	ctx, cancel := context.WithTimeout(ctx, time.Second)
	defer cancel()
	return client.Ping(ctx).Err() == nil
}
