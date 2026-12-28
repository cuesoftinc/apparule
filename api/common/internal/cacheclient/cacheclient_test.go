package cacheclient

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"net"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/alicebob/miniredis/v2"
	"github.com/redis/go-redis/v9"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
)

// hanging forwards to a real server until hang is set; from then on it accepts and never answers.
func hanging(t *testing.T, target string) (config.Redis, *atomic.Bool) {
	cfg, hang, _ := proxied(t, target)
	return cfg, hang
}

// proxied is hanging whose answers can also be delayed.
func proxied(t *testing.T, target string) (config.Redis, *atomic.Bool, *atomic.Int64) {
	t.Helper()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = ln.Close() })
	hang, slow := &atomic.Bool{}, &atomic.Int64{}
	go func() {
		for {
			c, err := ln.Accept()
			if err != nil {
				return
			}
			up, err := net.Dial("tcp", target)
			if err != nil {
				_ = c.Close()
				continue
			}
			t.Cleanup(func() { _ = c.Close(); _ = up.Close() })
			pump := func(dst, src net.Conn, answers bool) {
				buf := make([]byte, 4096)
				for {
					n, err := src.Read(buf)
					if err != nil {
						_ = dst.Close()
						return
					}
					if answers {
						time.Sleep(time.Duration(slow.Load()))
					}
					if !hang.Load() {
						_, _ = dst.Write(buf[:n])
					}
				}
			}
			go pump(up, c, false)
			go pump(c, up, true)
		}
	}()
	host, port, _ := net.SplitHostPort(ln.Addr().String())
	return config.Redis{Host: host, Port: port}, hang, slow
}

func captureLogs(t *testing.T) *bytes.Buffer {
	t.Helper()
	var b bytes.Buffer
	old := slog.Default()
	slog.SetDefault(slog.New(slog.NewJSONHandler(&b, nil)))
	t.Cleanup(func() { slog.SetDefault(old) })
	return &b
}

func TestAHangingCacheGivesUpThenFailsFastAndRecovers(t *testing.T) {
	logs := captureLogs(t)
	cfg, hang := hanging(t, miniredis.RunT(t).Addr())
	client := New(cfg)
	t.Cleanup(func() { _ = client.Close() })
	ctx := context.Background()
	if err := client.Set(ctx, "secret-key", "v", 0).Err(); err != nil {
		t.Fatal(err)
	}
	hang.Store(true)

	calls := map[string]func() error{
		"warm command": func() error { return client.Get(ctx, "secret-key").Err() },
		"pipeline": func() error {
			_, err := client.Pipelined(ctx, func(p redis.Pipeliner) error { p.Incr(ctx, "n"); p.Expire(ctx, "n", time.Hour); return nil })
			return err
		},
		"new connection": func() error { return client.Get(ctx, "secret-key").Err() },
	}
	for _, name := range []string{"warm command", "pipeline", "new connection"} {
		began := time.Now()
		if err := calls[name](); err == nil {
			t.Fatalf("%s: a hanging cache answered", name)
		}
		if took := time.Since(began); took > CallLimit+time.Second {
			t.Fatalf("%s gave up after %s, want within %s", name, took, CallLimit)
		}
	}

	time.Sleep(checkEvery) // the check the first failure started has ended by now
	began := time.Now()
	other := New(cfg) // the health is the server's, not the client's
	t.Cleanup(func() { _ = other.Close() })
	for range 50 {
		if err := other.Get(ctx, "secret-key").Err(); !errors.Is(err, ErrDown) {
			t.Fatalf("while down: %v, want ErrDown", err)
		}
	}
	if took := time.Since(began); took > 200*time.Millisecond {
		t.Fatalf("50 calls while down took %s", took)
	}

	hang.Store(false)
	deadline := time.Now().Add(4 * probeEvery)
	for !Up(ctx, client) {
		if time.Now().After(deadline) {
			t.Fatal("the cache answers again but stays marked down")
		}
		time.Sleep(100 * time.Millisecond)
	}
	out := logs.String()
	if strings.Count(out, `"cache_unavailable","event"`) != 1 || !strings.Contains(out, `"reason":"timeout"`) || !strings.Contains(out, `"downSeconds":`) {
		t.Fatalf("log lines:\n%s", out)
	}
	if strings.Contains(out, "secret-key") || strings.Contains(out, cfg.Port) {
		t.Fatalf("a log line names a key or an address:\n%s", out)
	}
}

func TestACallersOwnDeadlineEndsAHangingRead(t *testing.T) {
	captureLogs(t)
	cfg, hang := hanging(t, miniredis.RunT(t).Addr())
	client := New(cfg)
	t.Cleanup(func() { _ = client.Close() })
	if err := client.Ping(context.Background()).Err(); err != nil {
		t.Fatal(err)
	}
	hang.Store(true)
	ctx, cancel := context.WithTimeout(context.Background(), 300*time.Millisecond)
	defer cancel()
	began := time.Now()
	if err := client.Get(ctx, "k").Err(); err == nil || time.Since(began) > time.Second {
		t.Fatalf("err %v after %s, want an error at about 300 ms", err, time.Since(began))
	}
}

func TestAnswersAndLeavingCallersDoNotMarkTheCacheDown(t *testing.T) {
	logs := captureLogs(t)
	m := miniredis.RunT(t)
	host, port, _ := net.SplitHostPort(m.Addr())
	client := New(config.Redis{Host: host, Port: port})
	t.Cleanup(func() { _ = client.Close() })
	ctx := context.Background()
	left, leave := context.WithCancel(ctx)
	leave()
	for range 6 {
		if err := client.Get(ctx, "missing").Err(); !errors.Is(err, redis.Nil) {
			t.Fatalf("a missing key: %v", err)
		}
		_ = client.Do(ctx, "NOSUCHCOMMAND").Err()
		_ = client.Get(left, "missing").Err()
	}
	if !Up(ctx, client) || logs.Len() != 0 {
		t.Fatalf("marked down by answers: %s", logs)
	}
	m.Close()
	err := client.Ping(ctx).Err()
	if err == nil || strings.Contains(err.Error(), port) {
		t.Fatalf("a refused connection: %v", err)
	}
	if logs.Len() != 0 {
		t.Fatalf("one failed call marked the cache down: %s", logs)
	}
	time.Sleep(downFor + time.Second)
	if err := client.Ping(ctx).Err(); !errors.Is(err, ErrDown) || !strings.Contains(logs.String(), `"reason":"refused"`) {
		t.Fatalf("after %s without an answer: %v, %s", downFor, err, logs)
	}
}

func TestASlowCacheIsNotDown(t *testing.T) {
	logs := captureLogs(t)
	m := miniredis.RunT(t)
	cfg, _, slow := proxied(t, m.Addr())
	client := New(cfg)
	t.Cleanup(func() { _ = client.Close() })
	slow.Store(int64(400 * time.Millisecond))
	ctx := context.Background()
	for range 8 {
		short, cancel := context.WithTimeout(ctx, 300*time.Millisecond)
		_ = client.Get(short, "page").Err()
		cancel()
	}
	time.Sleep(downFor)
	if err := client.Set(ctx, "sign-in-code", "v", 0).Err(); err != nil || logs.Len() != 0 {
		t.Fatalf("a caller with time was refused: %v, %s", err, logs)
	}
}

func TestARefusedLoginIsAnOutage(t *testing.T) {
	logs := captureLogs(t)
	m := miniredis.RunT(t)
	m.RequireAuth("right")
	host, port, _ := net.SplitHostPort(m.Addr())
	client := New(config.Redis{Host: host, Port: port, Password: "wrong"})
	t.Cleanup(func() { _ = client.Close() })
	_ = client.Get(context.Background(), "k").Err()
	time.Sleep(downFor + time.Second)
	if !strings.Contains(logs.String(), `"reason":"login_refused"`) {
		t.Fatalf("log lines: %s", logs)
	}
}
