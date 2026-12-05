package wake

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"net"
	"net/http"
	"net/http/httptest"
	"net/http/httptrace"
	"os"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

// capture sends slog output to a buffer for the test.
type capture struct {
	mu  sync.Mutex
	buf bytes.Buffer
}

func (c *capture) Write(p []byte) (int, error) {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.buf.Write(p)
}

func (c *capture) String() string {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.buf.String()
}

func logs(t *testing.T) *capture {
	t.Helper()
	c := &capture{}
	previous := slog.Default()
	slog.SetDefault(slog.New(slog.NewTextHandler(c, nil)))
	t.Cleanup(func() { slog.SetDefault(previous) })
	return c
}

func plain() *Waker {
	w := New()
	w.idTokens = false
	return w
}

func TestSettleWaitsForTheAnswer(t *testing.T) {
	var method, path, auth string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		method, path, auth = r.Method, r.URL.Path, r.Header.Get("Authorization")
		time.Sleep(100 * time.Millisecond) // the target settles before it answers
		_, _ = w.Write([]byte(`{"caught_up":true}`))
	}))
	defer srv.Close()

	start := time.Now()
	res, err := plain().Settle(context.Background(), srv.URL+"/", "test")
	if err != nil || res.Outcome != Settled || !res.CaughtUp {
		t.Fatalf("Settle = %+v, %v; want settled and caught up", res, err)
	}
	if method != http.MethodPost || path != "/internal/settle" || auth != "" {
		t.Fatalf("called %s %s auth=%q; want an unsigned POST /internal/settle", method, path, auth)
	}
	if time.Since(start) < 100*time.Millisecond {
		t.Fatal("Settle returned before the target answered")
	}
}

func TestSettleSignsWithAnIDTokenForTheTarget(t *testing.T) {
	var gotAudience, gotFlavor string
	meta := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		gotAudience, gotFlavor = r.URL.Query().Get("audience"), r.Header.Get("Metadata-Flavor")
		_, _ = w.Write([]byte("signed-token\n"))
	}))
	defer meta.Close()
	var auth string
	srv := httptest.NewServer(http.HandlerFunc(func(_ http.ResponseWriter, r *http.Request) { auth = r.Header.Get("Authorization") }))
	defer srv.Close()

	w := New()
	w.idTokens, w.identity = true, meta.URL
	if _, err := w.Settle(context.Background(), srv.URL, "test"); err != nil {
		t.Fatal(err)
	}
	if auth != "Bearer signed-token" || gotAudience != srv.URL || gotFlavor != "Google" {
		t.Fatalf("auth=%q audience=%q flavor=%q", auth, gotAudience, gotFlavor)
	}
}

func TestSettleReportsATargetThatRefused(t *testing.T) {
	out := logs(t)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusServiceUnavailable)
	}))
	defer srv.Close()
	res, err := plain().Settle(context.Background(), srv.URL, "test")
	if err == nil || res.Outcome != Failed {
		t.Fatalf("Settle on a 503 = %+v, %v; want Failed with an error", res, err)
	}
	if !strings.Contains(out.String(), "level=WARN") || !strings.Contains(out.String(), "settle failed") {
		t.Fatalf("a refused settle must warn: %s", out)
	}
}

func TestSettleToAnUnreachableTargetFailsAndWarns(t *testing.T) {
	out := logs(t)
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	base := "http://" + l.Addr().String()
	_ = l.Close() // nothing listens: the request is never sent
	res, err := plain().Settle(context.Background(), base, "test")
	if err == nil || res.Outcome != Failed {
		t.Fatalf("Settle = %+v, %v; want Failed: the request was never sent", res, err)
	}
	if !strings.Contains(out.String(), "level=WARN") {
		t.Fatalf("a request that was never sent must warn: %s", out)
	}
}

func TestSettleWhoseIDTokenFailsFailsAndWarns(t *testing.T) {
	out := logs(t)
	meta := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusInternalServerError) }))
	defer meta.Close()
	var hits int
	srv := httptest.NewServer(http.HandlerFunc(func(http.ResponseWriter, *http.Request) { hits++ }))
	defer srv.Close()
	w := New()
	w.idTokens, w.identity = true, meta.URL
	res, err := w.Settle(context.Background(), srv.URL, "test")
	if err == nil || res.Outcome != Failed || hits != 0 {
		t.Fatalf("Settle = %+v, %v, %d hits; want Failed with nothing sent", res, err, hits)
	}
	if !strings.Contains(out.String(), "level=WARN") {
		t.Fatalf("an unsigned call must warn: %s", out)
	}
}

// The metadata server hangs and the deadline ends the call before the settle request is written: nothing was
// sent, so this is a failure and a warning, never a dispatch.
func TestSettleWhoseIDTokenFetchHitsTheDeadlineBeforeTheRequestIsWrittenFailsAndWarns(t *testing.T) {
	out := logs(t)
	meta := httptest.NewServer(http.HandlerFunc(func(_ http.ResponseWriter, r *http.Request) { <-r.Context().Done() }))
	defer meta.Close()
	var hits atomic.Int32
	srv := httptest.NewServer(http.HandlerFunc(func(http.ResponseWriter, *http.Request) { hits.Add(1) }))
	defer srv.Close()
	w := New()
	w.idTokens, w.identity, w.timeout = true, meta.URL, 100*time.Millisecond
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	res, err := w.Settle(ctx, srv.URL, "test")
	if err == nil || res.Outcome != Failed || hits.Load() != 0 {
		t.Fatalf("Settle = %+v, %v, %d hits; want Failed with nothing sent", res, err, hits.Load())
	}
	if !errors.Is(err, context.DeadlineExceeded) {
		t.Fatalf("error = %v; want the deadline the token fetch ran into", err)
	}
	if !strings.Contains(out.String(), "level=WARN") || !strings.Contains(out.String(), "settle failed") || strings.Contains(out.String(), "settle dispatched") {
		t.Fatalf("an unsigned call that ran out of time must warn as failed: %s", out)
	}
}

// A target that answers with a client error refused the call: never settled, always a warning.
func TestSettleAnsweredWithAClientErrorFailsAndWarns(t *testing.T) {
	for _, code := range []int{http.StatusUnauthorized, http.StatusForbidden, http.StatusNotFound} {
		t.Run(strconv.Itoa(code), func(t *testing.T) {
			out := logs(t)
			srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(code) }))
			defer srv.Close()
			res, err := plain().Settle(context.Background(), srv.URL, "test")
			if err == nil || res.Outcome != Failed || res.CaughtUp {
				t.Fatalf("Settle on a %d = %+v, %v; want Failed with an error", code, res, err)
			}
			if !strings.Contains(out.String(), "level=WARN") || !strings.Contains(out.String(), "settle failed") || strings.Contains(out.String(), "settled service") {
				t.Fatalf("a %d must warn as failed, never log a settle: %s", code, out)
			}
		})
	}
}

func TestCallsAreSignedOnCloudRunServicesAndJobsOnly(t *testing.T) {
	for _, c := range []struct {
		name, service, job string
		want               bool
	}{
		{"service", "apparule-api-common", "", true},
		{"job", "", "apparule-migrate", true},
		{"elsewhere", "", "", false},
	} {
		t.Run(c.name, func(t *testing.T) {
			t.Setenv("K_SERVICE", c.service)
			t.Setenv("CLOUD_RUN_JOB", c.job)
			if got := New().idTokens; got != c.want {
				t.Fatalf("idTokens = %v with K_SERVICE=%q CLOUD_RUN_JOB=%q; want %v", got, c.service, c.job, c.want)
			}
		})
	}
}

func TestOnlyARequestThatWasWrittenCountsAsSent(t *testing.T) {
	var sent atomic.Bool
	markSent(&sent, httptrace.WroteRequestInfo{Err: errors.New("broken pipe")})
	if sent.Load() {
		t.Fatal("a write that failed was counted as sent")
	}
	markSent(&sent, httptrace.WroteRequestInfo{})
	if !sent.Load() {
		t.Fatal("a request that was written was not counted as sent")
	}
}

// A target still starting does not answer in time: the request was sent, the
// target finishes it, and this is information, not a warning.
func TestSettleThatTimedOutAfterTheRequestWasSentIsDispatched(t *testing.T) {
	out := logs(t)
	got := make(chan struct{}, 1)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		got <- struct{}{}
		<-r.Context().Done()
	}))
	defer srv.Close()
	w := plain()
	w.timeout = 100 * time.Millisecond
	res, err := w.Settle(context.Background(), srv.URL, "apparule.ledger.reconcile_requested")
	if err != nil || res.Outcome != Dispatched || res.CaughtUp {
		t.Fatalf("Settle = %+v, %v; want Dispatched without an error", res, err)
	}
	select {
	case <-got:
	default:
		t.Fatal("the target never received the request")
	}
	if strings.Contains(out.String(), "level=WARN") || !strings.Contains(out.String(), "settle dispatched") {
		t.Fatalf("a dispatched settle is information, never a warning: %s", out)
	}
}

func TestSettleThatTheCallerCancelledAfterTheRequestWasSentIsDispatched(t *testing.T) {
	got := make(chan struct{}, 1)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		got <- struct{}{}
		<-r.Context().Done()
	}))
	defer srv.Close()
	ctx, cancel := context.WithCancel(context.Background())
	go func() { <-got; cancel() }()
	res, err := plain().Settle(ctx, srv.URL, "test")
	if err != nil || res.Outcome != Dispatched {
		t.Fatalf("Settle = %+v, %v; want Dispatched", res, err)
	}
}

func TestSettleCancelledBeforeTheRequestWasSentFails(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	res, err := plain().Settle(ctx, "http://127.0.0.1:1", "test")
	if err == nil || res.Outcome != Failed {
		t.Fatalf("Settle = %+v, %v; want Failed: nothing was sent", res, err)
	}
}

func TestSettleWithoutATargetIsSettled(t *testing.T) {
	res, err := plain().Settle(context.Background(), "", "nothing configured")
	if err != nil || res.Outcome != Settled || !res.CaughtUp {
		t.Fatalf("Settle = %+v, %v; want settled", res, err)
	}
}

func TestSettleTimeoutOutlastsTheTargetsBudget(t *testing.T) {
	for _, path := range []string{"../../../commerce/settle.py", "../../../segmentation/settle.py"} {
		src, err := os.ReadFile(path)
		if err != nil {
			t.Fatal(err)
		}
		m := regexp.MustCompile(`(?m)^BUDGET_SECONDS = ([0-9.]+)$`).FindSubmatch(src)
		if m == nil {
			t.Fatalf("%s: no BUDGET_SECONDS", path)
		}
		secs, _ := strconv.ParseFloat(string(m[1]), 64)
		budget := time.Duration(secs * float64(time.Second))
		if budget != targetBudget {
			t.Fatalf("%s: BUDGET_SECONDS = %s; wake.targetBudget = %s", path, budget, targetBudget)
		}
		if SettleTimeout <= budget {
			t.Fatalf("SettleTimeout %s does not outlast the target's budget %s", SettleTimeout, budget)
		}
	}
}

// New is what the server wakes through: a call waits SettleTimeout, signs only on Cloud Run, and asks the metadata server.
func TestNewWaitsSettleTimeoutAndAsksTheMetadataServerForTokens(t *testing.T) {
	t.Setenv("K_SERVICE", "")
	t.Setenv("CLOUD_RUN_JOB", "")
	w := New()
	if w.timeout != 25*time.Second {
		t.Fatalf("New().timeout = %s; want 25s", w.timeout)
	}
	if w.identity != "http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/identity" {
		t.Fatalf("New().identity = %q", w.identity)
	}
	if w.client == nil || w.client.Timeout != 0 {
		t.Fatalf("New().client = %+v; want a client whose only bound is the call's context", w.client)
	}
	if w.idTokens {
		t.Fatal("New() signs calls outside Cloud Run")
	}
}
