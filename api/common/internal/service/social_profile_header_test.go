package service_test

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/middleware"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func TestProfileHeaderCarriesBioCityAndCountsOverHTTP(t *testing.T) {
	e := signinSetup(t)
	h := &handler.Handlers{S: e.s}
	api := http.NewServeMux()
	api.HandleFunc("GET /api/v1/profiles/{username}", h.Profile)
	api.HandleFunc("GET /api/v1/me", h.Me)
	api.HandleFunc("PATCH /api/v1/me", h.UpdateMe)
	srv := httptest.NewServer(middleware.Authenticate(e.s.Config, e.s)(api))
	t.Cleanup(srv.Close)
	ctx := context.Background()

	viewer := e.signIn(t, "uid-header-viewer", "header-viewer@example.com")
	plain := e.signIn(t, "uid-header-plain", "header-plain@example.com")
	designer := e.signIn(t, "uid-header-designer", "header-designer@example.com")
	if _, err := enableAdultDesigner(e.s, ctx, designer, "Header Designer", "Bridal."); err != nil {
		t.Fatal(err)
	}
	if err := e.s.SetFollow(ctx, plain, designer.Username, true); err != nil {
		t.Fatal(err)
	}

	do := func(who *service.Principal, method, path string, body any) (int, map[string]any) {
		t.Helper()
		token, err := e.s.IssueSession(ctx, who.AccountID)
		if err != nil {
			t.Fatal(err)
		}
		var buf bytes.Buffer
		if body != nil {
			_ = json.NewEncoder(&buf).Encode(body)
		}
		req, _ := http.NewRequest(method, srv.URL+path, &buf)
		req.Header.Set("Authorization", "Bearer "+token)
		req.Header.Set("Content-Type", "application/json")
		resp, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		defer resp.Body.Close()
		var out map[string]any
		_ = json.NewDecoder(resp.Body).Decode(&out)
		return resp.StatusCode, out
	}

	if code, _ := do(plain, http.MethodPatch, "/api/v1/me", map[string]any{
		"bio":              "  Lekki, weekends on the rooftop.  ",
		"profile_location": map[string]string{"city": "Lagos", "state": "Lagos", "country": "NG"},
	}); code != http.StatusOK {
		t.Fatalf("PATCH /me with a bio answered %d", code)
	}
	if code, me := do(plain, http.MethodGet, "/api/v1/me", nil); code != http.StatusOK || me["bio"] != "Lekki, weekends on the rooftop." {
		t.Fatalf("GET /me answered %d with bio %v", code, me["bio"])
	}
	if code, _ := do(plain, http.MethodPatch, "/api/v1/me", map[string]any{"bio": strings.Repeat("a", 301)}); code != http.StatusUnprocessableEntity {
		t.Fatalf("a 301 character bio answered %d, want 422", code)
	}

	code, profile := do(viewer, http.MethodGet, "/api/v1/profiles/"+plain.Username, nil)
	account, _ := profile["account"].(map[string]any)
	loc, _ := account["location"].(map[string]any)
	if code != http.StatusOK || profile["kind"] != "user" || account["bio"] != "Lekki, weekends on the rooftop." ||
		loc != nil || account["id"] != plain.AccountID || account["following_count"] != float64(1) || account["followers_count"] != float64(0) || account["posts_count"] != float64(0) {
		t.Fatalf("a regular account's header read %d %+v (a stranger sees no location)", code, profile)
	}
	code, profile = do(plain, http.MethodGet, "/api/v1/profiles/"+plain.Username, nil)
	account, _ = profile["account"].(map[string]any)
	loc, _ = account["location"].(map[string]any)
	if code != http.StatusOK || loc["city"] != "Lagos" || loc["country"] != "NG" {
		t.Fatalf("the owner's own header read %d %+v", code, profile)
	}
	code, profile = do(viewer, http.MethodGet, "/api/v1/profiles/"+designer.Username, nil)
	d, _ := profile["designer"].(map[string]any)
	if code != http.StatusOK || profile["kind"] != "designer" || d["bio"] != "Bridal." || d["followers_count"] != float64(1) {
		t.Fatalf("a designer's header read %d %+v", code, profile)
	}
}
