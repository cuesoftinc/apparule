package main

import (
	"context"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"os"
	"regexp"
	"strconv"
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

// A handler that never writes still flushes before the empty answer.
func TestFlushRunsForAnEmptyAnswer(t *testing.T) {
	var n int
	h := flushBeforeResponse(http.HandlerFunc(func(http.ResponseWriter, *http.Request) {}), func(context.Context) { n++ })
	h.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest(http.MethodPost, "/api/v1/posts", nil))
	if n != 1 {
		t.Fatalf("flushed %d times; want 1", n)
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

func TestEachDrainGetsHalfOfTheRoundsShareOfWhatIsLeft(t *testing.T) {
	s := &steps{rounds: []bool{true}, sent: []int{0}}
	s.settler(settleBudget).run(context.Background())
	half := (settleBudget - recheckReserve) / 2
	if len(s.budgets) != 1 || s.budgets[0] > half || s.budgets[0] < half-time.Second {
		t.Fatalf("drain budget = %v; want about %s: half of the %s the rounds may use", s.budgets, half, settleBudget-recheckReserve)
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

func TestSettleDoesNotRecheckForACallerThatIsGone(t *testing.T) {
	s := &steps{rounds: []bool{true}, sent: []int{0}}
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	s.settler(time.Minute).run(ctx)
	if s.rechecks != 0 {
		t.Fatalf("rechecked %d times for a cancelled caller", s.rechecks)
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

// The reserve is a quarter of a short budget and recheckReserve of a long one: the first drain gets half of the rest.
func TestTheRecheckReserveIsTheSmallerOfItsConstantAndAQuarterOfTheBudget(t *testing.T) {
	for budget, reserve := range map[time.Duration]time.Duration{
		time.Minute:     recheckReserve,
		3 * time.Minute: recheckReserve,
		8 * time.Second: 2 * time.Second,
	} {
		s := &steps{rounds: []bool{true}, sent: []int{0}}
		s.settler(budget).run(context.Background())
		want := (budget - reserve) / 2
		if len(s.budgets) != 1 || s.budgets[0] > want || s.budgets[0] < want-time.Second {
			t.Fatalf("budget %s: first drain got %v; want about %s (half of %s, after a reserve of %s)", budget, s.budgets, want, budget-reserve, reserve)
		}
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

// A settle inside a job whose deadline comes before the settle's own budget ends fits that deadline, and its
// recheck still gets its reserve before it, instead of the rounds using it all and the recheck being skipped.
func TestASettleFitsItsCallersDeadlineWithTheRecheckInsideIt(t *testing.T) {
	var left time.Duration
	rechecked := false
	st := newSettler(
		func(ctx context.Context, _ time.Duration) bool { <-ctx.Done(); return false },
		func(context.Context) (int, error) { return 1, nil },
		func(ctx context.Context) {
			rechecked = true
			dl, _ := ctx.Deadline()
			left = time.Until(dl)
		},
		time.Minute)
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	started := time.Now()
	st.run(ctx)
	if took := time.Since(started); took > 2*time.Second+200*time.Millisecond {
		t.Fatalf("settle took %s; want it inside its caller's 2s deadline", took)
	}
	if !rechecked || left < 400*time.Millisecond {
		t.Fatalf("rechecked = %v with %s left; want the recheck run with a quarter of the 2s that was left", rechecked, left)
	}
}

func TestASettleWithNoTimeLeftDoesNothing(t *testing.T) {
	s := &steps{}
	ctx, cancel := context.WithDeadline(context.Background(), time.Now().Add(-time.Second))
	defer cancel()
	if s.settler(time.Minute).run(ctx) || len(s.order) != 0 || s.rechecks != 0 {
		t.Fatalf("a settle past its caller's deadline ran %v and %d rechecks", s.order, s.rechecks)
	}
}

func TestSettleKeepsItsAnswerWhateverTheRecheckDoes(t *testing.T) {
	s := &steps{rounds: []bool{true}, sent: []int{0}}
	if !s.settler(time.Minute).run(context.Background()) {
		t.Fatal("settle = false; the recheck never changes whether common's own lanes caught up")
	}
}

// One pass has to fit Cloud Scheduler's attempt deadline (60 s on staging, attemptDeadlineSeconds in the IaC
// stack), a wake has to fit the pass, and a pass never rechecks what its own wake just dispatched.
func TestTheBudgetsFitInsideEachOther(t *testing.T) {
	const schedulerAttemptDeadline = 60 * time.Second
	if settleBudget-recheckReserve < wake.SettleTimeout+5*time.Second {
		t.Fatalf("the rounds' share, %s, leaves no room for a wake of %s and a drain", settleBudget-recheckReserve, wake.SettleTimeout)
	}
	if jobDeadline+5*time.Second > schedulerAttemptDeadline {
		t.Fatalf("jobDeadline %s leaves under 5s to answer inside Cloud Scheduler's %s", jobDeadline, schedulerAttemptDeadline)
	}
	if settleBudget >= jobDeadline {
		t.Fatalf("settleBudget %s leaves a job of %s no time for its sweep", settleBudget, jobDeadline)
	}
	if wake.RecheckAfter <= settleBudget {
		t.Fatalf("RecheckAfter %s must outlast one pass, %s", wake.RecheckAfter, settleBudget)
	}
	if wake.UnhandledAfter <= wake.RecheckAfter {
		t.Fatalf("UnhandledAfter %s must outlast RecheckAfter %s", wake.UnhandledAfter, wake.RecheckAfter)
	}
}

func TestTheSettleDefaultsArePinned(t *testing.T) {
	for name, c := range map[string]struct{ got, want time.Duration }{
		"flushTimeout":   {flushTimeout, 30 * time.Second},
		"settleBudget":   {settleBudget, 40 * time.Second},
		"recheckReserve": {recheckReserve, 10 * time.Second},
		"jobDeadline":    {jobDeadline, 50 * time.Second},
	} {
		if c.got != c.want {
			t.Errorf("%s = %s; want %s", name, c.got, c.want)
		}
	}
	if settleRounds != 4 {
		t.Errorf("settleRounds = %d; want 4", settleRounds)
	}
}

// uploads waits for common's settle, which makes the wake to commerce: it waits at least as long as that wake.
func TestUploadsWaitsAtLeastAsLongAsCommonsWake(t *testing.T) {
	src, err := os.ReadFile("../../../uploads/src/kafka/wake.service.ts")
	if err != nil {
		t.Fatal(err)
	}
	m := regexp.MustCompile(`const SETTLE_TIMEOUT_MS = ([0-9_]+);`).FindSubmatch(src)
	if m == nil {
		t.Fatal("no SETTLE_TIMEOUT_MS in uploads' wake service")
	}
	ms, _ := strconv.Atoi(strings.ReplaceAll(string(m[1]), "_", ""))
	if wait := time.Duration(ms) * time.Millisecond; wait < wake.SettleTimeout {
		t.Fatalf("uploads waits %s on common, less than common's wake of %s", wait, wake.SettleTimeout)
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

func TestTheDispatcherIsWiredIntoThePublisherAndTheSettlePassOnRequestCPU(t *testing.T) {
	for _, onRequestCPU := range []bool{true, false} {
		ledger := &countingLedger{}
		var hook func(context.Context, []string)
		recheck := wireDispatcher(onRequestCPU, func(f func(context.Context, []string)) { hook = f }, &wake.Dispatcher{Waker: wake.New(), Ledger: ledger, BaseFor: func(string) string { return "" }})
		recheck(context.Background())
		if woken := hook != nil; woken != onRequestCPU {
			t.Fatalf("onRequestCPU=%v: publisher wakes = %v", onRequestCPU, woken)
		}
		if rechecked := ledger.reads > 0; rechecked != onRequestCPU {
			t.Fatalf("onRequestCPU=%v: recheck read the ledger = %v", onRequestCPU, rechecked)
		}
	}
}

// wireSettle is what main builds the server's settle with: on request CPU the publisher wakes the consumers it
// publishes for, the settle drains, flushes and then rechecks, within settleBudget; elsewhere nothing is woken
// or rechecked.
func TestTheServersSettleIsWiredWithTheDispatcherAndTheBudget(t *testing.T) {
	for _, onRequestCPU := range []bool{true, false} {
		ledger := &countingLedger{}
		var hook func(context.Context, []string)
		var order []string
		st := wireSettle(onRequestCPU, func(f func(context.Context, []string)) { hook = f }, &wake.Dispatcher{Waker: wake.New(), Ledger: ledger, BaseFor: func(string) string { return "" }},
			func(context.Context, time.Duration) bool { order = append(order, "drain"); return true },
			func(context.Context) (int, error) { order = append(order, "flush"); return 0, nil })
		if st.budget != settleBudget {
			t.Fatalf("onRequestCPU=%v: budget = %s; want %s", onRequestCPU, st.budget, settleBudget)
		}
		if !st.run(context.Background()) || strings.Join(order, " ") != "drain flush" {
			t.Fatalf("onRequestCPU=%v: ran %v", onRequestCPU, order)
		}
		if rechecked := ledger.reads > 0; rechecked != onRequestCPU {
			t.Fatalf("onRequestCPU=%v: the settle's recheck read the ledger = %v", onRequestCPU, rechecked)
		}
		if onRequestCPU {
			hook(context.Background(), []string{"apparule.capture.ready"})
			if ledger.records != 1 {
				t.Fatalf("a publish's wake recorded %d settles; want 1: the publisher must wake through the dispatcher", ledger.records)
			}
		} else if hook != nil {
			t.Fatal("the publisher wakes consumers that run all the time")
		}
	}
}
