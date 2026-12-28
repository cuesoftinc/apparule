package repository

import (
	"context"
	"errors"
	"io"
	"log/slog"
	"net"
	"strings"
	"sync/atomic"
	"syscall"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
)

const (
	// callLimit is the longest one statement with its rows, or one batch, of a visitor's request may take, and
	// acquireLimit the longest it may wait for a connection first: ten seconds together.
	callLimit    = 6 * time.Second
	acquireLimit = 4 * time.Second
	// connectTimeout frees the pool's place of a connection that never opens, unless the URL names its own. A visitor
	// waits acquireLimit at most; a job on a starting server may need this long.
	connectTimeout = 30 * time.Second
	// databaseLogEvery spaces the database_unavailable lines of one server.
	databaseLogEvery = time.Minute
)

type limitedCalls struct{}

// WithCallLimit bounds every database call made with ctx. Requests of visitors carry it; jobs, migrations and pushed
// messages do not, since their statements may rightly take longer.
func WithCallLimit(ctx context.Context) context.Context {
	return context.WithValue(ctx, limitedCalls{}, true)
}

type endCall struct{}

type callEnd struct {
	cancel context.CancelFunc
	caller context.Context
}

// callLimiter gives each call of a limited context its own deadline. A server that accepts and never answers is
// noticed by nothing else: Postgres's own statement timeout is the server's to keep.
type callLimiter struct {
	limit, acquire time.Duration
	lastLog        atomic.Int64
}

func (l *callLimiter) start(ctx context.Context, limit time.Duration) context.Context {
	if ctx.Value(limitedCalls{}) == nil {
		return context.WithValue(ctx, endCall{}, callEnd{cancel: func() {}, caller: ctx})
	}
	limited, cancel := context.WithTimeout(ctx, limit)
	return context.WithValue(limited, endCall{}, callEnd{cancel: cancel, caller: ctx})
}

func (l *callLimiter) end(ctx context.Context, err error) {
	c, ok := ctx.Value(endCall{}).(callEnd)
	if !ok {
		return
	}
	reason := ""
	if err != nil && c.caller.Err() == nil {
		if reason = noAnswerReason(err); ctx.Err() != nil {
			reason = "timeout"
		}
	}
	c.cancel()
	if reason == "" {
		return
	}
	now, last := time.Now().UnixNano(), l.lastLog.Load()
	if now-last >= int64(databaseLogEvery) && l.lastLog.CompareAndSwap(last, now) {
		slog.ErrorContext(c.caller, "database_unavailable", "event", "database_unavailable", "reason", reason)
	}
}

// noAnswerReason is why the database gave no answer, from a fixed list; "" when it answered, even with a refusal.
func noAnswerReason(err error) string {
	var refusal *pgconn.PgError
	var ne net.Error
	switch {
	case errors.As(err, &refusal):
		// 57P01 to 57P03: shutting down or starting up. 53300: no connection left.
		if strings.HasPrefix(refusal.Code, "57P0") || refusal.Code == "53300" {
			return "not_ready"
		}
		return ""
	case errors.Is(err, syscall.ECONNREFUSED):
		return "refused"
	case errors.As(err, &ne) && ne.Timeout():
		return "timeout"
	case errors.Is(err, io.EOF), errors.Is(err, io.ErrUnexpectedEOF), errors.Is(err, net.ErrClosed), errors.Is(err, syscall.ECONNRESET), errors.Is(err, syscall.EPIPE):
		return "connection_lost"
	case errors.As(err, &ne):
		return "unreachable"
	}
	return ""
}

func (l *callLimiter) TraceQueryStart(ctx context.Context, _ *pgx.Conn, _ pgx.TraceQueryStartData) context.Context {
	return l.start(ctx, l.limit)
}

func (l *callLimiter) TraceQueryEnd(ctx context.Context, _ *pgx.Conn, d pgx.TraceQueryEndData) {
	l.end(ctx, d.Err)
}

func (l *callLimiter) TraceBatchStart(ctx context.Context, _ *pgx.Conn, _ pgx.TraceBatchStartData) context.Context {
	return l.start(ctx, l.limit)
}

func (l *callLimiter) TraceBatchQuery(context.Context, *pgx.Conn, pgx.TraceBatchQueryData) {}

func (l *callLimiter) TraceBatchEnd(ctx context.Context, _ *pgx.Conn, d pgx.TraceBatchEndData) {
	l.end(ctx, d.Err)
}

func (l *callLimiter) TraceAcquireStart(ctx context.Context, _ *pgxpool.Pool, _ pgxpool.TraceAcquireStartData) context.Context {
	return l.start(ctx, l.acquire)
}

func (l *callLimiter) TraceAcquireEnd(ctx context.Context, _ *pgxpool.Pool, d pgxpool.TraceAcquireEndData) {
	l.end(ctx, d.Err)
}
