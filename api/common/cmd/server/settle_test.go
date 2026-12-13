package main

import (
	"context"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/wake"
)

// A write is answered only after its outbox rows are published: the client
// must not see a header while the flush is still running (S-14).
func TestResponseWaitsForTheFlush(t *testing.T) {
	release := make(chan struct{})
	flushing := make(chan struct{})
	var flushed atomic.Bool
	flush := func(context.Context) {
		close(flushing)
		<-release
		flushed.Store(true)
	}
	h := flushBeforeResponse(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusCreated)
		_, _ = w.Write([]byte(strings.Repeat("x", 1<<20)))
		if f, ok := w.(http.Flusher); ok {
			f.Flush()
		}
	}), flush)
	srv := httptest.NewServer(h)
	defer srv.Close()

	type result struct {
		res *http.Response
		err error
	}
	done := make(chan result, 1)
	go func() {
		res, err := http.Post(srv.URL+"/api/v1/posts", "application/json", strings.NewReader("{}"))
		done <- result{res, err}
	}()
	<-flushing
	select {
	case r := <-done:
		t.Fatalf("client got a response (%v, %v) while the outbox flush was still running", r.res, r.err)
	case <-time.After(200 * time.Millisecond):
	}
	close(release)
	r := <-done
	if r.err != nil {
		t.Fatal(r.err)
	}
	defer r.res.Body.Close()
	if !flushed.Load() {
		t.Fatal("response arrived before the flush finished")
	}
	body, _ := io.ReadAll(r.res.Body)
	if r.res.StatusCode != http.StatusCreated || len(body) != 1<<20 {
		t.Fatalf("response = %d with %d bytes; want 201 with the whole body", r.res.StatusCode, len(body))
	}
}

func TestFlushRunsPerRequestKind(t *testing.T) {
	cases := []struct {
		name, method, path string
		queue              bool
		want               int
	}{
		{"write", http.MethodPost, "/api/v1/posts", false, 1},
		{"patch", http.MethodPatch, "/api/v1/me", false, 1},
		{"delete", http.MethodDelete, "/api/v1/posts/1", false, 1},
		{"webhook", http.MethodPost, "/webhooks/payments", false, 1},
		{"plain read", http.MethodGet, "/api/v1/feed", false, 0},
		{"read that queued", http.MethodGet, "/api/v1/sessions/1", true, 1},
		{"options", http.MethodOptions, "/api/v1/feed", false, 0},
		{"internal write", http.MethodPost, "/internal/jobs/captures", false, 0},
		{"internal that queued", http.MethodPost, "/internal/settle", true, 0},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			var n int
			h := flushBeforeResponse(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if c.queue {
					repository.NoteQueued(r.Context())
				}
				w.WriteHeader(http.StatusOK)
			}), func(context.Context) { n++ })
			h.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest(c.method, c.path, nil))
			if n != c.want {
				t.Fatalf("%s %s flushed %d times; want %d", c.method, c.path, n, c.want)
			}
		})
	}
}

// The flush outlives a client that gave up: the rows are already committed.
func TestFlushIsNotCutShortByTheClientLeaving(t *testing.T) {
	var flushErr error
	h := flushBeforeResponse(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusOK)
	}), func(ctx context.Context) { flushErr = ctx.Err() })
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	h.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest(http.MethodPost, "/api/v1/posts", nil).WithContext(ctx))
	if flushErr != nil {
		t.Fatalf("flush context = %v; want it detached from the request's cancellation", flushErr)
	}
}

type steps struct {
	rounds   []bool // caught up, per drain
	sent     []int  // rows sent, per flush
	flushErr error
	order    []string
	budgets  []time.Duration
	rechecks int
	// recheckErr is the context's error when the recheck ran.
	recheckErr error
}

func (s *steps) settler(budget time.Duration) settler {
	return newSettler(
		func(_ context.Context, b time.Duration) bool {
			s.order = append(s.order, "drain")
			s.budgets = append(s.budgets, b)
			ok := s.rounds[0]
			s.rounds = s.rounds[1:]
			return ok
		},
		func(context.Context) (int, error) {
			s.order = append(s.order, "flush")
			n := s.sent[0]
			s.sent = s.sent[1:]
			return n, s.flushErr
		},
		func(ctx context.Context) {
			s.rechecks++
			s.recheckErr = ctx.Err()
		},
		budget)
}

func TestSettleDrainsPublishesAndDrainsAgainForTheResults(t *testing.T) {
	s := &steps{rounds: []bool{true, true}, sent: []int{2, 0}}
	if !s.settler(time.Minute).run(context.Background()) {
		t.Fatal("settle = false; want caught up once a round publishes nothing")
	}
	want := "drain flush drain flush"
	if got := strings.Join(s.order, " "); got != want {
		t.Fatalf("order = %q; want %q (results the publish caused are drained)", got, want)
	}
}

func TestSettleStopsAfterItsRoundsWhenWorkKeepsComing(t *testing.T) {
	s := &steps{rounds: []bool{true, true, true, true, true}, sent: []int{1, 1, 1, 1, 1}}
	if s.settler(time.Minute).run(context.Background()) {
		t.Fatal("settle = true while every round still published; want false")
	}
	if len(s.order) != 2*settleRounds {
		t.Fatalf("ran %v; want %d rounds", s.order, settleRounds)
	}
}

func TestSettleIsNotCaughtUpWhileAConsumerIsBehind(t *testing.T) {
	s := &steps{rounds: []bool{false, false, false, false}, sent: []int{0, 0, 0, 0}}
	if s.settler(time.Minute).run(context.Background()) {
		t.Fatal("settle = true with a consumer behind")
	}
}

func TestSettleReportsAFailedFlushAndStops(t *testing.T) {
	s := &steps{rounds: []bool{true, true}, sent: []int{0, 0}, flushErr: errors.New("kafka away")}
	if s.settler(time.Minute).run(context.Background()) {
		t.Fatal("settle = true after the flush failed")
	}
	if len(s.order) != 2 {
		t.Fatalf("ran %v; want it to stop at the failed flush", s.order)
	}
}

// Every settle pass ends by settling again the consumers whose earlier settle was never confirmed:
// the captures job, the payments job and POST /internal/settle all run it.
func TestEverySettleEndsByRecheckingUnconfirmedSettles(t *testing.T) {
	cases := []struct {
		name string
		s    *steps
	}{
		{"caught up", &steps{rounds: []bool{true}, sent: []int{0}}},
		{"work keeps coming", &steps{rounds: []bool{true, true, true, true}, sent: []int{1, 1, 1, 1}}},
		{"a consumer is behind", &steps{rounds: []bool{false, false, false, false}, sent: []int{0, 0, 0, 0}}},
		{"the flush failed", &steps{rounds: []bool{true}, sent: []int{0}, flushErr: errors.New("kafka away")}},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			c.s.settler(time.Minute).run(context.Background())
			if c.s.rechecks != 1 || c.s.recheckErr != nil {
				t.Fatalf("rechecked %d times (ctx %v); want once, with time left", c.s.rechecks, c.s.recheckErr)
			}
		})
	}
}

// A caller that goes away while the recheck runs ends it at once: the recheck is bound to the caller's context.
func TestACallerThatGoesAwayDuringTheRecheckEndsIt(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	started := make(chan struct{})
	st := newSettler(
		func(context.Context, time.Duration) bool { return true },
		func(context.Context) (int, error) { return 0, nil },
		func(c context.Context) {
			close(started)
			<-c.Done()
		}, 3*time.Second)
	go func() {
		<-started
		time.Sleep(100 * time.Millisecond)
		cancel()
	}()
	begun := time.Now()
	st.run(ctx)
	if took := time.Since(begun); took > time.Second {
		t.Fatalf("the pass took %s after its caller left; want the recheck ended with the caller, well inside its 3s budget", took)
	}
}

// A drain that uses its whole share of the budget leaves the recheck its reserve, and the recheck still warns
// about a row no settle confirmed for longer than wake.UnhandledAfter.
func TestTheRecheckAndItsWarningRunWhenTheDrainsUseTheWholeBudget(t *testing.T) {
	var logged strings.Builder
	prev := slog.Default()
	slog.SetDefault(slog.New(slog.NewTextHandler(&logged, nil)))
	t.Cleanup(func() { slog.SetDefault(prev) })

	target := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { _, _ = w.Write([]byte(`{"caught_up":false}`)) }))
	defer target.Close()
	ledger := &rowsLedger{rows: []wake.Row{{ID: 1, Event: "apparule.capture.ready", Age: wake.UnhandledAfter + time.Minute}}}
	d := &wake.Dispatcher{Waker: wake.New(), Ledger: ledger, BaseFor: func(string) string { return target.URL }}
	var left time.Duration
	st := newSettler(
		func(ctx context.Context, _ time.Duration) bool { <-ctx.Done(); return false },
		func(context.Context) (int, error) { return 1, nil },
		func(ctx context.Context) {
			dl, _ := ctx.Deadline()
			left = time.Until(dl)
			d.Recheck(ctx)
		},
		2*time.Second)
	started := time.Now()
	if st.run(context.Background()) {
		t.Fatal("settle = true although the drain never caught up")
	}
	if left < 450*time.Millisecond || left > 750*time.Millisecond {
		t.Fatalf("the recheck had %s left; want its reserve of 500ms (a quarter of the 2s budget)", left)
	}
	if !strings.Contains(logged.String(), "published rows still unhandled") {
		t.Fatalf("no warning about the unhandled row: %s", logged.String())
	}
	if took := time.Since(started); took > 2*time.Second+200*time.Millisecond {
		t.Fatalf("settle took %s; want it inside its 2s budget", took)
	}
}

// A target that answers after the budget is cut at started+budget, not waited for: one pass has to end inside
// Cloud Scheduler's attempt deadline.
func TestASlowRecheckTargetIsCutAtTheEndOfTheBudget(t *testing.T) {
	target := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		select {
		case <-time.After(8 * time.Second):
			_, _ = w.Write([]byte(`{"caught_up":true}`))
		case <-r.Context().Done():
		}
	}))
	defer target.Close()
	ledger := &rowsLedger{rows: []wake.Row{{ID: 1, Event: "apparule.capture.ready", Age: wake.RecheckAfter + time.Second}}}
	d := &wake.Dispatcher{Waker: wake.New(), Ledger: ledger, BaseFor: func(string) string { return target.URL }}
	const budget = 2 * time.Second
	st := newSettler(
		func(context.Context, time.Duration) bool { return true },
		func(context.Context) (int, error) { return 0, nil },
		d.Recheck, budget)
	started := time.Now()
	if !st.run(context.Background()) {
		t.Fatal("settle = false although the lanes caught up; a slow recheck never changes that")
	}
	if took := time.Since(started); took < budget-50*time.Millisecond || took > budget+500*time.Millisecond {
		t.Fatalf("the pass took %s; want it cut at its %s budget", took, budget)
	}
}

type countingLedger struct{ reads, records int }

func (l *countingLedger) Unsettled(context.Context, time.Duration) ([]wake.Row, error) {
	l.reads++
	return nil, nil
}
func (l *countingLedger) Settled(context.Context, []int64) error { l.records++; return nil }

type rowsLedger struct{ rows []wake.Row }

func (l *rowsLedger) Unsettled(_ context.Context, minAge time.Duration) ([]wake.Row, error) {
	var out []wake.Row
	for _, r := range l.rows {
		if r.Age >= minAge {
			out = append(out, r)
		}
	}
	return out, nil
}
func (l *rowsLedger) Settled(context.Context, []int64) error { return nil }
