package service_test

import (
	"net/http"
	"reflect"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/tagging"
)

func TestExploreCategoryOverHTTP(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	kiki := e.user(t, "kiki")
	e.adult(t, ada)
	e.adult(t, kiki)
	e.exec(t, `INSERT INTO post (designer_id, caption, style_tags, turnaround_days) SELECT id, 'man look', ARRAY['men','suit'], 7 FROM designer_profile LIMIT 1`)
	e.exec(t, `INSERT INTO post (designer_id, caption, style_tags, turnaround_days) SELECT id, 'woman look', ARRAY['women','gown'], 7 FROM designer_profile LIMIT 1`)

	for category, want := range map[string]string{"men": "man look", "women": "woman look"} {
		items := e.call(t, kiki, "GET", "/api/v1/explore?category="+category, nil).items(t)
		if len(items) != 1 || items[0]["caption"] != want {
			t.Errorf("category %s: %v, want only %q", category, items, want)
		}
	}
	if items := e.call(t, kiki, "GET", "/api/v1/explore", nil).items(t); len(items) != 2 {
		t.Errorf("All: %v", items)
	}
	for _, bad := range []string{"kids", "MEN", "unisex", "men,women"} {
		if got := e.call(t, kiki, "GET", "/api/v1/explore?category="+bad, nil); got.Status != http.StatusUnprocessableEntity {
			t.Errorf("category %q: %d %s", bad, got.Status, got.Raw)
		}
	}
}

func TestTagSuggestionsOverHTTP(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	e.adult(t, ada)

	if got := e.call(t, nil, "POST", "/api/v1/posts/tag-suggestions", map[string]any{"media": []any{map[string]any{"media_id": "x"}}}); got.Status != http.StatusUnauthorized {
		t.Errorf("signed out: %d", got.Status)
	}
	if got := e.call(t, ada, "POST", "/api/v1/posts/tag-suggestions", map[string]any{"media": []any{}}); got.Status != http.StatusUnprocessableEntity {
		t.Errorf("no pictures: %d %s", got.Status, got.Raw)
	}
	mediaID := e.upload2(t, ada)
	got := e.call(t, ada, "POST", "/api/v1/posts/tag-suggestions", map[string]any{"media": []any{map[string]any{"media_id": mediaID}}, "caption": "x"})
	if got.Status != http.StatusOK {
		t.Fatalf("suggest: %d %s", got.Status, got.Raw)
	}
	body := got.json(t)
	if body["audience"] != nil || len(body["tags"].([]any)) != 0 || len(body["vocabulary"].(map[string]any)["garment"].([]any)) == 0 {
		t.Errorf("no model: %v", body)
	}
}

func TestAReadyReelIsQueuedForTaggingFromItsPoster(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	e.adult(t, ada)
	e.s.Tagger = &tagging.Tagger{Model: &fakeTagModel{reply: `{"audience":"women","tags":["dress"]}`}}
	id := e.reel(t, ada, "Runway", 18_000)
	if got := e.outbox(t, kafka.EventSocialPostTagRequested); len(got) != 0 {
		t.Fatalf("a Reel is read once its poster exists, not when it is posted: %v", got)
	}
	e.transcoded(t, id, "ready", "req-1")
	queued := e.outbox(t, kafka.EventSocialPostTagRequested)
	if len(queued) != 1 || queued[0]["post_id"] != id || !reflect.DeepEqual(queued[0]["images"], []any{"apparule/test/media/video/" + id + "/poster.jpg"}) {
		t.Fatalf("queued: %v", queued)
	}
	e.store.objects["apparule/test/media/video/"+id+"/poster.jpg"] = jpegBytes
	e.deliver(t, kafka.EventSocialPostTagRequested, queued[0], e.s.OnPostTagRequested)
	if got := e.scalar(t, `SELECT count(*) FROM post WHERE id = $1 AND style_tags @> ARRAY['women','dress']`, id); got != 1 {
		t.Fatalf("the Reel was not tagged: %d", got)
	}
}
