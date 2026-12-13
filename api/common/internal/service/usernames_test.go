package service

import (
	"context"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"testing"
)

// Every app page under /dashboard is a name no account may take, and the web
// keeps the same list.
func TestReservedUsernamesCoverEveryDashboardPage(t *testing.T) {
	root := filepath.Join("..", "..", "..", "..", "web", "src")
	entries, err := os.ReadDir(filepath.Join(root, "app", "dashboard"))
	if err != nil {
		t.Fatal(err)
	}
	pages := 0
	for _, e := range entries {
		if !e.IsDir() || !usernameRe.MatchString(e.Name()) {
			continue
		}
		pages++
		if !usernameReserved(e.Name()) {
			t.Errorf("a person could rename to %q and their profile link would open that page", e.Name())
		}
	}
	if pages < 10 {
		t.Fatalf("read %d dashboard pages; the folder moved", pages)
	}

	src, err := os.ReadFile(filepath.Join(root, "lib", "reserved-usernames.ts"))
	if err != nil {
		t.Fatal(err)
	}
	block := regexp.MustCompile(`(?s)RESERVED_USERNAMES[^=]*=\s*\[(.*?)\]`).FindSubmatch(src)
	if block == nil {
		t.Fatal("the web list was not found")
	}
	var web, api []string
	for _, m := range regexp.MustCompile(`"([^"]+)"`).FindAllSubmatch(block[1], -1) {
		web = append(web, string(m[1]))
	}
	for name := range reservedUsernames {
		api = append(api, name)
	}
	sort.Strings(web)
	sort.Strings(api)
	if strings.Join(web, ",") != strings.Join(api, ",") {
		t.Fatalf("the web and API lists differ:\nweb %v\napi %v", web, api)
	}
}

// A first sign-in whose email starts with a page name gets a suffixed username.
func TestFirstSignInNeverTakesAReservedUsername(t *testing.T) {
	s := &Services{}
	for _, hint := range []string{"settings@example.com", "Notifications@example.com", "admin"} {
		got, err := s.freeUsername(context.Background(), nil, hint, 0)
		if err != nil {
			t.Fatal(err)
		}
		if usernameReserved(got) || !usernameRe.MatchString(got) {
			t.Fatalf("%s became %q", hint, got)
		}
	}
}

// A first sign-in never turns the sign-in address into the public handle or name.
func TestDefaultUsernameHintNeverCarriesTheAddress(t *testing.T) {
	for _, n := range []newAccount{
		{Email: "apparule+e2e-ref@example.com"},
		{Phone: "+2348012345678"},
		{Email: "kiki@example.com", Name: "Kiki Adeyemi"},
	} {
		hint := usernameHint(n)
		if strings.Contains(hint, "apparule") || strings.Contains(hint, "kiki@") || strings.Contains(hint, "8012") {
			t.Fatalf("%+v became hint %q", n, hint)
		}
	}
	if got := usernameHint(newAccount{Email: "a@b.co", Name: "Kiki Adeyemi"}); got != "Kiki Adeyemi" {
		t.Fatalf("a provider name should seed the handle, got %q", got)
	}
	if got := usernameHint(newAccount{Email: "a@b.co"}); !strings.HasPrefix(got, "member_") {
		t.Fatalf("no name should give a plain word, got %q", got)
	}
}
