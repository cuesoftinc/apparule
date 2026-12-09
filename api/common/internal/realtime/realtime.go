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
	opts := &redis.Options{Addr: cfg.Host + ":" + cfg.Port, Username: cfg.Username, Password: cfg.Password, DB: cfg.DB}
	if cfg.TLS {
		opts.TLSConfig = &tls.Config{MinVersion: tls.VersionTLS12}
	}
	return &Redis{client: redis.NewClient(opts), prefix: cfg.KeyPrefix}
}

// GoodbyeFrame tells a socket to reconnect with a new ticket; its room
// subscriptions are then asked for again, and the access check runs anew.
func GoodbyeFrame() []byte { return []byte(`{"t":"goodbye","reason":"ticket_expired"}`) }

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

// Goodbye closes each account's sockets so they reconnect; a block made while
// someone watches a live room uses it, and the room's access check refuses the
// join again. Best effort, like a ping.
func (r *Redis) Goodbye(ctx context.Context, accounts []string) {
	if r == nil || len(accounts) == 0 {
		return
	}
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 2*time.Second)
	defer cancel()
	for _, a := range accounts {
		if err := r.client.Publish(ctx, Channel(r.prefix, a), GoodbyeFrame()).Err(); err != nil {
			slog.WarnContext(ctx, "realtime goodbye dropped", "error", err)
			return
		}
	}
}

func (r *Redis) Close() error {
	if r == nil {
		return nil
	}
	return r.client.Close()
}
