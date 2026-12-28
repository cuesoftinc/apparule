package readcache

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"strconv"
	"strings"
	"time"
)

// SessionTTL is how long a resolved session is reused (owner decision, N288). Every write that revokes a session or
// changes what a session resolves to drops it at once (repository.TouchAuth); the TTL only bounds a change that
// reaches the database by a path the guard test does not see.
const SessionTTL = 10 * time.Second

// SessionLookup is what GetSession found, and what PutSession needs.
type SessionLookup struct {
	// Body is the cached resolved session when Hit.
	Body []byte
	Hit  bool

	key      string
	acct, vg string
	usable   bool
}

// Usable reports whether PutSession will store.
func (l SessionLookup) Usable() bool { return l.usable }

func (c *Cache) authKey(account string) string { return c.key("authv", account) }

// GetSession reads the cached session of a signed token. The key is derived from a hash of the token's subject,
// id and epoch, never the token; the entry is valid only while the account's auth version and the global one are
// those it was stored under, read in the same round trip.
func (c *Cache) GetSession(ctx context.Context, account, tokenID string, epoch int64) SessionLookup {
	if c == nil {
		return SessionLookup{}
	}
	sum := sha256.Sum256([]byte(account + "|" + tokenID + "|" + strconv.FormatInt(epoch, 10)))
	l := SessionLookup{key: c.key("sess", hex.EncodeToString(sum[:16]))}
	ctx, cancel := context.WithTimeout(ctx, opTimeout)
	defer cancel()
	if err := c.settleOwed(ctx); err != nil {
		c.warn(ctx, "session raise", err)
		return SessionLookup{}
	}
	got, err := c.client.MGet(ctx, l.key, c.authKey(account), c.authKey("all")).Result()
	if err != nil || len(got) != 3 {
		if err == nil {
			err = context.DeadlineExceeded
		}
		c.warn(ctx, "session get", err)
		return SessionLookup{}
	}
	l.usable = true
	l.acct, l.vg = gen(got[1]), gen(got[2])
	if raw, ok := got[0].(string); ok {
		if a, rest, ok := strings.Cut(raw, "|"); ok {
			if g, body, ok := strings.Cut(rest, "|"); ok && a == l.acct && g == l.vg {
				l.Hit, l.Body = true, []byte(body)
			}
		}
	}
	return l
}

// PutSession stores the session under the versions GetSession read.
func (c *Cache) PutSession(ctx context.Context, l SessionLookup, body []byte) {
	if c == nil || !l.usable {
		return
	}
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), opTimeout)
	defer cancel()
	if err := c.client.Set(ctx, l.key, l.acct+"|"+l.vg+"|"+string(body), SessionTTL).Err(); err != nil {
		c.warn(ctx, "session put", err)
	}
}

// BumpAuth drops every cached session of one account, or of all accounts when account is "".
func (c *Cache) BumpAuth(ctx context.Context, account string) {
	if c == nil {
		return
	}
	if account == "" {
		account = "all"
	}
	c.bump(ctx, "session", c.authKey(account))
}
