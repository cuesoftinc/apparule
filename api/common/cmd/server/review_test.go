package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"go/ast"
	"go/parser"
	"go/token"
	"log/slog"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

	embeddedpostgres "github.com/fergusstrange/embedded-postgres"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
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

// emptyDB is a new database on an embedded Postgres (or TEST_DATABASE_URL, a
// superuser URL, when set), owned by the non-superuser role and not migrated.
func emptyDB(t *testing.T) *repository.DB {
	t.Helper()
	if testing.Short() {
		t.Skip("integration test")
	}
	ctx := context.Background()
	superURL := os.Getenv("TEST_DATABASE_URL")
	if strings.HasSuffix(strings.SplitN(superURL, "?", 2)[0], "/apparule") {
		t.Fatal("TEST_DATABASE_URL names the local stack's apparule database: tests never write there")
	}
	if superURL == "" {
		l, err := net.Listen("tcp", "127.0.0.1:0")
		if err != nil {
			t.Fatal(err)
		}
		port := uint32(l.Addr().(*net.TCPAddr).Port)
		_ = l.Close()
		dir := t.TempDir()
		pg := embeddedpostgres.NewDatabase(embeddedpostgres.DefaultConfig().Port(port).
			RuntimePath(filepath.Join(dir, "run")).DataPath(filepath.Join(dir, "data")).StartTimeout(2 * time.Minute))
		if err := pg.Start(); err != nil {
			t.Fatalf("embedded postgres: %v", err)
		}
		t.Cleanup(func() { _ = pg.Stop() })
		superURL = fmt.Sprintf("postgres://postgres:postgres@127.0.0.1:%d/postgres?sslmode=disable", port)
	}
	name := fmt.Sprintf("apparule_server_%d", time.Now().UnixNano())
	super, err := pgx.Connect(ctx, superURL)
	if err != nil {
		t.Fatal(err)
	}
	defer super.Close(ctx)
	for _, stmt := range []string{
		`DO $$ BEGIN IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'apparule_app') THEN
			CREATE ROLE apparule_app LOGIN PASSWORD 'app' NOSUPERUSER NOBYPASSRLS; END IF; END $$`,
		`CREATE DATABASE ` + name + ` OWNER apparule_app`,
	} {
		if _, err := super.Exec(ctx, stmt); err != nil {
			t.Fatal(err)
		}
	}
	appURL := strings.Replace(superURL, "postgres:postgres@", "apparule_app:app@", 1)
	appURL = appURL[:strings.LastIndex(appURL, "/")+1] + name + "?sslmode=disable"
	pool, err := pgxpool.New(ctx, appURL)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		pool.Close()
		if os.Getenv("TEST_DATABASE_URL") != "" {
			if c, err := pgx.Connect(ctx, superURL); err == nil {
				_, _ = c.Exec(ctx, `DROP DATABASE IF EXISTS `+name+` WITH (FORCE)`)
				_ = c.Close(ctx)
			}
		}
	})
	return &repository.DB{Pool: pool}
}

// The server's store step migrates a new database, and stops with
// ErrReviewAddressTaken, naming neither the address nor the code, once an
// account the seed did not mark holds the review address.
func TestPrepareStoreRefusesAReviewAddressAnotherAccountHolds(t *testing.T) {
	db := emptyDB(t)
	ctx := context.Background()
	on := config.Auth{ReviewSignInEmail: reviewAddr, ReviewSignInCode: reviewCode}
	if err := prepareStore(ctx, db, on); err != nil {
		t.Fatalf("new database, free address: %v", err)
	}
	var accounts int
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		if _, err := repository.CreateAccount(ctx, tx, repository.NewAccount{Email: reviewAddr, Username: "holder", DisplayName: "Holder"}); err != nil {
			return err
		}
		return tx.QueryRow(ctx, `SELECT count(*) FROM account`).Scan(&accounts)
	}); err != nil {
		t.Fatalf("the migrated database takes no account: %v", err)
	}
	if accounts != 1 {
		t.Fatalf("%d accounts, want 1", accounts)
	}
	err := prepareStore(ctx, db, on)
	if !errors.Is(err, service.ErrReviewAddressTaken) {
		t.Fatalf("held address = %v, want ErrReviewAddressTaken", err)
	}
	if msg := strings.ToLower(err.Error()); strings.Contains(msg, reviewAddr) || strings.Contains(msg, reviewCode) {
		t.Fatalf("the refusal prints a secret: %v", err)
	}
	if err := prepareStore(ctx, db, config.Auth{}); err != nil {
		t.Fatalf("with the review sign-in off: %v", err)
	}
}

// run stops on prepareStore's error before it starts anything that takes
// traffic: the call is `if err := prepareStore(...); err != nil { return err }`,
// ahead of the Kafka producer and the listener.
func TestRunReturnsThePrepareStoreError(t *testing.T) {
	f, err := parser.ParseFile(token.NewFileSet(), "main.go", nil, 0)
	if err != nil {
		t.Fatal(err)
	}
	isCall := func(e ast.Expr, pkg, name string) bool {
		c, ok := e.(*ast.CallExpr)
		if !ok {
			return false
		}
		switch fn := c.Fun.(type) {
		case *ast.Ident:
			return pkg == "" && fn.Name == name
		case *ast.SelectorExpr:
			x, ok := fn.X.(*ast.Ident)
			return ok && x.Name == pkg && fn.Sel.Name == name
		}
		return false
	}
	var checked, other int
	producerAt, prepareAt := token.NoPos, token.NoPos
	for _, d := range f.Decls {
		fn, ok := d.(*ast.FuncDecl)
		if !ok || fn.Name.Name != "run" {
			continue
		}
		guarded := map[ast.Expr]bool{}
		ast.Inspect(fn.Body, func(n ast.Node) bool {
			if st, ok := n.(*ast.IfStmt); ok {
				init, _ := st.Init.(*ast.AssignStmt)
				cond, _ := st.Cond.(*ast.BinaryExpr)
				if init != nil && len(init.Lhs) == 1 && len(init.Rhs) == 1 && isCall(init.Rhs[0], "", "prepareStore") &&
					cond != nil && cond.Op == token.NEQ && len(st.Body.List) == 1 {
					lhs, _ := init.Lhs[0].(*ast.Ident)
					x, _ := cond.X.(*ast.Ident)
					y, _ := cond.Y.(*ast.Ident)
					ret, _ := st.Body.List[0].(*ast.ReturnStmt)
					if lhs != nil && x != nil && y != nil && ret != nil && len(ret.Results) == 1 && x.Name == lhs.Name && y.Name == "nil" {
						if r, ok := ret.Results[0].(*ast.Ident); ok && r.Name == lhs.Name {
							guarded[init.Rhs[0]] = true
							checked++
							prepareAt = st.Pos()
						}
					}
				}
			}
			if e, ok := n.(ast.Expr); ok {
				if isCall(e, "", "prepareStore") && !guarded[e] {
					other++
				}
				if isCall(e, "kafka", "NewProducer") && producerAt == token.NoPos {
					producerAt = e.Pos()
				}
				if isCall(e, "migrations", "Apply") || isCall(e, "service", "CheckReviewAddress") {
					other++
				}
			}
			return true
		})
	}
	if checked != 1 || other != 0 {
		t.Fatalf("run returns prepareStore's error %d times, with %d other store calls; want once and none", checked, other)
	}
	if producerAt == token.NoPos || prepareAt > producerAt {
		t.Fatal("run prepares the store after it starts the Kafka producer")
	}
}
