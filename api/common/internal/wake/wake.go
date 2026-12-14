// Package wake settles the services that sleep (scale to zero, S-14): on
// request-based CPU a consumer reads Kafka only while a request runs, so after
// common publishes for it, common sends POST /internal/settle and the service
// handles what is waiting for it.
//
// A call waits at most SettleTimeout for the answer. A cold start can take
// longer, and Cloud Run finishes a request after its client gave up, so a
// call that timed out after the request was sent is Dispatched, not failed.
// Whether the target really handled the rows is read from the outbox ledger
// at a later pass (Dispatcher.Recheck), never from memory.
package wake

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptrace"
	"net/url"
	"os"
	"strings"
	"sync/atomic"
	"time"
)

const (
	// targetBudget is the settle budget of commerce and segmentation (BUDGET_SECONDS in their settle.py).
	targetBudget = 20 * time.Second
	settleMargin = 5 * time.Second
	// SettleTimeout is how long one call waits: a warm target's own budget and a margin.
	SettleTimeout = targetBudget + settleMargin
)

const metadataIdentity = "http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/identity"

// Outcome says what a call achieved.
type Outcome int

const (
	// Failed: the request was not sent, or the target refused it.
	Failed Outcome = iota
	// Settled: the target answered.
	Settled
	// Dispatched: the request was sent and no answer came in time; the target finishes it.
	Dispatched
)

// Result is what one call learned.
type Result struct {
	Outcome Outcome
	// CaughtUp is the target's own answer: its consumer group has committed everything.
	CaughtUp bool
}

type Waker struct {
	client  *http.Client
	timeout time.Duration
	// refusedBackoff is the wait before each new try of a call the platform refused at once (Cloud Run answers 429,
	// 500 or 503 when it cannot start an instance, the project's CPU quota spent): it frees within seconds, and the
	// next pass is a minute away.
	refusedBackoff []time.Duration
	// idTokens: on Cloud Run, sign each call with the service account's ID
	// token, because the processing services only accept authenticated calls.
	idTokens bool
	identity string
}

// New returns a Waker. On Cloud Run (a service sets K_SERVICE, a job
// CLOUD_RUN_JOB) calls are signed; elsewhere they are plain.
func New() *Waker {
	return &Waker{
		client:         &http.Client{},
		timeout:        SettleTimeout,
		refusedBackoff: []time.Duration{2 * time.Second, 4 * time.Second, 8 * time.Second},
		idTokens:       os.Getenv("K_SERVICE") != "" || os.Getenv("CLOUD_RUN_JOB") != "",
		identity:       metadataIdentity,
	}
}

// Settle asks base to handle everything waiting for it and waits for the
// answer, up to SettleTimeout or the caller's earlier deadline. An empty base
// (compose, Helm: the services always run) does nothing and counts as settled.
// The error is set only for Failed.
func (w *Waker) Settle(ctx context.Context, base, reason string) (Result, error) {
	if base == "" {
		return Result{Outcome: Settled, CaughtUp: true}, nil
	}
	base = strings.TrimRight(base, "/")
	ctx, cancel := context.WithTimeout(ctx, w.timeout)
	defer cancel()
	started := time.Now()
	var sent atomic.Bool
	caughtUp, err := w.call(ctx, base, &sent)
	for _, pause := range w.refusedBackoff {
		if !refusedAtOnce(err) || !hasTime(ctx, pause) {
			break
		}
		slog.InfoContext(ctx, "settle refused by the platform; trying again", "step", "settle", "target", host(base),
			"reason", reason, "error", err, "wait_ms", pause.Milliseconds())
		select {
		case <-ctx.Done():
		case <-time.After(pause):
		}
		sent.Store(false)
		caughtUp, err = w.call(ctx, base, &sent)
	}
	switch {
	case err == nil:
		slog.InfoContext(ctx, "settled service", "step", "settle", "target", host(base), "reason", reason, "caught_up", caughtUp)
		return Result{Outcome: Settled, CaughtUp: caughtUp}, nil
	case sent.Load() && (errors.Is(err, context.DeadlineExceeded) || errors.Is(err, context.Canceled)):
		slog.InfoContext(ctx, "settle dispatched; the target finishes it and a later pass confirms it", "step", "settle",
			"target", host(base), "reason", reason, "waited_ms", time.Since(started).Milliseconds())
		return Result{Outcome: Dispatched}, nil
	default:
		slog.WarnContext(ctx, "settle failed", "step", "settle", "target", host(base), "reason", reason, "error", err)
		return Result{Outcome: Failed}, err
	}
}

// statusError is a settle the target, or Cloud Run in front of it, answered with an error status.
type statusError struct{ code int }

func (e statusError) Error() string { return fmt.Sprintf("status %d", e.code) }

// refusedAtOnce is an answer that says the target could not be started or reached yet, not that it failed the work.
func refusedAtOnce(err error) bool {
	var s statusError
	if !errors.As(err, &s) {
		return false
	}
	switch s.code {
	case http.StatusTooManyRequests, http.StatusInternalServerError, http.StatusBadGateway, http.StatusServiceUnavailable:
		return true
	}
	return false
}

// hasTime is whether ctx leaves more than pause and a moment to try once more.
func hasTime(ctx context.Context, pause time.Duration) bool {
	deadline, ok := ctx.Deadline()
	return ctx.Err() == nil && (!ok || time.Until(deadline) > pause+time.Second)
}

func (w *Waker) call(ctx context.Context, base string, sent *atomic.Bool) (bool, error) {
	if w.idTokens {
		// The token fetch is a request of its own: only the settle request counts as sent.
		token, err := w.idToken(ctx, base)
		if err != nil {
			return false, fmt.Errorf("id token: %w", err)
		}
		return w.post(ctx, base, token, sent)
	}
	return w.post(ctx, base, "", sent)
}

func (w *Waker) post(ctx context.Context, base, token string, sent *atomic.Bool) (bool, error) {
	trace := &httptrace.ClientTrace{WroteRequest: func(info httptrace.WroteRequestInfo) { markSent(sent, info) }}
	req, err := http.NewRequestWithContext(httptrace.WithClientTrace(ctx, trace), http.MethodPost, base+"/internal/settle", nil)
	if err != nil {
		return false, err
	}
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	res, err := w.client.Do(req)
	if err != nil {
		return false, err
	}
	defer res.Body.Close()
	body, _ := io.ReadAll(io.LimitReader(res.Body, 64<<10))
	if res.StatusCode >= 300 {
		return false, statusError{res.StatusCode}
	}
	var answer struct {
		CaughtUp bool `json:"caught_up"`
	}
	_ = json.Unmarshal(body, &answer)
	return answer.CaughtUp, nil
}

// markSent records that the settle request reached the wire: a write that failed did not.
func markSent(sent *atomic.Bool, info httptrace.WroteRequestInfo) {
	if info.Err == nil {
		sent.Store(true)
	}
}

// idToken asks the metadata server for an ID token whose audience is the
// target service's URL, which is what Cloud Run checks.
func (w *Waker) idToken(ctx context.Context, audience string) (string, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet,
		w.identity+"?audience="+url.QueryEscape(audience), nil)
	if err != nil {
		return "", err
	}
	req.Header.Set("Metadata-Flavor", "Google")
	res, err := w.client.Do(req)
	if err != nil {
		return "", err
	}
	defer res.Body.Close()
	body, err := io.ReadAll(io.LimitReader(res.Body, 64<<10))
	if err != nil {
		return "", err
	}
	if res.StatusCode != http.StatusOK {
		return "", fmt.Errorf("metadata status %d", res.StatusCode)
	}
	return strings.TrimSpace(string(body)), nil
}

// host keeps logs readable: the service host, never a query string.
func host(base string) string {
	if u, err := url.Parse(base); err == nil && u.Host != "" {
		return u.Host
	}
	return base
}
