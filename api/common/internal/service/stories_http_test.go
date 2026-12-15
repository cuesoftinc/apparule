package service_test

import (
	"context"
	"fmt"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func TestStoryLifecycleOverHTTP(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	kiki := e.user(t, "kiki")
	stranger := e.user(t, "stranger")
	e.follow(t, kiki, ada)

	// Posting: a photo, then a video, through ticket, gate event and post.
	mediaID := e.upload(t, ada, "story", 0)
	r := e.postStory(t, ada, mediaID, "", "Idempotency-Key", "key-1")
	if r.Status != http.StatusCreated {
		t.Fatalf("post: %d %s", r.Status, r.Raw)
	}
	photo := r.json(t)
	id := photo["id"].(string)
	expires, _ := time.Parse(time.RFC3339Nano, photo["expires_at"].(string))
	if d := time.Until(expires); d < 23*time.Hour+55*time.Minute || d > 24*time.Hour+time.Minute {
		t.Fatalf("a story lives 24 hours: expires in %s", d)
	}
	media := photo["media"].(map[string]any)
	if photo["kind"] != "photo" || photo["audience"] != "followers" || !strings.HasPrefix(media["url"].(string), "https://signed.test/apparule/test/media/stories/"+id) {
		t.Fatalf("story: %v", photo)
	}
	if again := e.postStory(t, ada, mediaID, "", "Idempotency-Key", "key-1"); again.Status != http.StatusCreated || again.json(t)["id"] != id {
		t.Fatalf("the same Idempotency-Key returns the same story: %d %s", again.Status, again.Raw)
	}
	if n := e.scalar(t, `SELECT count(*) FROM story_item`); n != 1 {
		t.Fatalf("one story row, have %d", n)
	}
	if _, ok := e.store.objects[strings.Replace(media["url"].(string), "https://signed.test/", "", 1)]; !ok {
		t.Fatal("the story media moved to media/stories/")
	}
	videoID := e.story(t, ada, "followers", 12_000)
	video := e.call(t, ada, "GET", "/api/v1/profiles/"+ada.Username+"/stories", nil).items(t)
	if len(video) != 2 || video[1]["id"] != videoID || video[1]["kind"] != "video" ||
		video[1]["media"].(map[string]any)["duration_ms"].(float64) != 12000 || video[1]["media"].(map[string]any)["poster_url"] == nil {
		t.Fatalf("the author reads both in order: %v", video)
	}

	// Who sees what: a follower yes, a stranger no (followers only).
	if got := e.call(t, kiki, "GET", "/api/v1/profiles/"+ada.Username+"/stories", nil); got.Status != 200 || len(got.items(t)) != 2 || got.items(t)[0]["seen"] != false {
		t.Fatalf("follower: %d %s", got.Status, got.Raw)
	}
	if got := e.call(t, stranger, "GET", "/api/v1/profiles/"+ada.Username+"/stories", nil); got.Status != 404 {
		t.Fatalf("a non-follower of a followers-only story: %d %s", got.Status, got.Raw)
	}
	if got := e.call(t, nil, "GET", "/api/v1/profiles/"+ada.Username+"/stories", nil); got.Status != 401 {
		t.Fatalf("signed out: %d", got.Status)
	}
	tray := e.call(t, kiki, "GET", "/api/v1/stories/tray", nil).items(t)
	if len(tray) != 1 || tray[0]["account"].(map[string]any)["username"] != ada.Username || tray[0]["unseen"] != true {
		t.Fatalf("tray: %v", tray)
	}
	if got := e.call(t, stranger, "GET", "/api/v1/stories/tray", nil).items(t); len(got) != 0 {
		t.Fatalf("a stranger's tray is empty: %v", got)
	}

	// Seen: idempotent, counted once per viewer for the author, never for the author.
	for i := 0; i < 2; i++ {
		if got := e.call(t, kiki, "POST", "/api/v1/stories/views", map[string]any{"ids": []string{id, "not-a-story", id}}); got.Status != 204 {
			t.Fatalf("views: %d %s", got.Status, got.Raw)
		}
	}
	e.call(t, ada, "POST", "/api/v1/stories/views", map[string]any{"ids": []string{id}})
	e.call(t, stranger, "POST", "/api/v1/stories/views", map[string]any{"ids": []string{id}})
	if n := e.scalar(t, `SELECT view_count FROM story_item WHERE id = $1`, id); n != 1 {
		t.Fatalf("one viewer counted once, the author and a stranger not at all: %d", n)
	}
	if got := e.call(t, kiki, "GET", "/api/v1/stories/tray", nil).items(t); got[0]["unseen"] != true {
		t.Fatalf("one of two stories seen: still unseen")
	}
	e.call(t, kiki, "POST", "/api/v1/stories/views", map[string]any{"ids": []string{videoID}})
	if got := e.call(t, kiki, "GET", "/api/v1/stories/tray", nil).items(t); got[0]["unseen"] != false {
		t.Fatalf("every story seen: %v", got)
	}
	mine := e.call(t, ada, "GET", "/api/v1/profiles/"+ada.Username+"/stories", nil).items(t)
	if mine[0]["view_count"].(float64) != 1 {
		t.Fatalf("the author sees the count: %v", mine[0])
	}
	if theirs := e.call(t, kiki, "GET", "/api/v1/profiles/"+ada.Username+"/stories", nil).items(t); theirs[0]["view_count"] != nil || theirs[0]["seen"] != true {
		t.Fatalf("a viewer sees seen but never the count: %v", theirs[0])
	}

	// The viewer list is the author's alone.
	if got := e.call(t, ada, "GET", "/api/v1/stories/"+id+"/viewers", nil); got.Status != 200 || len(got.items(t)) != 1 ||
		got.items(t)[0]["account"].(map[string]any)["username"] != kiki.Username || got.items(t)[0]["replied"] != false {
		t.Fatalf("viewers: %d %s", got.Status, got.Raw)
	}
	for _, who := range []*service.Principal{kiki, stranger} {
		if got := e.call(t, who, "GET", "/api/v1/stories/"+id+"/viewers", nil); got.Status != 404 {
			t.Fatalf("only the author reads the viewer list: %d %s", got.Status, got.Raw)
		}
	}

	// Delete: only the author; the story is gone at once and the purge takes the rest.
	if got := e.call(t, kiki, "DELETE", "/api/v1/stories/"+id, nil); got.Status != 404 {
		t.Fatalf("a follower cannot delete: %d", got.Status)
	}
	if got := e.call(t, ada, "DELETE", "/api/v1/stories/"+id, nil); got.Status != 204 {
		t.Fatalf("delete: %d %s", got.Status, got.Raw)
	}
	if left := e.call(t, kiki, "GET", "/api/v1/profiles/"+ada.Username+"/stories", nil).items(t); len(left) != 1 || left[0]["id"] != videoID {
		t.Fatalf("a removed story is gone: %v", left)
	}
	if got := e.call(t, ada, "GET", "/api/v1/stories/"+id+"/viewers", nil); got.Status != 404 {
		t.Fatalf("a removed story has no viewer list: %d", got.Status)
	}
	if err := e.sweeper().Stories(context.Background()); err != nil {
		t.Fatal(err)
	}
	if n := e.scalar(t, `SELECT count(*) FROM story_item WHERE id = $1`, id); n != 0 {
		t.Fatal("the purge removes the deleted row")
	}
	if n := e.scalar(t, `SELECT count(*) FROM story_view WHERE story_id = $1`, id); n != 0 {
		t.Fatal("the purge removes its views")
	}
	if _, ok := e.store.objects[strings.Replace(media["url"].(string), "https://signed.test/", "", 1)]; ok {
		t.Fatal("the purge deletes the object")
	}
}

func TestStoryRulesOverHTTP(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	kiki := e.user(t, "kiki")
	e.follow(t, kiki, ada)

	// everyone: a designer of 18 and over only.
	mediaID := e.upload(t, kiki, "story", 0)
	if got := e.postStory(t, kiki, mediaID, "everyone"); got.Status != 403 || got.errReason(t) != "designer_required" {
		t.Fatalf("everyone on a non-designer: %d %s", got.Status, got.Raw)
	}
	mediaID = e.upload(t, ada, "story", 0)
	if got := e.postStory(t, ada, mediaID, "everyone"); got.Status != 403 || got.errReason(t) != "age_band" {
		t.Fatalf("everyone on an unknown-age designer: %d %s", got.Status, got.Raw)
	}
	e.exec(t, `UPDATE account SET age_band = '13_17', parent_consent_state = 'approved' WHERE id = $1`, ada.AccountID)
	if got := e.postStory(t, ada, mediaID, "everyone"); got.Status != 403 || got.errReason(t) != "age_band" {
		t.Fatalf("everyone on a 13 to 17 designer: %d %s", got.Status, got.Raw)
	}
	e.adult(t, ada)
	if got := e.postStory(t, ada, mediaID, "everyone"); got.Status != 201 {
		t.Fatalf("everyone on an adult designer: %d %s", got.Status, got.Raw)
	}
	if got := e.postStory(t, ada, e.upload(t, ada, "story", 0), "friends"); got.Status != 422 {
		t.Fatalf("audience: %d", got.Status)
	}
	// A regular account posts to its followers.
	if got := e.postStory(t, kiki, e.upload(t, kiki, "story", 0), "followers"); got.Status != 201 {
		t.Fatalf("any signed-in account posts a story: %d %s", got.Status, got.Raw)
	}

	// Length and overlay.
	long := e.upload(t, ada, "story", 16_000)
	if got := e.postStory(t, ada, long, ""); got.Status != 422 || got.errCode(t) != "video_too_long" {
		t.Fatalf("a 16 s clip: %d %s", got.Status, got.Raw)
	}
	photo := e.upload(t, ada, "story", 0)
	over := e.call(t, ada, "POST", "/api/v1/stories", map[string]any{"media_id": photo, "text_overlay": strings.Repeat("x", 81)})
	if over.Status != 422 {
		t.Fatalf("an 81 character overlay: %d", over.Status)
	}
	if got := e.call(t, ada, "POST", "/api/v1/stories", map[string]any{"media_id": photo, "text_overlay": "New in", "look_post_id": "7d0f3d6e-0000-4000-8000-000000000000"}); got.Status != 422 {
		t.Fatalf("a look that does not exist: %d", got.Status)
	}
	if got := e.call(t, ada, "POST", "/api/v1/stories", map[string]any{"media_id": photo, "text_overlay": "New in"}); got.Status != 201 || got.json(t)["text_overlay"] != "New in" {
		t.Fatalf("overlay: %d %s", got.Status, got.Raw)
	}
	// Media must be the caller's, for a story, and unused.
	if got := e.postStory(t, kiki, photo, ""); got.Status != 422 {
		t.Fatalf("someone else's media: %d", got.Status)
	}
	if got := e.postStory(t, ada, photo, ""); got.Status != 422 {
		t.Fatalf("media already used: %d", got.Status)
	}
	if got := e.call(t, ada, "POST", "/api/v1/stories", map[string]any{"media_id": "nope"}); got.Status != 422 {
		t.Fatalf("a bad media id: %d", got.Status)
	}
	if got := e.call(t, ada, "POST", "/api/v1/stories", "not json"); got.Status != 422 {
		t.Fatalf("a bad body: %d", got.Status)
	}
}

func TestStoryCapIsThirtyInARollingDay(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	for i := 0; i < 29; i++ {
		e.exec(t, `INSERT INTO story_item (author_id, object_key, kind, width, height, created_at, expires_at)
			VALUES ($1, 'k', 'photo', 1, 1, now() - interval '2 hours', now() + interval '22 hours')`, ada.AccountID)
	}
	if got := e.postStory(t, ada, e.upload(t, ada, "story", 0), ""); got.Status != 201 {
		t.Fatalf("the 30th: %d %s", got.Status, got.Raw)
	}
	got := e.postStory(t, ada, e.upload(t, ada, "story", 0), "")
	if got.Status != 429 || got.errCode(t) != "rate_limited" || got.Header.Get("Retry-After") == "" {
		t.Fatalf("the 31st: %d %s", got.Status, got.Raw)
	}
	// Removing one does not make room; one leaving the window does.
	e.exec(t, `UPDATE story_item SET deleted_at = now() WHERE id = (SELECT id FROM story_item WHERE author_id = $1 LIMIT 1)`, ada.AccountID)
	if got := e.postStory(t, ada, e.upload(t, ada, "story", 0), ""); got.Status != 429 {
		t.Fatalf("a deleted story still counts: %d", got.Status)
	}
	e.exec(t, `UPDATE story_item SET created_at = now() - interval '23 hours 59 minutes', expires_at = now() + interval '1 minute'
		WHERE id = (SELECT id FROM story_item WHERE author_id = $1 ORDER BY created_at LIMIT 1)`, ada.AccountID)
	e.exec(t, `UPDATE story_item SET created_at = now() - interval '25 hours', expires_at = now() - interval '1 hour'
		WHERE id = (SELECT id FROM story_item WHERE author_id = $1 ORDER BY created_at LIMIT 1)`, ada.AccountID)
	if got := e.postStory(t, ada, e.upload(t, ada, "story", 0), ""); got.Status != 201 {
		t.Fatalf("after one left the window: %d %s", got.Status, got.Raw)
	}
}

func TestExpiredStoriesAreInvisibleAndPurged(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	kiki := e.user(t, "kiki")
	e.follow(t, kiki, ada)
	id := e.story(t, ada, "followers", 0)
	e.call(t, kiki, "POST", "/api/v1/stories/views", map[string]any{"ids": []string{id}})
	// 24 hours and a minute old: invisible the second it expires.
	e.exec(t, `UPDATE story_item SET created_at = now() - interval '24 hours 1 minute', expires_at = now() - interval '1 minute' WHERE id = $1`, id)
	if got := e.call(t, kiki, "GET", "/api/v1/profiles/"+ada.Username+"/stories", nil); got.Status != 404 {
		t.Fatalf("profile: %d", got.Status)
	}
	if got := e.call(t, ada, "GET", "/api/v1/profiles/"+ada.Username+"/stories", nil); got.Status != 404 {
		t.Fatalf("the author's own: %d", got.Status)
	}
	if got := e.call(t, kiki, "GET", "/api/v1/stories/tray", nil).items(t); len(got) != 0 {
		t.Fatalf("tray: %v", got)
	}
	if got := e.call(t, ada, "GET", "/api/v1/stories/"+id+"/viewers", nil); got.Status != 404 {
		t.Fatalf("an expired story has no viewer list: %d", got.Status)
	}
	if got := e.call(t, kiki, "POST", "/api/v1/stories/"+id+"/reply", map[string]any{"body": "late"}); got.Status != 410 || got.errCode(t) != "story_expired" {
		t.Fatalf("reply to an expired story: %d %s", got.Status, got.Raw)
	}
	// The purge keeps it for an hour past expiry, then removes row, views and object.
	if err := e.sweeper().Stories(context.Background()); err != nil {
		t.Fatal(err)
	}
	if n := e.scalar(t, `SELECT count(*) FROM story_item WHERE id = $1`, id); n != 1 {
		t.Fatal("not purged before expires_at + 1 h")
	}
	e.exec(t, `UPDATE story_item SET created_at = now() - interval '26 hours', expires_at = now() - interval '2 hours' WHERE id = $1`, id)
	if err := e.sweeper().Stories(context.Background()); err != nil {
		t.Fatal(err)
	}
	if n := e.scalar(t, `SELECT count(*) FROM story_item WHERE id = $1`, id) + e.scalar(t, `SELECT count(*) FROM story_view`); n != 0 {
		t.Fatalf("purged with its views: %d", n)
	}
	for k := range e.store.objects {
		if strings.Contains(k, "/media/stories/") {
			t.Fatalf("the object %s survived the purge", k)
		}
	}
}

func TestStoryVisibilityNegatives(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	e.adult(t, ada)
	fan := e.user(t, "fan")
	blocked := e.user(t, "blocked")
	blocker := e.user(t, "blocker")
	other := e.user(t, "other")
	for _, u := range []*service.Principal{fan, blocked, blocker, other} {
		e.follow(t, u, ada)
	}
	id := e.story(t, ada, "everyone", 0)
	open := func(who *service.Principal) int {
		return e.call(t, who, "GET", "/api/v1/profiles/"+ada.Username+"/stories", nil).Status
	}
	if open(fan) != 200 {
		t.Fatal("a follower sees an everyone story")
	}
	// Blocked either way: no profile, no tray, no view counted, no reply.
	e.block(t, ada, blocked)
	e.block(t, blocker, ada)
	for name, who := range map[string]*service.Principal{"the author blocked them": blocked, "they blocked the author": blocker} {
		if got := open(who); got != 404 {
			t.Fatalf("%s: profile %d", name, got)
		}
		if tray := e.call(t, who, "GET", "/api/v1/stories/tray", nil).items(t); len(tray) != 0 {
			t.Fatalf("%s: tray %v", name, tray)
		}
		e.call(t, who, "POST", "/api/v1/stories/views", map[string]any{"ids": []string{id}})
		if got := e.call(t, who, "POST", "/api/v1/stories/"+id+"/reply", map[string]any{"reaction": "fire"}); got.Status != 409 || got.errCode(t) != "messaging_unavailable" {
			t.Fatalf("%s: reply %d %s", name, got.Status, got.Raw)
		}
	}
	if n := e.scalar(t, `SELECT view_count FROM story_item WHERE id = $1`, id); n != 0 {
		t.Fatalf("a blocked account's view is not counted: %d", n)
	}
	// A viewer who is blocked afterwards drops out of the author's list.
	e.call(t, other, "POST", "/api/v1/stories/views", map[string]any{"ids": []string{id}})
	e.call(t, fan, "POST", "/api/v1/stories/views", map[string]any{"ids": []string{id}})
	e.block(t, ada, fan)
	if got := e.call(t, ada, "GET", "/api/v1/stories/"+id+"/viewers", nil).items(t); len(got) != 1 || got[0]["account"].(map[string]any)["username"] != other.Username {
		t.Fatalf("viewers after a block: %v", got)
	}
	// Suspended authors and stories hidden for review disappear for others; the author sees Under review.
	e.exec(t, `UPDATE story_item SET hidden_by_moderation = true WHERE id = $1`, id)
	if got := open(other); got != 404 {
		t.Fatalf("a story under review is hidden: %d", got)
	}
	if mine := e.call(t, ada, "GET", "/api/v1/profiles/"+ada.Username+"/stories", nil).items(t); len(mine) != 1 || mine[0]["under_review"] != true {
		t.Fatalf("the author sees Under review: %v", mine)
	}
	e.exec(t, `UPDATE story_item SET hidden_by_moderation = false WHERE id = $1`, id)
	if open(other) != 200 {
		t.Fatal("visible again")
	}
	e.exec(t, `UPDATE account SET suspended_at = now() WHERE id = $1`, ada.AccountID)
	if got := open(other); got != 404 {
		t.Fatalf("a suspended author: %d", got)
	}
	if tray := e.call(t, other, "GET", "/api/v1/stories/tray", nil).items(t); len(tray) != 0 {
		t.Fatalf("a suspended author's tray ring: %v", tray)
	}
}

func TestStoryRepliesAreDirectMessages(t *testing.T) {
	e := srSetup(t)
	ctx := context.Background()
	ada := e.designer(t, "ada")
	e.adult(t, ada)
	kiki := e.user(t, "kiki")
	e.follow(t, kiki, ada)
	id := e.story(t, ada, "followers", 0)

	// kiki is not followed by ada, so the reply lands in ada's Requests: no
	// notification, and one message until it is accepted.
	got := e.call(t, kiki, "POST", "/api/v1/stories/"+id+"/reply", map[string]any{"body": "That kaftan!", "reaction": "love"})
	if got.Status != 201 {
		t.Fatalf("reply: %d %s", got.Status, got.Raw)
	}
	m := got.json(t)
	ref := m["shared_ref"].(map[string]any)
	if m["kind"] != "story_reply" || m["body"] != "That kaftan!" || m["reaction"] != "love" || ref["type"] != "story" || ref["id"] != id ||
		m["sender"].(map[string]any)["username"] != kiki.Username || m["deleted"] != false {
		t.Fatalf("message: %v", m)
	}
	if st := e.scalar(t, `SELECT count(*) FROM conversation_member WHERE conversation_id = $1 AND account_id = $2 AND state = 'requested'`, m["conversation_id"], ada.AccountID); st != 1 {
		t.Fatal("the author's side is the Requests folder")
	}
	if n := e.notices2(t, ada.AccountID, "story_reply"); n != 0 {
		t.Fatalf("a request never notifies: %d", n)
	}
	if again := e.call(t, kiki, "POST", "/api/v1/stories/"+id+"/reply", map[string]any{"body": "Hello?"}); again.Status != 409 || again.errCode(t) != "request_pending" {
		t.Fatalf("a second message before it is accepted: %d %s", again.Status, again.Raw)
	}
	// The author's viewer list reads the reaction and the reply.
	e.call(t, kiki, "POST", "/api/v1/stories/views", map[string]any{"ids": []string{id}})
	if v := e.call(t, ada, "GET", "/api/v1/stories/"+id+"/viewers", nil).items(t); len(v) != 1 || v[0]["reaction"] != "love" || v[0]["replied"] != true {
		t.Fatalf("viewers: %v", v)
	}

	// A designer the author follows reaches the main inbox, with a notification.
	bo := e.designer(t, "bo")
	e.follow(t, bo, ada)
	if err := e.s.SetFollow(ctx, ada, bo.Username, true); err != nil {
		t.Fatal(err)
	}
	if got := e.call(t, bo, "POST", "/api/v1/stories/"+id+"/reply", map[string]any{"reaction": "fire"}); got.Status != 201 || got.json(t)["body"] != nil {
		t.Fatalf("a reaction alone: %d %s", got.Status, got.Raw)
	}
	if n := e.notices2(t, ada.AccountID, "story_reply"); n != 1 {
		t.Fatalf("a followed sender notifies: %d", n)
	}
	if again := e.call(t, bo, "POST", "/api/v1/stories/"+id+"/reply", map[string]any{"body": "Second"}); again.Status != 201 {
		t.Fatalf("an active conversation takes more: %d %s", again.Status, again.Raw)
	}

	// Refusals: empty, unknown reaction, own story, a story one cannot see.
	for name, body := range map[string]any{"empty": map[string]any{}, "blank": map[string]any{"body": "  "}, "reaction": map[string]any{"reaction": "meh"},
		"long": map[string]any{"body": strings.Repeat("x", 1001)}} {
		if got := e.call(t, kiki, "POST", "/api/v1/stories/"+id+"/reply", body); got.Status != 422 {
			t.Fatalf("%s: %d %s", name, got.Status, got.Raw)
		}
	}
	if got := e.call(t, ada, "POST", "/api/v1/stories/"+id+"/reply", map[string]any{"body": "me"}); got.Status != 422 {
		t.Fatalf("own story: %d", got.Status)
	}
	stranger := e.user(t, "stranger")
	if got := e.call(t, stranger, "POST", "/api/v1/stories/"+id+"/reply", map[string]any{"body": "hi"}); got.Status != 404 {
		t.Fatalf("a followers-only story the sender cannot see: %d", got.Status)
	}
	if got := e.call(t, kiki, "POST", "/api/v1/stories/00000000-0000-4000-8000-000000000000/reply", map[string]any{"body": "hi"}); got.Status != 404 {
		t.Fatalf("no such story: %d", got.Status)
	}
	e.call(t, ada, "DELETE", "/api/v1/stories/"+id, nil)
	if got := e.call(t, bo, "POST", "/api/v1/stories/"+id+"/reply", map[string]any{"body": "gone"}); got.Status != 404 {
		t.Fatalf("a removed story: %d", got.Status)
	}
}

// Every reason a message cannot be sent answers the same code, so a block is never revealed;
// a mute or a decline answers as a request still waiting does (TestSecurity4StoryReplyShowsNoMuteOrDecline).
func TestStoryReplyRefusalsShareOneCode(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	id := e.story(t, ada, "followers", 0)
	cases := map[string]func(*service.Principal){
		"restricted sender": func(p *service.Principal) {
			e.exec(t, `UPDATE account SET messaging_restricted_until = now() + interval '7 days' WHERE id = $1`, p.AccountID)
		},
		"an adult writing to a minor who does not follow": func(p *service.Principal) { e.adult(t, p) },
		"blocked": func(p *service.Principal) { e.block(t, ada, p) },
	}
	n := 0
	for name, setup := range cases {
		n++
		sender := e.user(t, fmt.Sprintf("sender%d", n))
		e.follow(t, sender, ada)
		setup(sender)
		got := e.call(t, sender, "POST", "/api/v1/stories/"+id+"/reply", map[string]any{"body": "hi"})
		if got.Status != 409 || got.errCode(t) != "messaging_unavailable" {
			t.Fatalf("%s: %d %s", name, got.Status, got.Raw)
		}
	}
	// None of them left a conversation behind.
	if n := e.scalar(t, `SELECT count(*) FROM message`); n != 0 {
		t.Fatalf("refused replies left %d messages", n)
	}
}

func (e *srEnv) notices2(t *testing.T, accountID, kind string) (n int) {
	t.Helper()
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM notification WHERE account_id = $1 AND kind = $2`, accountID, kind).Scan(&n)
	})
	return n
}
