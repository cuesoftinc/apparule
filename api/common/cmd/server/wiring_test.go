package main

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"reflect"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"golang.org/x/sync/errgroup"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/outbox"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/wake"
)

const (
	audience  = "https://common.example"
	scheduler = "scheduler@example"
	uploads   = "uploads@example"
)

// tokenVerifier accepts a bearer token for the audience and reads the caller's email from it.
type tokenVerifier struct{}

func (tokenVerifier) Verify(_ context.Context, token, aud string) (handler.Claims, error) {
	if aud != audience {
		return handler.Claims{}, errors.New("wrong audience " + aud)
	}
	return handler.Claims{Email: token, EmailVerified: true}, nil
}

type noSender struct{ outbox.Sender }

// logBuffer is slog output, safe for the settle's parallel calls.
type logBuffer struct {
	mu sync.Mutex
	sb strings.Builder
}

func (l *logBuffer) Write(p []byte) (int, error) {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.sb.Write(p)
}

func (l *logBuffer) String() string {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.sb.String()
}

func logs(t *testing.T) *logBuffer {
	t.Helper()
	l := &logBuffer{}
	previous := slog.Default()
	slog.SetDefault(slog.New(slog.NewTextHandler(l, nil)))
	t.Cleanup(func() { slog.SetDefault(previous) })
	return l
}

// fakeLane is a consumer that answers its drain from a script and records what it was asked.
type fakeLane struct {
	mu      sync.Mutex
	caught  bool
	err     error
	running bool
	budgets []time.Duration
	runs    int
	// gate, when set, makes Drain wait until every lane's drain has started.
	gate *barrier
	run  func(ctx context.Context) error
}

func (l *fakeLane) Drain(_ context.Context, budget time.Duration) (bool, error) {
	l.mu.Lock()
	l.budgets = append(l.budgets, budget)
	l.mu.Unlock()
	if l.gate != nil && !l.gate.arrive() {
		return false, errors.New("the other drains never started: they do not run in parallel")
	}
	return l.caught, l.err
}

func (l *fakeLane) Running() bool { return l.running }

func (l *fakeLane) Run(ctx context.Context) error {
	l.mu.Lock()
	l.runs++
	l.mu.Unlock()
	if l.run != nil {
		return l.run(ctx)
	}
	<-ctx.Done()
	return nil
}

func (l *fakeLane) ran() int {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.runs
}

// barrier opens once n callers have arrived, or fails them after a second.
type barrier struct {
	n       int32
	arrived atomic.Int32
}

func (b *barrier) arrive() bool {
	b.arrived.Add(1)
	deadline := time.Now().Add(time.Second)
	for b.arrived.Load() < b.n {
		if time.Now().After(deadline) {
			return false
		}
		time.Sleep(time.Millisecond)
	}
	return true
}

// fakePublisher is the outbox publisher: Flush answers from a script and Run waits for its context.
type fakePublisher struct {
	mu      sync.Mutex
	sent    int
	err     error
	flushes int
	runs    int
}

func (p *fakePublisher) Flush(context.Context) (int, error) {
	p.mu.Lock()
	defer p.mu.Unlock()
	p.flushes++
	return p.sent, p.err
}

func (p *fakePublisher) Run(ctx context.Context) {
	p.mu.Lock()
	p.runs++
	p.mu.Unlock()
	<-ctx.Done()
}

func (p *fakePublisher) counts() (flushes, runs int) {
	p.mu.Lock()
	defer p.mu.Unlock()
	return p.flushes, p.runs
}

// fakeApp hands out the scheduler's jobs and records how it was asked.
type fakeApp struct {
	asked       int
	withMigrate bool
	hook        func(context.Context)
	jobsRan     []string
}

func (a *fakeApp) Jobs(withMigrate bool, settle func(context.Context)) map[string]func(context.Context) error {
	a.asked++
	a.withMigrate, a.hook = withMigrate, settle
	return map[string]func(context.Context) error{"captures": func(ctx context.Context) error {
		a.jobsRan = append(a.jobsRan, "captures")
		settle(ctx) // the captures sweep ends with the settle
		return nil
	}}
}

type fakeDB struct {
	err   error
	pings int
}

func (d *fakeDB) Ping(context.Context) error { d.pings++; return d.err }

// built is assembleSettle with its inputs recorded.
type built struct {
	*settleWiring
	lanes    []*fakeLane
	pub      *fakePublisher
	app      *fakeApp
	db       *fakeDB
	ledger   *countingLedger
	segment  *httptest.Server
	hits     atomic.Int32
	wakeHook func(context.Context, []string)
}

func build(t *testing.T, onCloudRun bool) *built {
	t.Helper()
	t.Setenv("K_SERVICE", "")
	t.Setenv("CLOUD_RUN_JOB", "")
	b := &built{pub: &fakePublisher{}, app: &fakeApp{}, db: &fakeDB{}, ledger: &countingLedger{}}
	b.segment = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		b.hits.Add(1)
		_, _ = w.Write([]byte(`{"caught_up":true}`))
	}))
	t.Cleanup(b.segment.Close)
	for range 2 {
		b.lanes = append(b.lanes, &fakeLane{caught: true, running: true})
	}
	lanes := make([]lane, len(b.lanes))
	for i, l := range b.lanes {
		lanes[i] = l
	}
	cfg := &config.Config{
		OnCloudRun:            onCloudRun,
		Wake:                  config.Wake{Segmentation: b.segment.URL, Commerce: "http://commerce.invalid", TryOn: "http://tryon.invalid", Media: "http://media.invalid"},
		SchedulerAudience:     audience,
		SchedulerInvokerEmail: scheduler,
		SettleInvokerEmails:   []string{uploads},
	}
	b.settleWiring = assembleSettle(settleParts{
		cfg: cfg, publisher: b.pub, setWake: func(f func(context.Context, []string)) { b.wakeHook = f },
		ledger: b.ledger, verifier: tokenVerifier{}, lanes: lanes, app: b.app, db: b.db,
	})
	return b
}

// caughtUp sets what every lane's drain answers.
func (b *built) caughtUp(v bool) {
	for _, l := range b.lanes {
		l.caught = v
	}
}

func TestTheSettleIsWiredFromTheConfig(t *testing.T) {
	for _, onCloudRun := range []bool{true, false} {
		b := build(t, onCloudRun)
		if b.onRequest != onCloudRun {
			t.Fatalf("OnCloudRun=%v: onRequest = %v", onCloudRun, b.onRequest)
		}
		if woken := b.wakeHook != nil; woken != onCloudRun {
			t.Fatalf("OnCloudRun=%v: the publisher wakes consumers = %v", onCloudRun, woken)
		}
		if b.settle.budget != settleBudget {
			t.Fatalf("settle budget = %s; want %s", b.settle.budget, settleBudget)
		}
		if b.jobs.Deadline != jobDeadline {
			t.Fatalf("job deadline = %s; want %s", b.jobs.Deadline, jobDeadline)
		}
		if b.publisher != publisher(b.pub) || b.settleWiring.db != pinger(b.db) || len(b.settleWiring.lanes) != len(b.lanes) {
			t.Fatal("the wiring dropped the publisher, the database or the consumers it was given")
		}
	}
}

func TestNewSettleWiringBuildsTheAppsOwnParts(t *testing.T) {
	t.Setenv("K_SERVICE", "")
	t.Setenv("CLOUD_RUN_JOB", "")
	for _, onCloudRun := range []bool{true, false} {
		db, sender, app := &repository.DB{}, &noSender{}, &fakeApp{}
		lanes := []lane{&fakeLane{}, &fakeLane{}}
		w := newSettleWiring(&config.Config{OnCloudRun: onCloudRun, SchedulerAudience: audience}, db, sender, lanes, app)

		p, ok := w.publisher.(*outbox.Publisher)
		if !ok {
			t.Fatalf("publisher = %T; want the outbox publisher", w.publisher)
		}
		if p.DB != db || p.Producer != outbox.Sender(sender) || p.Interval != time.Second {
			t.Fatalf("publisher = DB %p, producer %v, interval %s; want the app's DB and producer and 1 s", p.DB, p.Producer, p.Interval)
		}
		if woken := p.Wake != nil; woken != onCloudRun {
			t.Fatalf("OnCloudRun=%v: the publisher wakes consumers = %v", onCloudRun, woken)
		}
		if ledger, ok := w.dispatcher.Ledger.(outbox.Ledger); !ok || ledger.DB != db {
			t.Fatalf("dispatcher ledger = %#v; want the outbox ledger of the app's DB", w.dispatcher.Ledger)
		}
		if w.db != pinger(db) {
			t.Fatalf("readiness pings %v; want the app's DB", w.db)
		}
		if !slices.Equal(w.lanes, lanes) || app.asked != 1 {
			t.Fatalf("lanes %v, jobs asked %d times; want the app's consumers and one request for its jobs", w.lanes, app.asked)
		}
		want := reflect.TypeOf(handler.NewGoogleVerifier())
		if reflect.TypeOf(w.jobs.Verifier) != want || reflect.TypeOf(w.settles.Verifier) != want {
			t.Fatalf("verifiers = %T, %T; want Google's", w.jobs.Verifier, w.settles.Verifier)
		}
	}
}

func TestTheDispatcherRoutesEventsToTheirConsumers(t *testing.T) {
	b := build(t, true)
	if b.dispatcher.Ledger != wake.Ledger(b.ledger) {
		t.Fatalf("dispatcher ledger = %#v; want the one it was given", b.dispatcher.Ledger)
	}
	for event, want := range map[string]string{
		kafka.EventCaptureReady:            b.segment.URL,
		kafka.EventMediaTranscodeRequested: "http://media.invalid",
		kafka.EventCaptureMeasured:         "http://commerce.invalid",
		kafka.EventPaymentsOutcome:         "http://commerce.invalid",
		"apparule.notification.test":       "http://commerce.invalid",
		// The try on worker sleeps between requests: its requests wake it, and nothing else does.
		kafka.EventTryOnRenderRequested:  "http://tryon.invalid",
		kafka.EventTryOnGarmentRequested: "http://tryon.invalid",
		// Common's own consumer takes post tagging requests in the same settle: no service is woken for them.
		kafka.EventSocialPostTagRequested: "",
	} {
		if got := b.dispatcher.BaseFor(event); got != want {
			t.Errorf("BaseFor(%q) = %q; want %q", event, got, want)
		}
	}
}

func TestTheDispatcherWakesThroughAWorkingWaker(t *testing.T) {
	b := build(t, true)
	b.wakeHook(context.Background(), []string{kafka.EventCaptureReady})
	if b.hits.Load() != 1 || b.ledger.records != 1 {
		t.Fatalf("segmentation hit %d times, %d settles recorded; want one call and one record", b.hits.Load(), b.ledger.records)
	}
}

func TestTheSettleEndpointAndTheCapturesSweepFlushThroughThePublisher(t *testing.T) {
	for _, caught := range []bool{true, false} {
		b := build(t, true)
		b.caughtUp(caught)
		if got := b.settles.Run(context.Background()); got != caught {
			t.Fatalf("caught up = %v; want the drain's answer %v", got, caught)
		}
		rounds := 1 // one round when caught up, settleRounds when not
		if !caught {
			rounds = settleRounds
		}
		flushes, _ := b.pub.counts()
		if flushes != rounds || b.ledger.reads == 0 {
			t.Fatalf("flushed %d times (want %d), recheck read the ledger %d times", flushes, rounds, b.ledger.reads)
		}
		for i, l := range b.lanes {
			if len(l.budgets) != rounds {
				t.Fatalf("lane %d drained %d times; want %d", i, len(l.budgets), rounds)
			}
		}
	}
}

func TestTheCapturesSweepEndsWithTheSettle(t *testing.T) {
	out := logs(t)
	b := build(t, true)
	if b.app.asked != 1 || b.app.withMigrate || b.app.hook == nil {
		t.Fatalf("jobs asked %d times, withMigrate %v, hook %v; want one request without migrate and a hook", b.app.asked, b.app.withMigrate, b.app.hook != nil)
	}
	if err := b.jobs.Run["captures"](context.Background()); err != nil {
		t.Fatal(err)
	}
	if flushes, _ := b.pub.counts(); flushes != 1 || strings.Contains(out.String(), "settle did not catch up") {
		t.Fatalf("flushed %d times, log %q; want the settle once and no warning", flushes, out.String())
	}
	b.caughtUp(false)
	if err := b.jobs.Run["captures"](context.Background()); err != nil {
		t.Fatal(err)
	}
	if flushes, _ := b.pub.counts(); flushes != 1+settleRounds || !strings.Contains(out.String(), "settle did not catch up") {
		t.Fatalf("flushed %d times, log %q; want the settle again and a warning", flushes, out.String())
	}
}

func TestTheSettleEndpointAndTheJobsAcceptTheirInvokersOnly(t *testing.T) {
	b := build(t, true)
	if b.settles.Audience != audience || b.jobs.Audience != audience {
		t.Fatalf("audiences = %q, %q", b.settles.Audience, b.jobs.Audience)
	}
	if !slices.Equal(b.settles.Invokers, []string{scheduler, uploads}) || b.jobs.Invoker != scheduler {
		t.Fatalf("settle invokers = %v, jobs invoker = %q; want the scheduler and uploads, and the scheduler", b.settles.Invokers, b.jobs.Invoker)
	}
	if b.settles.Verifier != handler.Verifier(tokenVerifier{}) || b.jobs.Verifier != handler.Verifier(tokenVerifier{}) {
		t.Fatalf("verifiers = %v, %v; want the one it was given", b.settles.Verifier, b.jobs.Verifier)
	}
}

func TestEveryLaneIsDrainedInParallelForTheWholeBudgetAndAllMustCatchUp(t *testing.T) {
	budget := 7 * time.Second
	for name, c := range map[string]struct {
		caught []bool
		err    error
		want   bool
	}{
		"all caught up":       {[]bool{true, true, true}, nil, true},
		"the first is behind": {[]bool{false, true, true}, nil, false},
		"the last is behind":  {[]bool{true, true, false}, nil, false},
		"the middle one errs": {[]bool{true, false, true}, errors.New("kafka away"), false},
		"none caught up":      {[]bool{false, false, false}, nil, false},
	} {
		t.Run(name, func(t *testing.T) {
			out := logs(t)
			gate := &barrier{n: int32(len(c.caught))}
			lanes := make([]*fakeLane, len(c.caught))
			asLanes := make([]lane, len(c.caught))
			for i, ok := range c.caught {
				lanes[i] = &fakeLane{caught: ok, gate: gate}
				asLanes[i] = lanes[i]
			}
			if c.err != nil {
				lanes[1].err = c.err
			}
			if got := drainAll(asLanes)(context.Background(), budget); got != c.want {
				t.Fatalf("drained = %v; want %v", got, c.want)
			}
			for i, l := range lanes {
				if !slices.Equal(l.budgets, []time.Duration{budget}) {
					t.Fatalf("lane %d was drained with %v; want once, with the whole %s", i, l.budgets, budget)
				}
			}
			if warned := strings.Contains(out.String(), "consumer not caught up"); warned != (c.err != nil) {
				t.Fatalf("warned = %v for error %v; log %q", warned, c.err, out.String())
			}
		})
	}
}

func TestReadinessNeedsTheDatabaseAndWhereConsumersRunBetweenRequestsTheConsumers(t *testing.T) {
	for _, c := range []struct {
		name       string
		onCloudRun bool
		dbErr      error
		running    []bool
		wantErr    string
	}{
		{"request CPU, consumers asleep", true, nil, []bool{false, false}, ""},
		{"request CPU, database down", true, errors.New("db away"), []bool{false, false}, "db away"},
		{"always on, all running", false, nil, []bool{true, true}, ""},
		{"always on, the first stopped", false, nil, []bool{false, true}, "consumer stopped"},
		{"always on, the last stopped", false, nil, []bool{true, false}, "consumer stopped"},
		{"always on, database down", false, errors.New("db away"), []bool{true, true}, "db away"},
	} {
		t.Run(c.name, func(t *testing.T) {
			b := build(t, c.onCloudRun)
			b.db.err = c.dbErr
			for i, r := range c.running {
				b.lanes[i].running = r
			}
			err := b.ready(context.Background())
			if (err == nil) != (c.wantErr == "") || (err != nil && err.Error() != c.wantErr) {
				t.Fatalf("ready = %v; want %q", err, c.wantErr)
			}
			if b.db.pings != 1 {
				t.Fatalf("database pinged %d times; want once", b.db.pings)
			}
		})
	}
}

// serve sends one request through the server's whole handler: the real router, with the settle wired behind it.
func serve(b *built, method, path, bearer string) *httptest.ResponseRecorder {
	h := b.handler(&handler.Handlers{}, nil, func(next http.Handler) http.Handler { return next }, nil)
	req := httptest.NewRequest(method, path, nil)
	if bearer != "" {
		req.Header.Set("Authorization", "Bearer "+bearer)
	}
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	return rec
}

func TestTheHandlerServesTheSettleTheJobsAndReadinessBehindTheirGuards(t *testing.T) {
	b := build(t, true)
	if rec := serve(b, http.MethodPost, "/internal/settle", ""); rec.Code != http.StatusUnauthorized {
		t.Fatalf("settle without a token = %d; want 401", rec.Code)
	}
	if rec := serve(b, http.MethodPost, "/internal/settle", "stranger@example"); rec.Code != http.StatusForbidden {
		t.Fatalf("settle from a stranger = %d; want 403", rec.Code)
	}
	rec := serve(b, http.MethodPost, "/internal/settle", uploads)
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"caught_up":true`) {
		t.Fatalf("settle from uploads = %d %s; want 200 caught up", rec.Code, rec.Body.String())
	}
	if flushes, _ := b.pub.counts(); flushes != 1 {
		t.Fatalf("the settle flushed %d times; want once through the publisher", flushes)
	}

	if rec := serve(b, http.MethodPost, "/internal/jobs/captures", uploads); rec.Code != http.StatusForbidden {
		t.Fatalf("a job from uploads = %d; want 403: only the scheduler runs jobs", rec.Code)
	}
	if rec := serve(b, http.MethodPost, "/internal/jobs/captures", scheduler); rec.Code != http.StatusOK || !slices.Equal(b.app.jobsRan, []string{"captures"}) {
		t.Fatalf("a job from the scheduler = %d, ran %v; want 200 and the app's captures job", rec.Code, b.app.jobsRan)
	}

	if rec := serve(b, http.MethodGet, "/ready", ""); rec.Code != http.StatusOK {
		t.Fatalf("ready = %d; want 200", rec.Code)
	}
	b.db.err = errors.New("db away")
	if rec := serve(b, http.MethodGet, "/ready", ""); rec.Code != http.StatusServiceUnavailable {
		t.Fatalf("ready with the database down = %d; want 503", rec.Code)
	}
}

func TestOnRequestCPUTheOutboxIsPublishedBeforeEveryWriteIsAnswered(t *testing.T) {
	b := build(t, true)
	serve(b, http.MethodGet, "/api/v1/feed", "")
	if flushes, _ := b.pub.counts(); flushes != 0 {
		t.Fatalf("a plain read flushed %d times; want 0", flushes)
	}
	serve(b, http.MethodPost, "/api/v1/posts", "")
	if flushes, _ := b.pub.counts(); flushes != 1 {
		t.Fatalf("a write flushed %d times; want once, through the publisher", flushes)
	}
}

func TestOnRequestCPUAFailedFlushIsWarnedAndTheRequestIsStillAnswered(t *testing.T) {
	out := logs(t)
	b := build(t, true)
	b.pub.err = errors.New("kafka away")
	rec := serve(b, http.MethodPost, "/api/v1/posts", "")
	if rec.Code == http.StatusInternalServerError || rec.Code == 0 {
		t.Fatalf("a write whose flush failed answered %d", rec.Code)
	}
	if !strings.Contains(out.String(), "outbox flush failed") || !strings.Contains(out.String(), "kafka away") {
		t.Fatalf("log %q; want a warning naming the flush error", out.String())
	}
}

func TestWhereCPUIsAlwaysAllocatedARequestNeverFlushesTheOutbox(t *testing.T) {
	b := build(t, false)
	serve(b, http.MethodPost, "/api/v1/posts", "")
	if flushes, _ := b.pub.counts(); flushes != 0 {
		t.Fatalf("a write flushed %d times; the publisher loop does that", flushes)
	}
}

func TestTheLoopsRunOnlyWhereCPUIsAlwaysAllocated(t *testing.T) {
	for _, onCloudRun := range []bool{true, false} {
		b := build(t, onCloudRun)
		ctx, cancel := context.WithCancel(context.Background())
		g, gctx := errgroup.WithContext(ctx)
		b.start(gctx, g)
		want := 1
		if onCloudRun {
			want = 0
		}
		deadline := time.Now().Add(time.Second)
		for time.Now().Before(deadline) {
			_, pubRuns := b.pub.counts()
			if pubRuns == want && b.lanes[0].ran() == want && b.lanes[1].ran() == want {
				break
			}
			time.Sleep(5 * time.Millisecond)
		}
		time.Sleep(20 * time.Millisecond) // a loop that should not run would have started by now
		_, pubRuns := b.pub.counts()
		if pubRuns != want || b.lanes[0].ran() != want || b.lanes[1].ran() != want {
			t.Fatalf("OnCloudRun=%v: publisher ran %d times, consumers %d and %d; want %d each", onCloudRun, pubRuns, b.lanes[0].ran(), b.lanes[1].ran(), want)
		}
		cancel()
		if err := g.Wait(); err != nil {
			t.Fatalf("OnCloudRun=%v: loops ended with %v", onCloudRun, err)
		}
	}
}

func TestAConsumerThatStopsWithAnErrorEndsTheGroup(t *testing.T) {
	b := build(t, false)
	boom := errors.New("consumer failed")
	b.lanes[1].run = func(context.Context) error { return boom }
	g, gctx := errgroup.WithContext(context.Background())
	b.start(gctx, g)
	done := make(chan error, 1)
	go func() { done <- g.Wait() }()
	select {
	case err := <-done:
		if !errors.Is(err, boom) {
			t.Fatalf("group ended with %v; want the consumer's error", err)
		}
	case <-time.After(time.Second):
		t.Fatal("the group outlived a consumer that stopped")
	}
}
