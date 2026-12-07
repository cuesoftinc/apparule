package service_test

import (
	"fmt"
	"strings"
	"testing"
)

// Every list of the domain pages with cursor and limit, ends with a null
// cursor, and shows each row once.
func TestStoryAndReelListsPage(t *testing.T) {
	e := srSetup(t)
	viewer := e.user(t, "viewer")
	var authors []string
	for i := 0; i < 5; i++ {
		d := e.designer(t, fmt.Sprintf("d%d", i))
		e.follow(t, viewer, d)
		e.story(t, d, "followers", 0)
		authors = append(authors, d.Username)
	}
	walk := func(base string) []map[string]any {
		var all []map[string]any
		cursor := ""
		for i := 0; i < 10; i++ {
			url := base + "?limit=2"
			if cursor != "" {
				url += "&cursor=" + cursor
			}
			r := e.call(t, viewer, "GET", url, nil)
			if r.Status != 200 {
				t.Fatalf("%s: %d %s", base, r.Status, r.Raw)
			}
			page := r.items(t)
			if len(page) > 2 {
				t.Fatalf("%s: limit ignored: %d items", base, len(page))
			}
			all = append(all, page...)
			next, _ := r.json(t)["next_cursor"].(string)
			if next == "" {
				return all
			}
			cursor = next
		}
		t.Fatalf("%s never ended", base)
		return nil
	}
	tray := walk("/api/v1/stories/tray")
	seen := map[string]bool{}
	for _, it := range tray {
		name := it["account"].(map[string]any)["username"].(string)
		if seen[name] {
			t.Fatalf("%s twice in the tray", name)
		}
		seen[name] = true
	}
	if len(tray) != 5 {
		t.Fatalf("tray rows: %d", len(tray))
	}
	// Viewers of one story: five viewers, newest first, in pages of two.
	ada := e.designer(t, "ada")
	id := e.story(t, ada, "followers", 0)
	for i := 0; i < 5; i++ {
		u := e.user(t, fmt.Sprintf("v%d", i))
		e.follow(t, u, ada)
		e.call(t, u, "POST", "/api/v1/stories/views", map[string]any{"ids": []string{id}})
		e.exec(t, `UPDATE story_view SET viewed_at = now() - make_interval(mins => $2) WHERE story_id = $1 AND viewer_id = $3`, id, 10-i, u.AccountID)
	}
	var names []string
	cursor := ""
	for i := 0; i < 10; i++ {
		url := "/api/v1/stories/" + id + "/viewers?limit=2"
		if cursor != "" {
			url += "&cursor=" + cursor
		}
		r := e.call(t, ada, "GET", url, nil)
		for _, it := range r.items(t) {
			names = append(names, it["account"].(map[string]any)["username"].(string))
		}
		next, _ := r.json(t)["next_cursor"].(string)
		if next == "" {
			break
		}
		cursor = next
	}
	if len(names) != 5 || !strings.HasPrefix(names[0], "v4") || !strings.HasPrefix(names[4], "v0") {
		t.Fatalf("viewers newest first, each once: %v", names)
	}
	// A designer's Reels grid pages too.
	for i := 0; i < 3; i++ {
		r := e.reel(t, ada, fmt.Sprintf("r%d", i), 10_000)
		e.transcoded(t, r, "ready", "p-"+r)
	}
	grid := walk("/api/v1/profiles/" + ada.Username + "/reels")
	if len(grid) != 3 {
		t.Fatalf("grid: %d", len(grid))
	}
	if first := e.call(t, viewer, "GET", "/api/v1/stories/tray?limit=2", nil).json(t); first["next_cursor"] == nil {
		t.Fatal("a first page of two of five has a cursor")
	}
	if last := e.call(t, viewer, "GET", "/api/v1/profiles/"+ada.Username+"/reels?limit=100", nil).json(t); last["next_cursor"] != nil {
		t.Fatalf("the last page has a null cursor: %v", last["next_cursor"])
	}
}
