package wake

import (
	"bytes"
	"context"
	"errors"
	"io"
	"maps"
	"net/http"
	"net/http/httptest"
	"regexp"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"
)

// memLedger is the outbox's record of published rows, in memory.
type memLedger struct {
	mu      sync.Mutex
	rows    []Row
	settled []int64
}

func (l *memLedger) Unsettled(_ context.Context, minAge time.Duration) ([]Row, error) {
	l.mu.Lock()
	var out []Row
	for _, r := range l.rows {
		if r.Age >= minAge && !slices.Contains(l.settled, r.ID) {
			out = append(out, r)
		}
	}
	l.mu.Unlock()
	return out, nil
}

func (l *memLedger) Settled(_ context.Context, ids []int64) error {
	l.mu.Lock()
	defer l.mu.Unlock()
	l.settled = append(l.settled, ids...)
	return nil
}

func (l *memLedger) done() []int64 {
	l.mu.Lock()
	defer l.mu.Unlock()
	out := slices.Clone(l.settled)
	slices.Sort(out)
	return out
}

func (l *memLedger) add(r Row) {
	l.mu.Lock()
	defer l.mu.Unlock()
	l.rows = append(l.rows, r)
}

type target struct {
	srv  *httptest.Server
	mu   sync.Mutex
	hits int
	// onHit runs when a request arrives (something is published while the call is in flight).
	onHit func()
}

func (t *target) count() int {
	t.mu.Lock()
	defer t.mu.Unlock()
	return t.hits
}

// serve answers after `delay` with caught_up; a handler that outlives the client stops when it hangs up.
func serve(t *testing.T, delay time.Duration, caughtUp string) *target {
	t.Helper()
	tg := &target{}
	tg.srv = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		tg.mu.Lock()
		tg.hits++
		hook := tg.onHit
		tg.mu.Unlock()
		if hook != nil {
			hook()
		}
		select {
		case <-time.After(delay):
			_, _ = w.Write([]byte(`{"caught_up":` + caughtUp + `}`))
		case <-r.Context().Done():
		}
	}))
	t.Cleanup(tg.srv.Close)
	return tg
}

const (
	evCommerce = "apparule.ledger.reconcile_requested"
	evSegment  = "apparule.capture.ready"
)

func dispatcher(l Ledger, commerce, segmentation *target, timeout time.Duration) *Dispatcher {
	w := plain()
	w.timeout = timeout
	base := func(event string) string {
		switch event {
		case evSegment:
			return segmentation.srv.URL
		default:
			return commerce.srv.URL
		}
	}
	return &Dispatcher{Waker: w, Ledger: l, BaseFor: base}
}

func TestWakeConfirmsOnlyTheRowsOfTheTargetThatAnsweredCaughtUp(t *testing.T) {
	commerce, segmentation := serve(t, 0, "true"), serve(t, 0, "false")
	l := &memLedger{rows: []Row{{1, evCommerce, 0}, {2, evSegment, 0}, {3, evCommerce, 0}}}
	dispatcher(l, commerce, segmentation, time.Second).Wake(context.Background(), []string{evCommerce, evSegment})
	if got := l.done(); !slices.Equal(got, []int64{1, 3}) {
		t.Fatalf("settled %v; want commerce's rows [1 3] only: segmentation answered caught_up=false", got)
	}
}

func TestWakeToAColdTargetLeavesItsRowsUnconfirmedWithoutAWarning(t *testing.T) {
	out := logs(t)
	commerce, segmentation := serve(t, time.Minute, "true"), serve(t, 0, "true")
	l := &memLedger{rows: []Row{{1, evCommerce, 0}}}
	dispatcher(l, commerce, segmentation, 100*time.Millisecond).Wake(context.Background(), []string{evCommerce})
	if got := l.done(); len(got) != 0 {
		t.Fatalf("settled %v; a request that got no answer confirms nothing", got)
	}
	if commerce.count() != 1 {
		t.Fatalf("commerce hit %d times; want the one request", commerce.count())
	}
	if strings.Contains(out.String(), "level=WARN") {
		t.Fatalf("a dispatched wake must not warn: %s", out)
	}
}

func TestWakeConfirmsNothingPublishedAfterItsCallBegan(t *testing.T) {
	commerce, segmentation := serve(t, 0, "true"), serve(t, 0, "true")
	l := &memLedger{rows: []Row{{1, evCommerce, 0}}}
	commerce.onHit = func() { l.add(Row{2, evCommerce, 0}) }
	dispatcher(l, commerce, segmentation, time.Second).Wake(context.Background(), []string{evCommerce})
	if got := l.done(); !slices.Equal(got, []int64{1}) {
		t.Fatalf("settled %v; want [1]: row 2 was published after the call began", got)
	}
}

func TestWakeForATargetThatIsNotConfiguredConfirmsItsRowsWithoutACall(t *testing.T) {
	l := &memLedger{rows: []Row{{1, evCommerce, 0}}}
	d := &Dispatcher{Waker: plain(), Ledger: l, BaseFor: func(string) string { return "" }}
	d.Wake(context.Background(), []string{evCommerce})
	if got := l.done(); !slices.Equal(got, []int64{1}) {
		t.Fatalf("settled %v; want [1]: a service that always runs has nothing to wake", got)
	}
}

// The state is in the ledger, not in the process: a new instance after
// scale-to-zero settles what the old one only dispatched.
func TestRecheckOnANewInstanceSettlesWhatAnEarlierOneOnlyDispatched(t *testing.T) {
	commerce, segmentation := serve(t, time.Minute, "true"), serve(t, 0, "true")
	l := &memLedger{rows: []Row{{1, evCommerce, 0}}}
	dispatcher(l, commerce, segmentation, 50*time.Millisecond).Wake(context.Background(), []string{evCommerce})
	if len(l.done()) != 0 {
		t.Fatal("the cold wake must stay unconfirmed")
	}

	warm := serve(t, 0, "true")
	l.mu.Lock()
	l.rows[0].Age = RecheckAfter + time.Second
	l.mu.Unlock()
	fresh := dispatcher(l, warm, segmentation, time.Second) // no state shared with the instance that dispatched
	fresh.Recheck(context.Background())
	if warm.count() != 1 || !slices.Equal(l.done(), []int64{1}) {
		t.Fatalf("warm hits %d, settled %v; want one call that confirms row 1", warm.count(), l.done())
	}
	fresh.Recheck(context.Background())
	if warm.count() != 1 {
		t.Fatalf("warm hits %d; a confirmed row is not settled again", warm.count())
	}
}

func TestRecheckLeavesRowsThatAreStillWithinTheCallThatDispatchedThem(t *testing.T) {
	commerce, segmentation := serve(t, 0, "true"), serve(t, 0, "true")
	l := &memLedger{rows: []Row{{1, evCommerce, RecheckAfter - time.Second}}}
	dispatcher(l, commerce, segmentation, time.Second).Recheck(context.Background())
	if commerce.count() != 0 || len(l.done()) != 0 {
		t.Fatalf("commerce hit %d times, settled %v; a row younger than RecheckAfter waits for the call that dispatched it", commerce.count(), l.done())
	}
}

func TestRecheckSettlesEachTargetOnceAndOnlyTheOnesWithUnconfirmedRows(t *testing.T) {
	commerce, segmentation := serve(t, 0, "true"), serve(t, 0, "true")
	old := RecheckAfter + time.Second
	l := &memLedger{rows: []Row{{1, evCommerce, old}, {2, evCommerce, old}, {3, "apparule.orders.transition", old}}}
	dispatcher(l, commerce, segmentation, time.Second).Recheck(context.Background())
	if commerce.count() != 1 || segmentation.count() != 0 {
		t.Fatalf("commerce %d, segmentation %d; want one call to commerce only", commerce.count(), segmentation.count())
	}
	if got := l.done(); !slices.Equal(got, []int64{1, 2, 3}) {
		t.Fatalf("settled %v; want all three of commerce's rows", got)
	}
}

func TestRecheckWarnsOnlyWhenARowStaysUnhandledPastTheBound(t *testing.T) {
	cases := []struct {
		name  string
		age   time.Duration
		reply string
		warn  bool
	}{
		{"unhandled past the bound", UnhandledAfter + time.Minute, "false", true},
		{"unhandled but within the bound", UnhandledAfter - time.Minute, "false", false},
		{"old but handled by the recheck", UnhandledAfter + time.Minute, "true", false},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			out := logs(t)
			commerce, segmentation := serve(t, 0, c.reply), serve(t, 0, "true")
			l := &memLedger{rows: []Row{{1, evCommerce, c.age}}}
			dispatcher(l, commerce, segmentation, time.Second).Recheck(context.Background())
			warned := strings.Contains(out.String(), "published rows still unhandled")
			if warned != c.warn {
				t.Fatalf("warned = %v, want %v: %s", warned, c.warn, out)
			}
			if warned && !strings.Contains(out.String(), "level=WARN") {
				t.Fatalf("the report must be a warning: %s", out)
			}
		})
	}
}

// The warning of one target counts that target's rows only: the other target's old rows are its own warning.
func TestTheUnhandledWarningCountsOnlyTheRowsOfItsTarget(t *testing.T) {
	out := logs(t)
	commerce, segmentation := serve(t, 0, "false"), serve(t, 0, "false")
	old := UnhandledAfter + time.Minute
	l := &memLedger{rows: []Row{{1, evCommerce, old}, {2, evSegment, old}, {3, evCommerce, old + time.Minute}, {4, evSegment, UnhandledAfter - time.Minute}}}
	dispatcher(l, commerce, segmentation, time.Second).Recheck(context.Background())
	rows := map[string]string{}
	for _, line := range strings.Split(out.String(), "\n") {
		if !strings.Contains(line, "published rows still unhandled") {
			continue
		}
		target := regexp.MustCompile(`target=(\S+)`).FindStringSubmatch(line)
		count := regexp.MustCompile(`rows=(\d+)`).FindStringSubmatch(line)
		if target == nil || count == nil {
			t.Fatalf("unreadable warning: %s", line)
		}
		rows[target[1]] = count[1]
	}
	want := map[string]string{host(commerce.srv.URL): "2", host(segmentation.srv.URL): "1"}
	if !maps.Equal(rows, want) {
		t.Fatalf("warned %v; want each target's own rows %v", rows, want)
	}
}

func TestRecheckWithNothingUnconfirmedCallsNobody(t *testing.T) {
	commerce, segmentation := serve(t, 0, "true"), serve(t, 0, "true")
	dispatcher(&memLedger{}, commerce, segmentation, time.Second).Recheck(context.Background())
	if commerce.count()+segmentation.count() != 0 {
		t.Fatal("a recheck with nothing unconfirmed woke a service")
	}
}

// ctxLedger records the state of the context each Settled call receives.
type ctxLedger struct {
	memLedger
	ctxErr error
	called int
}

func (l *ctxLedger) Settled(ctx context.Context, ids []int64) error {
	l.called++
	l.ctxErr = ctx.Err()
	return l.memLedger.Settled(ctx, ids)
}

// afterAnswer returns the target's answer and then cancels the caller's context, as a pass whose budget ends
// the moment the answer arrives.
type afterAnswer struct{ cancel context.CancelFunc }

func (a afterAnswer) RoundTrip(r *http.Request) (*http.Response, error) {
	res, err := http.DefaultTransport.RoundTrip(r)
	if err != nil {
		return nil, err
	}
	body, _ := io.ReadAll(res.Body)
	res.Body.Close()
	res.Body = io.NopCloser(bytes.NewReader(body))
	a.cancel()
	return res, nil
}

func TestTheSettleIsRecordedEvenIfThePassEndedAfterTheAnswer(t *testing.T) {
	commerce, segmentation := serve(t, 0, "true"), serve(t, 0, "true")
	l := &ctxLedger{memLedger: memLedger{rows: []Row{{1, evCommerce, 0}}}}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	d := dispatcher(l, commerce, segmentation, time.Second)
	d.Waker.client = &http.Client{Transport: afterAnswer{cancel}}
	d.Wake(ctx, []string{evCommerce})
	if ctx.Err() == nil {
		t.Fatal("the pass's context was never cancelled: the test proves nothing")
	}
	if l.called != 1 || l.ctxErr != nil || !slices.Equal(l.done(), []int64{1}) {
		t.Fatalf("recorded %d times with ctx error %v, settled %v; want the record written with a live context", l.called, l.ctxErr, l.done())
	}
}

// errLedger cannot read: what is unconfirmed is unknown, which a pass says and carries on from.
type errLedger struct {
	memLedger
	settledCalls int
}

func (l *errLedger) Unsettled(context.Context, time.Duration) ([]Row, error) {
	return nil, errors.New("ledger away")
}

func (l *errLedger) Settled(ctx context.Context, ids []int64) error {
	l.settledCalls++
	return l.memLedger.Settled(ctx, ids)
}

func TestWakeWithAnUnreadableLedgerWarnsAndStillWakesTheTarget(t *testing.T) {
	out := logs(t)
	commerce, segmentation := serve(t, 0, "true"), serve(t, 0, "true")
	l := &errLedger{}
	dispatcher(l, commerce, segmentation, time.Second).Wake(context.Background(), []string{evCommerce})
	if commerce.count() != 1 {
		t.Fatalf("commerce hit %d times; an unreadable ledger must not stop the wake", commerce.count())
	}
	if !strings.Contains(out.String(), "unconfirmed settles not read") || !strings.Contains(out.String(), "ledger away") || !strings.Contains(out.String(), "level=WARN") {
		t.Fatalf("log %q; want a warning that the ledger was not read", out)
	}
	if l.settledCalls != 1 {
		t.Fatalf("settle recorded %d times; want the answer recorded, with no rows to cover", l.settledCalls)
	}
}

func TestRecheckWithAnUnreadableLedgerWarnsAndCallsNobody(t *testing.T) {
	out := logs(t)
	commerce, segmentation := serve(t, 0, "true"), serve(t, 0, "true")
	dispatcher(&errLedger{}, commerce, segmentation, time.Second).Recheck(context.Background())
	if commerce.count()+segmentation.count() != 0 {
		t.Fatal("a recheck that could not read the ledger woke a service")
	}
	if !strings.Contains(out.String(), "unconfirmed settles not read") || !strings.Contains(out.String(), "level=WARN") {
		t.Fatalf("log %q; want a warning that the ledger was not read", out)
	}
}

// A wake only dispatches: the report of rows nobody handled belongs to the recheck.
func TestWakeNeverReportsUnhandledRows(t *testing.T) {
	out := logs(t)
	commerce, segmentation := serve(t, 0, "false"), serve(t, 0, "false")
	l := &memLedger{rows: []Row{{1, evCommerce, UnhandledAfter + time.Hour}}}
	dispatcher(l, commerce, segmentation, time.Second).Wake(context.Background(), []string{evCommerce})
	if strings.Contains(out.String(), "published rows still unhandled") {
		t.Fatalf("a wake reported unhandled rows: %s", out)
	}
}

func TestASendOnlyEventDoesNotWaitForTheTargetsAnswer(t *testing.T) {
	commerce, segmentation := serve(t, 0, "true"), serve(t, time.Minute, "true")
	l := &memLedger{rows: []Row{{1, evSegment, 0}}}
	d := dispatcher(l, commerce, segmentation, time.Minute)
	d.SendOnly = func(event string) bool { return event == evSegment }
	old := SendOnlyWait
	SendOnlyWait = 100 * time.Millisecond
	defer func() { SendOnlyWait = old }()
	started := time.Now()
	d.Wake(context.Background(), []string{evSegment})
	if time.Since(started) > 5*time.Second || segmentation.count() != 1 || len(l.done()) != 0 {
		t.Fatalf("waited %v, hits %d, settled %v", time.Since(started), segmentation.count(), l.done())
	}
}
