package router

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"regexp"
	"sort"
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/middleware"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

var placeholder = regexp.MustCompile(`\{[^}]+\}`)

// request builds a call to the route with every path value filled.
func request(t *testing.T, pattern string) *http.Request {
	t.Helper()
	method, path, _ := strings.Cut(pattern, " ")
	r := httptest.NewRequest(method, placeholder.ReplaceAllString(path, "x"), nil)
	return r
}

func designerID() *string { id := "designer-1"; return &id }

// roles are the columns of engineering.md §2; visitor is the missing principal.
var roles = []struct {
	name string
	p    *service.Principal
}{
	{"user", &service.Principal{AccountID: "a-user"}},
	{"designer", &service.Principal{AccountID: "a-designer", DesignerID: designerID()}},
	{"moderator", &service.Principal{AccountID: "a-staff", IsStaff: true}},
}

// allowed is the matrix of engineering.md §2, written out by hand.
func allowed(c Capability, role string) bool {
	switch c {
	case Open, Account:
		return true
	case Designer:
		return role == "designer"
	case Staff:
		return role == "moderator"
	}
	return false
}

func TestEveryRouteIsClassifiedAndTheTableHasNoStrays(t *testing.T) {
	routes := Routes(&handler.Handlers{})
	if len(routes) == 0 {
		t.Fatal("read no routes")
	}
	served := map[string]bool{}
	counts := map[Capability]int{}
	for _, pattern := range routes {
		served[pattern] = true
		c := CapabilityOf(pattern)
		counts[c]++
		switch c {
		case Open, Account, Designer, Staff:
		default:
			t.Errorf("%s: unknown capability %q", pattern, c)
		}
		if _, ok := restricted[pattern]; ok && openRead(pattern) {
			t.Errorf("%s is restricted and also an anonymous read", pattern)
		}
	}
	for pattern := range restricted {
		if !served[pattern] {
			t.Errorf("capability table lists %s, which the router does not serve", pattern)
		}
	}
	if counts[Open] == 0 || counts[Account] == 0 || counts[Designer] == 0 || counts[Staff] == 0 {
		t.Errorf("a capability has no route: %v", counts)
	}
	t.Logf("%d routes: %v", len(routes), counts)
}

func TestCapabilityMatrix(t *testing.T) {
	h := &handler.Handlers{}
	cfg := &config.Config{}
	cfg.Auth.SessionCookieName = "session"
	visitor := middleware.Authenticate(cfg, nil)

	routes := Routes(h)
	sort.Strings(routes)
	checked := 0
	for _, pattern := range routes {
		c := CapabilityOf(pattern)
		check := refusal(pattern, c)
		reached := false
		stub := func(http.ResponseWriter, *http.Request) { reached = true }
		gated := http.HandlerFunc(stub)
		if check != nil {
			gated = h.Refusing(check, stub)
		}

		// A visitor reaches only the open reads; every other route says to sign in.
		reached = false
		w := httptest.NewRecorder()
		visitor(gated).ServeHTTP(w, request(t, pattern))
		if c == Open {
			if !reached {
				t.Errorf("visitor on %s (open): refused %d", pattern, w.Code)
			}
		} else if reached || w.Code != http.StatusUnauthorized || errorCode(t, w) != "unauthenticated" {
			t.Errorf("visitor on %s (%s): reached=%v status=%d", pattern, c, reached, w.Code)
		}
		checked++

		for _, role := range roles {
			reached = false
			w := httptest.NewRecorder()
			r := request(t, pattern)
			r = r.WithContext(middleware.WithPrincipal(r.Context(), role.p))
			gated(w, r)
			checked++
			if allowed(c, role.name) {
				if !reached {
					t.Errorf("%s on %s (%s): refused %d %s", role.name, pattern, c, w.Code, w.Body)
				}
				continue
			}
			if reached || w.Code != http.StatusForbidden {
				t.Errorf("%s on %s (%s): reached=%v status=%d, want 403", role.name, pattern, c, reached, w.Code)
				continue
			}
			if got, want := errorCode(t, w), wantCode(pattern, c); got != want {
				t.Errorf("%s on %s: code %q, want %q", role.name, pattern, got, want)
			}
			checked++
		}
	}
	if checked < len(routes)*2 {
		t.Fatalf("checked %d of %d role and route pairs", checked, len(routes)*(1+len(roles)))
	}
	t.Logf("%d routes, %d role and route pairs", len(routes), checked)
}

// wantCode is the code each refusal has always carried.
func wantCode(pattern string, c Capability) string {
	if c == Designer && !strings.Contains(pattern, "/api/v1/ads/") && !strings.HasSuffix(pattern, "/me/ship-from") {
		return "designer_profile_required"
	}
	return "forbidden"
}

func errorCode(t *testing.T, w *httptest.ResponseRecorder) string {
	t.Helper()
	var body struct {
		Error struct {
			Code    string         `json:"code"`
			Details map[string]any `json:"details"`
		} `json:"error"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &body); err != nil {
		t.Fatalf("not an error envelope: %q", w.Body)
	}
	return body.Error.Code
}

func TestAdsRefusalNamesItsReason(t *testing.T) {
	h := &handler.Handlers{}
	check := refusal("POST /api/v1/ads/estimate", Designer)
	w := httptest.NewRecorder()
	r := httptest.NewRequest(http.MethodPost, "/api/v1/ads/estimate", nil)
	r = r.WithContext(middleware.WithPrincipal(r.Context(), roles[0].p))
	h.Refusing(check, func(http.ResponseWriter, *http.Request) { t.Fatal("reached") })(w, r)
	var body struct {
		Error struct {
			Details map[string]any `json:"details"`
		} `json:"error"`
	}
	_ = json.Unmarshal(w.Body.Bytes(), &body)
	if w.Code != http.StatusForbidden || body.Error.Details["reason"] != "designer_required" {
		t.Fatalf("%d %s", w.Code, w.Body)
	}
}

// TestDocumentedCapabilityTableIsTheCode locks the table in engineering.md §2
// to router.restricted, both ways.
func TestDocumentedCapabilityTableIsTheCode(t *testing.T) {
	raw, err := os.ReadFile("../../../../docs/engineering.md")
	if err != nil {
		t.Fatal(err)
	}
	doc := string(raw)
	begin := strings.Index(doc, "<!-- capability-table:begin -->")
	end := strings.Index(doc, "<!-- capability-table:end -->")
	if begin < 0 || end < begin {
		t.Fatal("engineering.md has no capability table between its markers")
	}
	row := regexp.MustCompile("(?m)^\\| `((?:GET|POST|PUT|PATCH|DELETE) [^`]+)` \\| ([a-z ]+?) \\|$")
	documented := map[string]string{}
	for _, m := range row.FindAllStringSubmatch(doc[begin:end], -1) {
		documented[m[1]] = m[2]
	}
	if len(documented) == 0 {
		t.Fatal("read no rows from the capability table")
	}
	for pattern, c := range restricted {
		want := map[Capability]string{Designer: "designer profile", Staff: "staff"}[c]
		if got, ok := documented[pattern]; !ok || got != want {
			t.Errorf("%s needs %q; engineering.md says %q (listed: %v)", pattern, want, got, ok)
		}
	}
	for pattern := range documented {
		if _, ok := restricted[pattern]; !ok {
			t.Errorf("engineering.md lists %s, which the code does not restrict", pattern)
		}
	}
}

// The gate is wired into the served router: a signed-in user without the
// capability is refused on every restricted route, whatever its handler does.
func TestServedRouterRefusesARestrictedRouteBeforeItsHandler(t *testing.T) {
	signedIn := func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			next.ServeHTTP(w, r.WithContext(middleware.WithPrincipal(r.Context(), roles[0].p)))
		})
	}
	served := New(&handler.Handlers{}, nil, signedIn, nil, func(context.Context) error { return nil }, &handler.Jobs{}, nil)
	refused := 0
	for pattern := range restricted {
		w := httptest.NewRecorder()
		served.ServeHTTP(w, request(t, pattern))
		if w.Code != http.StatusForbidden {
			t.Errorf("%s: a user got %d, want 403", pattern, w.Code)
			continue
		}
		refused++
	}
	if refused != len(restricted) {
		t.Fatalf("refused %d of %d restricted routes", refused, len(restricted))
	}
}
