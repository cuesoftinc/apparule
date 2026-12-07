package service

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"log/slog"
	mrand "math/rand/v2"
	"sync"
	"time"
)

// The store review sign-in (flows/auth.md "Store review sign-in"): one address,
// REVIEW_SIGNIN_EMAIL, signs in on the emailed-code screen with the fixed code
// REVIEW_SIGNIN_CODE. Its code request stores a code nobody holds and sends
// nothing; its verify accepts the fixed code against that stored request, under
// the same binding, expiry, attempt and daily limits as any code. Every use is
// one audit line, each event its own name.
const (
	EventReviewRequested = "auth.review_signin.requested"
	EventReviewSignedIn  = "auth.review_signin.signed_in"
	EventReviewFailed    = "auth.review_signin.failed"
	EventReviewRefused   = "auth.review_signin.refused"
)

// reviewPlaceholder is what a review code request stores in place of a code:
// 32 random bytes, so it is never six digits and nothing anyone types matches it.
func reviewPlaceholder() (string, error) {
	b := make([]byte, 32)
	if _, err := rand.Read(b); err != nil {
		return "", err
	}
	return hex.EncodeToString(b), nil
}

// sendPace keeps how long this instance's recent sign-in emails took to send,
// so a review code request, which sends nothing, answers no sooner than a
// request that sends: the answer's timing does not tell the review address
// from any other.
type sendPace struct {
	mu   sync.Mutex
	took [paceWindow]time.Duration
	n    int
	next int
}

// paceWindow is how many recent sends the wait is drawn from.
const paceWindow = 32

// paceBeforeAnySend is the wait drawn on an instance that has not sent yet,
// spread by a quarter either way.
const paceBeforeAnySend = 400 * time.Millisecond

func (p *sendPace) observe(d time.Duration) {
	p.mu.Lock()
	defer p.mu.Unlock()
	p.took[p.next] = d
	p.next = (p.next + 1) % paceWindow
	p.n = min(p.n+1, paceWindow)
}

// sample is one of the recent send times at random, or the default spread
// when there is none yet.
func (p *sendPace) sample() time.Duration {
	p.mu.Lock()
	defer p.mu.Unlock()
	if p.n == 0 {
		return paceBeforeAnySend*3/4 + time.Duration(mrand.Int64N(int64(paceBeforeAnySend/2)+1))
	}
	return p.took[mrand.IntN(p.n)]
}

// wait holds a review code request as long as a send takes, or until the
// request is cancelled.
func (p *sendPace) wait(ctx context.Context) {
	t := time.NewTimer(p.sample())
	defer t.Stop()
	select {
	case <-ctx.Done():
	case <-t.C:
	}
}

// auditReview writes the one audit line of a review sign-in use. It never
// carries the code or the address.
func auditReview(ctx context.Context, level slog.Level, event, msg string, args ...any) {
	slog.Log(ctx, level, msg, append([]any{"event", event}, args...)...)
}
