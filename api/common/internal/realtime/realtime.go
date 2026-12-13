// Package realtime publishes the pointer pings api/realtime fans out to
// sockets (D70): `{"t":"inbox.updated","conversation_id","message_id"}`, never
// a body. Redis pub/sub carries them; a lost ping is covered by the app's
// polling, so every failure here is logged and dropped.
package realtime

import (
	"context"
	"crypto/tls"
	"encoding/json"
	"log/slog"
	"time"

	"github.com/redis/go-redis/v9"
	"github.com/redis/go-redis/v9/maintnotifications"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
)

// Pinger sends a frame to each account's sockets.
type Pinger interface {
	Ping(ctx context.Context, accounts []string, conversationID, messageID string)
}

type Redis struct {
	client *redis.Client
	prefix string
}

// New returns nil when REDIS_HOST is unset (no pings).
func New(cfg config.Redis) *Redis {
	if cfg.Host == "" {
		return nil
	}
	opts := &redis.Options{Addr: cfg.Host + ":" + cfg.Port, Username: cfg.Username, Password: cfg.Password, DB: cfg.DB,
		// Aiven Valkey refuses CLIENT MAINT_NOTIFICATIONS.
		MaintNotificationsConfig: &maintnotifications.Config{Mode: maintnotifications.ModeDisabled}}
	if cfg.TLS {
		opts.TLSConfig = &tls.Config{MinVersion: tls.VersionTLS12}
	}
	return &Redis{client: redis.NewClient(opts), prefix: cfg.KeyPrefix}
}

// RecheckFrame asks api/realtime to ask common again whether the account's
// sockets may stay in their live rooms. It closes nothing and no client sees
// it; a room that is no longer allowed is dropped quietly.
func RecheckFrame() []byte { return []byte(`{"t":"rooms.recheck"}`) }

// Channel is where api/realtime listens for one account.
func Channel(prefix, account string) string {
	if prefix == "" {
		return "rt:acct:" + account
	}
	return prefix + ":rt:acct:" + account
}

// Frame is the one frame common sends.
func Frame(conversationID, messageID string) []byte {
	b, _ := json.Marshal(map[string]string{"t": "inbox.updated", "conversation_id": conversationID, "message_id": messageID})
	return b
}

func (r *Redis) Ping(ctx context.Context, accounts []string, conversationID, messageID string) {
	if r == nil || len(accounts) == 0 {
		return
	}
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 2*time.Second)
	defer cancel()
	frame := Frame(conversationID, messageID)
	for _, a := range accounts {
		if err := r.client.Publish(ctx, Channel(r.prefix, a), frame).Err(); err != nil {
			slog.WarnContext(ctx, "realtime ping dropped", "error", err)
			return
		}
	}
}

// Recheck publishes the recheck frame to every account without holding the
// caller: it runs in the background under one 2 second deadline, tries each
// account once and never stops at a failure. A lost frame only delays a
// block, because api/realtime also rechecks its rooms on a timer.
func (r *Redis) Recheck(ctx context.Context, accounts []string) {
	if r == nil || len(accounts) == 0 {
		return
	}
	accounts = append([]string(nil), accounts...)
	go func() {
		ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 2*time.Second)
		defer cancel()
		failed := 0
		for _, a := range accounts {
			if err := r.client.Publish(ctx, Channel(r.prefix, a), RecheckFrame()).Err(); err != nil {
				failed++
			}
		}
		if failed > 0 {
			slog.WarnContext(ctx, "realtime recheck dropped", "accounts", failed)
		}
	}()
}

func (r *Redis) Close() error {
	if r == nil {
		return nil
	}
	return r.client.Close()
}
