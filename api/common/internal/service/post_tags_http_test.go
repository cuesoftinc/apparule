package service_test

import (
	"fmt"
	"testing"
)

func TestTaggedTabListsNewestTagFirstAndHidesWhatTheViewerCannotSee(t *testing.T) {
	g := glueSetup(t)
	viewer, model := g.person(t, "viewer"), g.person(t, "model")
	ada, bola := g.maker(t, "ada"), g.maker(t, "bola")
	var posts []string
	for i := 0; i < 4; i++ {
		id := g.post(t, ada, fmt.Sprintf("look %d", i), float64(10+i))
		posts = append(posts, id)
		g.exec(t, `INSERT INTO post_tag (post_id, account_id, created_at) VALUES ($1, $2, now() - make_interval(mins => $3))`, id, model.AccountID, 50-i*10)
	}
	st, page := g.call(t, viewer, "GET", "/profiles/"+model.Username+"/tagged?limit=3", nil)
	got := glueItems(t, page)
	if st != 200 || len(got) != 3 || got[0]["id"] != posts[3] || got[2]["id"] != posts[1] || page["next_cursor"] == nil {
		t.Fatalf("page 1: %d %v", st, glueIDs(got))
	}
	_, page = g.call(t, viewer, "GET", "/profiles/"+model.Username+"/tagged?limit=3&cursor="+page["next_cursor"].(string), nil)
	if rest := glueItems(t, page); len(rest) != 1 || rest[0]["id"] != posts[0] {
		t.Fatalf("page 2: %v", glueIDs(rest))
	}

	g.exec(t, `UPDATE post SET hidden_at = now() WHERE id = $1`, posts[3])
	if _, page = g.call(t, viewer, "GET", "/profiles/"+model.Username+"/tagged", nil); len(glueItems(t, page)) != 3 {
		t.Fatalf("a hidden look still listed: %v", glueIDs(glueItems(t, page)))
	}
	g.call(t, viewer, "POST", "/blocks/"+ada.Username, nil)
	if _, page = g.call(t, viewer, "GET", "/profiles/"+model.Username+"/tagged", nil); len(glueItems(t, page)) != 0 {
		t.Fatalf("a blocked designer's looks must not show: %v", glueIDs(glueItems(t, page)))
	}
	if st, page := g.call(t, bola, "GET", "/profiles/"+bola.Username+"/tagged", nil); st != 200 || len(glueItems(t, page)) != 0 {
		t.Fatalf("an empty list, not null: %d %v", st, page)
	}
	if st, _ := g.call(t, viewer, "GET", "/profiles/nobody.here/tagged", nil); st != 404 {
		t.Fatalf("missing profile: %d", st)
	}
	g.call(t, model, "POST", "/blocks/"+viewer.Username, nil)
	if st, _ := g.call(t, viewer, "GET", "/profiles/"+model.Username+"/tagged", nil); st != 404 {
		t.Fatalf("a profile that blocked the viewer: %d", st)
	}

	// The tagged account takes its own tag off; nobody else can.
	if st, _ := g.call(t, ada, "DELETE", "/posts/"+posts[0]+"/tags/me", nil); st != 404 {
		t.Fatalf("an untagged account has no tag to remove: %d", st)
	}
	if st, _ := g.call(t, model, "DELETE", "/posts/"+posts[0]+"/tags/me", nil); st != 204 {
		t.Fatalf("remove own tag: %d", st)
	}
	if n := g.count(t, `SELECT count(*) FROM post_tag WHERE post_id = $1`, posts[0]); n != 0 {
		t.Fatalf("tag still stored: %d", n)
	}
}

func TestADesignerTagsAccountsWhenPosting(t *testing.T) {
	e := srSetup(t)
	amara, kiki, mallory := e.designer(t, "amara"), e.user(t, "kiki"), e.user(t, "mallory")
	e.block(t, amara, mallory)
	post := func(tagged ...string) srReply {
		return e.call(t, amara, "POST", "/api/v1/posts", map[string]any{"caption": "Ivory set", "tagged": tagged,
			"media": []any{map[string]any{"media_id": e.upload2(t, amara)}}})
	}
	if r := post("@"+kiki.Username, kiki.Username, amara.Username, mallory.Username); r.Status != 201 {
		t.Fatalf("post with tags: %d %s", r.Status, r.Raw)
	}
	if n := e.scalar(t, `SELECT count(*) FROM post_tag`); n != 1 {
		t.Fatalf("kiki tagged once; herself and a blocked account left out: %d", n)
	}
	if r := post("no.such.person"); r.Status != 422 {
		t.Fatalf("an unknown username: %d %s", r.Status, r.Raw)
	}
	many := make([]string, 11)
	for i := range many {
		many[i] = fmt.Sprintf("name%d", i)
	}
	if r := post(many...); r.Status != 422 {
		t.Fatalf("more than ten tags: %d %s", r.Status, r.Raw)
	}
}
