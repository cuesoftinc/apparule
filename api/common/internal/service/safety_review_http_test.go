package service_test

import (
	"net/http"
	"testing"
)

func TestOwnHiddenItemsReadAsUnderReviewForTheirOwnerOnly(t *testing.T) {
	e := srSetup(t)
	amara, mallory := e.designer(t, "amara"), e.user(t, "mallory")
	e.adult(t, amara)
	story := e.story(t, amara, "followers", 0)

	if r := e.call(t, amara, "GET", "/api/v1/me/under-review", nil); r.Status != 200 || len(r.items(t)) != 0 {
		t.Fatalf("nothing is held yet: %d %s", r.Status, r.Raw)
	}
	e.exec(t, `UPDATE story_item SET hidden_by_moderation = true WHERE id = $1`, story)

	r := e.call(t, amara, "GET", "/api/v1/me/under-review", nil)
	list := r.items(t)
	if r.Status != 200 || len(list) != 1 || list[0]["id"] != story || list[0]["kind"] != "story" {
		t.Fatalf("the hidden story is under review: %d %s", r.Status, r.Raw)
	}
	if list[0]["step"] != float64(2) || list[0]["steps"] != float64(4) || list[0]["thumb_url"] == nil {
		t.Fatalf("stage and picture: %v", list[0])
	}
	if one := e.call(t, amara, "GET", "/api/v1/me/under-review/"+story, nil); one.Status != 200 || one.json(t)["id"] != story {
		t.Fatalf("the owner reads one item: %d %s", one.Status, one.Raw)
	}
	if other := e.call(t, mallory, "GET", "/api/v1/me/under-review/"+story, nil); other.Status != http.StatusNotFound {
		t.Fatalf("a stranger reads nothing of it: %d %s", other.Status, other.Raw)
	}
	if r := e.call(t, mallory, "GET", "/api/v1/me/under-review", nil); len(r.items(t)) != 0 {
		t.Fatalf("a stranger's list is empty: %s", r.Raw)
	}
}

func TestAskForReviewOfAMessagingRestrictionIsFiledOnce(t *testing.T) {
	e := srSetup(t)
	amara := e.user(t, "amara")

	if r := e.call(t, amara, "POST", "/api/v1/me/restriction/review", nil); r.Status != 409 || r.errCode(t) != "not_restricted" {
		t.Fatalf("no restriction, nothing to review: %d %s", r.Status, r.Raw)
	}
	if me := e.call(t, amara, "GET", "/api/v1/me", nil).json(t); me["messaging_restricted_until"] != nil {
		t.Fatalf("an unrestricted account: %v", me["messaging_restricted_until"])
	}
	e.exec(t, `UPDATE account SET messaging_restricted_until = now() + interval '7 days' WHERE id = $1`, amara.AccountID)
	if me := e.call(t, amara, "GET", "/api/v1/me", nil).json(t); me["messaging_restricted_until"] == nil {
		t.Fatal("GET /me carries the restriction")
	}
	for i := 0; i < 2; i++ {
		r := e.call(t, amara, "POST", "/api/v1/me/restriction/review", nil)
		if r.Status != 200 || r.json(t)["status"] != "in_review" {
			t.Fatalf("ask %d: %d %s", i, r.Status, r.Raw)
		}
	}
	if n := e.scalar(t, `SELECT count(*) FROM report WHERE subject_kind = 'account' AND subject_id = $1 AND reason = 'appeal'`, amara.AccountID); n != 1 {
		t.Fatalf("one open appeal in the queue, got %d", n)
	}
	e.exec(t, `UPDATE account SET messaging_restricted_until = now() - interval '1 hour' WHERE id = $1`, amara.AccountID)
	if me := e.call(t, amara, "GET", "/api/v1/me", nil).json(t); me["messaging_restricted_until"] != nil {
		t.Fatalf("a lapsed restriction reads as none: %v", me["messaging_restricted_until"])
	}
}
