package service_test

import "testing"

func TestCommentRepliesLikesAndShares(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	sam := g.person(t, "sam")
	rita := g.person(t, "rita")
	post := g.post(t, ada, "ankara dress", 2)
	other := g.post(t, ada, "second look", 3)

	st, top := g.call(t, sam, "POST", "/posts/"+post+"/comments", map[string]any{"body": "does it come in my size?"})
	if st != 201 || top["parent_id"] != nil {
		t.Fatalf("a top-level comment has no parent: %d %v", st, top)
	}
	topID := top["id"].(string)
	st, reply := g.call(t, ada, "POST", "/posts/"+post+"/comments", map[string]any{"body": "@sam yes, send your measurements", "parent_id": topID})
	if st != 201 || reply["parent_id"] != topID {
		t.Fatalf("a reply names its parent: %d %v", st, reply)
	}
	st, deep := g.call(t, sam, "POST", "/posts/"+post+"/comments", map[string]any{"body": "sending now", "parent_id": reply["id"]})
	if st != 201 || deep["parent_id"] != topID {
		t.Fatalf("a reply to a reply is stored under the top-level comment: %d %v", st, deep)
	}
	if st, _ = g.call(t, sam, "POST", "/posts/"+other+"/comments", map[string]any{"body": "wrong post", "parent_id": topID}); st != 404 {
		t.Fatalf("a parent on another post is not found: %d", st)
	}
	if n := g.count(t, `SELECT comment_count FROM post WHERE id = $1`, post); n != 3 {
		t.Fatalf("comment_count counts replies: %d", n)
	}

	st, liked := g.call(t, rita, "POST", "/comments/"+topID+"/like", nil)
	if st != 200 || liked["liked"] != true || liked["like_count"] != float64(1) {
		t.Fatalf("like: %d %v", st, liked)
	}
	if st, liked = g.call(t, rita, "POST", "/comments/"+topID+"/like", nil); st != 200 || liked["like_count"] != float64(1) {
		t.Fatalf("a second like changes nothing: %d %v", st, liked)
	}
	st, list := g.call(t, rita, "GET", "/posts/"+post+"/comments", nil)
	items := glueItems(t, list)
	if st != 200 || len(items) != 3 || items[0]["liked"] != true || items[0]["like_count"] != float64(1) || items[1]["parent_id"] != topID || items[1]["liked"] != false {
		t.Fatalf("the list carries parent_id, like_count and the caller's like: %d %v", st, items)
	}
	if st, liked = g.call(t, rita, "DELETE", "/comments/"+topID+"/like", nil); st != 200 || liked["liked"] != false || liked["like_count"] != float64(0) {
		t.Fatalf("unlike: %d %v", st, liked)
	}
	if st, _ = g.call(t, rita, "POST", "/comments/00000000-0000-4000-8000-000000000000/like", nil); st != 404 {
		t.Fatalf("a missing comment: %d", st)
	}
	if st, _ = g.call(t, nil, "POST", "/comments/"+topID+"/like", nil); st != 401 {
		t.Fatalf("no session: %d", st)
	}

	st, shared := g.call(t, rita, "POST", "/posts/"+post+"/share", nil)
	if st != 200 || shared["share_count"] != float64(1) {
		t.Fatalf("share: %d %v", st, shared)
	}
	g.call(t, sam, "POST", "/posts/"+post+"/share", nil)
	if st, _ = g.call(t, rita, "POST", "/posts/"+post+"/repost", nil); st != 200 {
		t.Fatalf("repost: %d", st)
	}
	st, got := g.call(t, rita, "GET", "/posts/"+post, nil)
	if st != 200 || got["share_count"] != float64(2) || got["repost_count"] != float64(1) || got["reposted"] != true || got["kind"] != "image" {
		t.Fatalf("a post carries share_count, repost_count and the caller's repost: %d %v", st, got)
	}
}
