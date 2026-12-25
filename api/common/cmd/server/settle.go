package main

import (
	"context"
	"log/slog"
	"net/http"
	"strings"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/wake"
)

const (
	// flushTimeout bounds publishing and settling before a response.
	flushTimeout = 30 * time.Second
	// settleBudget is one settle's longest time; inside a job it is also cut to what is left of jobDeadline.
	settleBudget = 40 * time.Second
	// jobDeadline is one scheduled job's whole time, its sweep and its settle. Cloud Scheduler's wait
	// (attemptDeadlineSeconds in the IaC stack) counts from its call, cold start included: 180 s from
	// cuesoft-iac#1170 (a cold start of up to ~85 s plus this still answers), 60 s before it.
	jobDeadline = 50 * time.Second
	// settleRounds caps the drain-then-publish rounds of one settle.
	settleRounds = 4
	// recheckReserve is the end of a settle's budget the drain-and-publish rounds may not use: the recheck and
	// the warning about unhandled rows always get it.
	recheckReserve = 10 * time.Second
)

// commitWriter runs before once, ahead of the response's first byte.
type commitWriter struct {
	http.ResponseWriter
	before func()
	done   bool
}

func (c *commitWriter) commit() {
	if !c.done {
		c.done = true
		c.before()
	}
}

func (c *commitWriter) WriteHeader(code int) {
	c.commit()
	c.ResponseWriter.WriteHeader(code)
}

func (c *commitWriter) Write(b []byte) (int, error) {
	c.commit()
	return c.ResponseWriter.Write(b)
}

func (c *commitWriter) Flush() {
	c.commit()
	if f, ok := c.ResponseWriter.(http.Flusher); ok {
		f.Flush()
	}
}

func (c *commitWriter) Unwrap() http.ResponseWriter { return c.ResponseWriter }

// flushBeforeResponse publishes the outbox rows a request created, and
// settles their consumers, before the first byte of its response, while the
// instance still has CPU (S-14): after every write, and after a read that
// queued rows. /internal/ routes flush inside their own settle.
func flushBeforeResponse(next http.Handler, flush func(context.Context)) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if strings.HasPrefix(r.URL.Path, "/internal/") {
			next.ServeHTTP(w, r)
			return
		}
		ctx, queued := repository.WithQueued(r.Context())
		r = r.WithContext(ctx)
		safe := r.Method == http.MethodGet || r.Method == http.MethodHead || r.Method == http.MethodOptions
		cw := &commitWriter{ResponseWriter: w, before: func() {
			if safe && !queued.Any() {
				return
			}
			fctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), flushTimeout)
			defer cancel()
			flush(fctx)
		}}
		next.ServeHTTP(cw, r)
		cw.commit()
	})
}

// wireDispatcher makes the publisher wake the consumers of what it publishes and returns the recheck every
// settle pass ends with. Where CPU is always allocated the consumers run on their own: nothing to wake.
func wireDispatcher(onRequestCPU bool, setWake func(func(context.Context, []string)), d *wake.Dispatcher) (recheck func(context.Context)) {
	if !onRequestCPU {
		return func(context.Context) {}
	}
	setWake(d.Wake)
	return d.Recheck
}

// wireSettle is the settle the server runs: the publisher wakes the consumers of what it publishes, and the
// settle ends with the recheck (wireDispatcher). flush publishes the outbox; drain handles what is waiting.
func wireSettle(onRequestCPU bool, setWake func(func(context.Context, []string)), d *wake.Dispatcher, drain func(context.Context, time.Duration) bool, flush func(context.Context) (int, error)) settler {
	return newSettler(drain, flush, wireDispatcher(onRequestCPU, setWake, d), settleBudget)
}

// settler is one settle (S-14): common's consumers handle what is waiting
// (their handlers queue outbox rows), the outbox is published and its
// consumers settled, and common's consumers handle the results that
// produced, until a round publishes nothing or the rounds' share of the
// budget ends. Then the consumers whose earlier settle was never confirmed
// are settled again, in the time the rounds may not use.
type settler struct {
	// drain reports whether every consumer caught up within the budget.
	drain func(ctx context.Context, budget time.Duration) bool
	// flush publishes the outbox and returns how many rows it sent.
	flush func(ctx context.Context) (int, error)
	// recheck settles again the consumers of rows published and never confirmed.
	recheck func(ctx context.Context)
	budget  time.Duration
}

func newSettler(drain func(context.Context, time.Duration) bool, flush func(context.Context) (int, error), recheck func(context.Context), budget time.Duration) settler {
	return settler{drain: drain, flush: flush, recheck: recheck, budget: budget}
}

// flushOnlySettler is the settle on Pub/Sub: nothing to drain or wake, so it
// publishes the outbox and answers caught up unless that failed.
func flushOnlySettler(flush func(context.Context) (int, error)) settler {
	return settler{flush: flush, budget: settleBudget}
}

// run answers whether everything was handled: a round found the lanes
// caught up and published nothing.
func (s settler) run(ctx context.Context) bool {
	if s.drain == nil {
		ctx, cancel := context.WithTimeout(ctx, s.budget)
		defer cancel()
		if _, err := s.flush(ctx); err != nil {
			slog.WarnContext(ctx, "outbox flush failed; the next pass retries", "step", "settle", "error", err)
			return false
		}
		return true
	}
	started := time.Now()
	budget := s.budget
	if deadline, ok := ctx.Deadline(); ok {
		budget = min(budget, time.Until(deadline))
	}
	if budget <= 0 {
		return false
	}
	reserve := min(recheckReserve, budget/4)
	rounds, stop := context.WithTimeout(ctx, budget-reserve)
	caughtUp := s.rounds(rounds)
	stop()
	// Every pass ends here, however much the rounds used, so a settle that was only dispatched is confirmed or
	// repeated and a row nobody handled is reported.
	if ctx.Err() == nil {
		recheck, cancel := context.WithDeadline(ctx, started.Add(budget))
		defer cancel()
		s.recheck(recheck)
	}
	return caughtUp
}

func (s settler) rounds(ctx context.Context) bool {
	for range settleRounds {
		// Half of what is left: a deep backlog must not starve the publish.
		caughtUp := s.drain(ctx, remaining(ctx)/2)
		sent, err := s.flush(ctx)
		if err != nil {
			slog.WarnContext(ctx, "outbox flush failed; the next pass retries", "step", "settle", "error", err)
			return false
		}
		if sent == 0 && caughtUp {
			return true
		}
		if ctx.Err() != nil {
			return false
		}
	}
	return false
}

func remaining(ctx context.Context) time.Duration {
	deadline, ok := ctx.Deadline()
	if !ok {
		return settleBudget
	}
	return max(time.Until(deadline), 0)
}
