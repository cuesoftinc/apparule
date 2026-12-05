package wake

import (
	"context"
	"net/http"
	"net/http/httptest"
	"os"
	"regexp"
	"strconv"
	"sync/atomic"
	"testing"
	"time"
)

func TestSettleWaitsForTheAnswer(t *testing.T) {
	var method, path, auth string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		method, path, auth = r.Method, r.URL.Path, r.Header.Get("Authorization")
		time.Sleep(100 * time.Millisecond) // the target settles before it answers
		_, _ = w.Write([]byte(`{"caught_up":true}`))
	}))
	defer srv.Close()

	w := New()
	w.idTokens = false
	start := time.Now()
	if err := w.Settle(context.Background(), srv.URL+"/", "test"); err != nil {
		t.Fatal(err)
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
	if err := w.Settle(context.Background(), srv.URL, "test"); err != nil {
		t.Fatal(err)
	}
	if auth != "Bearer signed-token" || gotAudience != srv.URL || gotFlavor != "Google" {
		t.Fatalf("auth=%q audience=%q flavor=%q", auth, gotAudience, gotFlavor)
	}
}

func TestSettleReportsAFailedTarget(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusServiceUnavailable)
	}))
	defer srv.Close()
	w := New()
	w.idTokens = false
	if err := w.Settle(context.Background(), srv.URL, "test"); err == nil {
		t.Fatal("Settle on a 503 = nil; want an error")
	}
}

func TestSettleWithoutATargetDoesNothing(t *testing.T) {
	w := New()
	w.idTokens = false
	if err := w.Settle(context.Background(), "", "nothing configured"); err != nil {
		t.Fatal(err)
	}
}

func TestSettleAllCallsEachDistinctTargetOnceAndWaitsForAll(t *testing.T) {
	var hits atomic.Int32
	slow := httptest.NewServer(http.HandlerFunc(func(http.ResponseWriter, *http.Request) {
		time.Sleep(100 * time.Millisecond)
		hits.Add(1)
	}))
	defer slow.Close()
	other := httptest.NewServer(http.HandlerFunc(func(http.ResponseWriter, *http.Request) { hits.Add(1) }))
	defer other.Close()

	w := New()
	w.idTokens = false
	w.SettleAll(context.Background(), "test", slow.URL, "", other.URL, slow.URL)
	if hits.Load() != 2 {
		t.Fatalf("hits = %d; want 2 once SettleAll returns", hits.Load())
	}
}

func TestSettleTimeoutOutlastsAColdStartAndTheTargetsBudget(t *testing.T) {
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
		if SettleTimeout <= coldStart+budget {
			t.Fatalf("SettleTimeout %s does not outlast a cold start %s plus the target's budget %s", SettleTimeout, coldStart, budget)
		}
	}
}

func failingTarget(t *testing.T, status *atomic.Int32, hits *atomic.Int32) *httptest.Server {
	t.Helper()
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		hits.Add(1)
		w.WriteHeader(int(status.Load()))
	}))
	t.Cleanup(srv.Close)
	return srv
}

func TestRetrySettlesAgainATargetThatFailed(t *testing.T) {
	var status, hits atomic.Int32
	status.Store(http.StatusServiceUnavailable)
	srv := failingTarget(t, &status, &hits)
	clock := time.Unix(1_000, 0)
	w := New()
	w.idTokens = false
	w.now = func() time.Time { return clock }

	if err := w.Settle(context.Background(), srv.URL, "ledger.reconcile_requested"); err == nil {
		t.Fatal("Settle on a 503 = nil; want an error")
	}
	w.Retry(context.Background())
	if hits.Load() != 1 {
		t.Fatalf("hits = %d right after the failure; want 1 (retries are spaced)", hits.Load())
	}

	clock = clock.Add(retryAfter)
	status.Store(http.StatusOK)
	w.Retry(context.Background())
	if hits.Load() != 2 {
		t.Fatalf("hits = %d after retryAfter; want 2", hits.Load())
	}

	clock = clock.Add(time.Hour)
	w.Retry(context.Background())
	if hits.Load() != 2 {
		t.Fatalf("hits = %d after a successful retry; want 2 (nothing left to retry)", hits.Load())
	}
}

func TestRetryKeepsRetryingUntilTheTargetAnswers(t *testing.T) {
	var status, hits atomic.Int32
	status.Store(http.StatusServiceUnavailable)
	srv := failingTarget(t, &status, &hits)
	clock := time.Unix(1_000, 0)
	w := New()
	w.idTokens = false
	w.now = func() time.Time { return clock }
	_ = w.Settle(context.Background(), srv.URL, "test")

	for want := int32(2); want <= 3; want++ {
		clock = clock.Add(retryAfter)
		w.Retry(context.Background())
		if hits.Load() != want {
			t.Fatalf("hits = %d; want %d: a failed retry stays queued", hits.Load(), want)
		}
	}
}

func TestSettleUsesItsTimeoutAndRemembersTheMiss(t *testing.T) {
	var hits atomic.Int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		hits.Add(1)
		<-r.Context().Done()
	}))
	defer srv.Close()
	w := New()
	w.idTokens = false
	w.timeout = 50 * time.Millisecond
	if err := w.Settle(context.Background(), srv.URL, "test"); err == nil {
		t.Fatal("Settle on a target slower than the timeout = nil; want an error")
	}
	if _, ok := w.missed[srv.URL]; !ok {
		t.Fatal("a timed-out settle was not remembered for Retry")
	}
}
