package main

import (
	"bytes"
	"context"
	"encoding/json"
	"go/ast"
	"go/parser"
	"go/token"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

const (
	reviewAddr = "appreview@cuesoft.io"
	reviewCode = "271828"
)

// lockedBuffer collects log lines written from handler goroutines.
type lockedBuffer struct {
	mu  sync.Mutex
	buf bytes.Buffer
}

func (b *lockedBuffer) Write(p []byte) (int, error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.buf.Write(p)
}

// reviewLines installs a JSON logger and returns the review audit lines
// written so far, as event/reason pairs, and the whole log.
func reviewLines(t *testing.T) func() ([]string, string) {
	t.Helper()
	b := &lockedBuffer{}
	prev := slog.Default()
	slog.SetDefault(slog.New(slog.NewJSONHandler(b, nil)))
	t.Cleanup(func() { slog.SetDefault(prev) })
	return func() ([]string, string) {
		b.mu.Lock()
		defer b.mu.Unlock()
		var out []string
		for _, line := range strings.Split(b.buf.String(), "\n") {
			var rec map[string]any
			if json.Unmarshal([]byte(line), &rec) != nil {
				continue
			}
			if ev, _ := rec["event"].(string); strings.HasPrefix(ev, "auth.review_signin.") {
				reason, _ := rec["reason"].(string)
				out = append(out, ev+"/"+reason)
			}
		}
		return out, b.buf.String()
	}
}

// The store review address takes the human-proof check every address takes: in
// enforce its code request without a proof is refused before the service, and
// in off or monitor it goes through as any other. A refusal at the review
// address writes one request_refused line; at any other address none.
func TestTheReviewAddressTakesTheSameProofCheck(t *testing.T) {
	for mode, want := range map[string]int{config.ProofEnforce: http.StatusForbidden, config.ProofMonitor: http.StatusAccepted, config.ProofOff: http.StatusAccepted} {
		cfg := proofConfig(mode)
		cfg.Auth.ReviewSignInEmail, cfg.Auth.ReviewSignInCode = reviewAddr, reviewCode
		for _, addr := range []string{reviewAddr, "AppReview@cuesoft.io", "a@example.com"} {
			lines := reviewLines(t)
			sink := &codeSink{}
			h, err := newAuthHandler(cfg, sink, ratelimit.NewMemorySSOStore(), nil, nil, nil)
			if err != nil {
				t.Fatal(err)
			}
			req := httptest.NewRequest(http.MethodPost, "/api/v1/auth/email/code",
				strings.NewReader(`{"email":"`+addr+`","binding":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}`))
			req.Header.Set("Content-Type", "application/json")
			req.Header.Set("Origin", webOrigin)
			rec := httptest.NewRecorder()
			h.EmailCodeRequest(rec, req)
			reached := 0
			if want == http.StatusAccepted {
				reached = 1
			}
			if rec.Code != want || sink.codes != reached || (want == http.StatusForbidden && !strings.Contains(rec.Body.String(), "human_proof_required")) {
				t.Errorf("%s %s: %d %s, %d codes", mode, addr, rec.Code, rec.Body, sink.codes)
			}
			got, text := lines()
			wantLines := 0
			if want == http.StatusForbidden && addr != "a@example.com" {
				wantLines = 1
			}
			if len(got) != wantLines || (wantLines == 1 && got[0] != service.EventReviewRequestRefused+"/"+service.ReviewRefusalHumanProof) {
				t.Errorf("%s %s: review lines %v, want %d request_refused/human_proof", mode, addr, got, wantLines)
			}
			if strings.Contains(strings.ToLower(text), reviewAddr) {
				t.Errorf("%s %s: a log line carries the review address", mode, addr)
			}
		}
	}
}

// wrongVerify answers every guess as a wrong code.
type wrongVerify struct{ codeSink }

func (wrongVerify) VerifyEmailCode(context.Context, string, string, string) (string, error) {
	return "", auth.ErrEmailCodeInvalid
}

// A guess at the review address the verify limit refuses writes one failed
// line with reason verify_limit; at any other address none.
func TestTheReviewAddressLogsAGuessTheVerifyLimitRefuses(t *testing.T) {
	for _, addr := range []string{reviewAddr, "a@example.com"} {
		lines := reviewLines(t)
		cfg := proofConfig(config.ProofOff)
		cfg.Auth.ReviewSignInEmail, cfg.Auth.ReviewSignInCode = reviewAddr, reviewCode
		cfg.Auth.EmailVerifySourceHour, cfg.Auth.EmailVerifyGlobalHour = 1, 100
		h, err := newAuthHandler(cfg, &wrongVerify{}, ratelimit.NewMemorySSOStore(), nil, nil, nil)
		if err != nil {
			t.Fatal(err)
		}
		codes := []int{}
		for i := 0; i < 2; i++ {
			req := httptest.NewRequest(http.MethodPost, "/api/v1/auth/email/verify",
				strings.NewReader(`{"email":"`+addr+`","code":"000001","binding":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}`))
			req.Header.Set("Content-Type", "application/json")
			req.Header.Set("Origin", webOrigin)
			rec := httptest.NewRecorder()
			h.EmailCodeVerify(rec, req)
			codes = append(codes, rec.Code)
		}
		if codes[0] != http.StatusUnauthorized || codes[1] != http.StatusTooManyRequests {
			t.Fatalf("%s: answers %v, want 401 then 429", addr, codes)
		}
		got, _ := lines()
		want := []string{}
		if addr == reviewAddr {
			want = []string{service.EventReviewFailed + "/" + service.ReviewFailedVerifyLimit}
		}
		if strings.Join(got, ",") != strings.Join(want, ",") {
			t.Fatalf("%s: review lines %v, want %v", addr, got, want)
		}
	}
}

// The server refuses to start on a review address another account holds: run
// calls service.CheckReviewAddress after the migrations and returns its error.
func TestRunChecksTheReviewAddressAfterMigrating(t *testing.T) {
	f, err := parser.ParseFile(token.NewFileSet(), "main.go", nil, 0)
	if err != nil {
		t.Fatal(err)
	}
	var order []string
	for _, d := range f.Decls {
		fn, ok := d.(*ast.FuncDecl)
		if !ok || fn.Name.Name != "run" {
			continue
		}
		ast.Inspect(fn.Body, func(n ast.Node) bool {
			if c, ok := n.(*ast.CallExpr); ok {
				if sel, ok := c.Fun.(*ast.SelectorExpr); ok {
					if x, ok := sel.X.(*ast.Ident); ok && ((x.Name == "migrations" && sel.Sel.Name == "Apply") || (x.Name == "service" && sel.Sel.Name == "CheckReviewAddress")) {
						order = append(order, x.Name+"."+sel.Sel.Name)
					}
				}
			}
			return true
		})
	}
	if strings.Join(order, ",") != "migrations.Apply,service.CheckReviewAddress" {
		t.Fatalf("run calls %v, want migrations.Apply then service.CheckReviewAddress", order)
	}
}
