package service_test

import "testing"

// A client that shows a like, save, follow or comment before the server has
// answered may send the same wish again; none of them may count twice.
func TestRepeatedEngagementSendsMoveNoCountTwice(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	sam := g.person(t, "sam")
	rita := g.person(t, "rita")
	post := g.post(t, ada, "ankara dress", 2)

	each := func(method, path string, want int, label string) {
		t.Helper()
		for i := 0; i < 3; i++ {
			if st, body := g.call(t, sam, method, path, nil); st != 204 && st != 200 {
				t.Fatalf("%s repeat %d: %d %v", label, i, st, body)
			}
		}
	}
	counts := func() (like, save int) {
		return g.count(t, `SELECT like_count FROM post WHERE id = $1`, post), g.count(t, `SELECT save_count FROM post WHERE id = $1`, post)
	}

	each("POST", "/posts/"+post+"/like", 1, "like")
	each("POST", "/posts/"+post+"/save", 1, "save")
	if like, save := counts(); like != 1 || save != 1 {
		t.Fatalf("three repeated likes and saves count once: like %d save %d", like, save)
	}
	g.call(t, rita, "POST", "/posts/"+post+"/like", nil)
	if like, _ := counts(); like != 2 {
		t.Fatalf("another account's like still counts: %d", like)
	}
	each("DELETE", "/posts/"+post+"/like", 0, "unlike")
	each("DELETE", "/posts/"+post+"/save", 0, "unsave")
	if like, save := counts(); like != 1 || save != 0 {
		t.Fatalf("repeated unlikes and unsaves move the count once: like %d save %d", like, save)
	}

	// like, unlike, like in any order settles on the last wish.
	for _, m := range []string{"POST", "DELETE", "POST", "POST", "DELETE", "DELETE", "POST"} {
		g.call(t, sam, m, "/posts/"+post+"/like", nil)
	}
	if like, _ := counts(); like != 2 {
		t.Fatalf("a run of likes and unlikes ends on the last one: %d", like)
	}
	if n := g.count(t, `SELECT count(*) FROM post_like WHERE post_id = $1`, post); n != 2 {
		t.Fatalf("the like rows agree with the count: %d", n)
	}

	each("POST", "/posts/"+post+"/repost", 1, "repost")
	if n := g.count(t, `SELECT count(*) FROM repost WHERE post_id = $1`, post); n != 1 {
		t.Fatalf("a repeated repost stores one row: %d", n)
	}
	if n := g.count(t, `SELECT repost_count FROM post WHERE id = $1`, post); n != 1 {
		t.Fatalf("a repeated repost counts once: %d", n)
	}

	each("POST", "/follows/"+ada.Username, 1, "follow")
	if n := g.count(t, `SELECT count(*) FROM follow WHERE follower_id = $1 AND designer_id = $2`, sam.AccountID, *ada.DesignerID); n != 1 {
		t.Fatalf("a repeated follow stores one edge: %d", n)
	}
	each("DELETE", "/follows/"+ada.Username, 0, "unfollow")
	if n := g.count(t, `SELECT count(*) FROM follow WHERE follower_id = $1`, sam.AccountID); n != 0 {
		t.Fatalf("a repeated unfollow leaves none: %d", n)
	}

	st, c := g.call(t, ada, "POST", "/posts/"+post+"/comments", map[string]any{"body": "thanks"})
	if st != 201 {
		t.Fatalf("comment: %d %v", st, c)
	}
	cid := c["id"].(string)
	for i := 0; i < 3; i++ {
		if st, body := g.call(t, sam, "POST", "/comments/"+cid+"/like", nil); st != 200 || body["like_count"] != float64(1) {
			t.Fatalf("comment like repeat %d: %d %v", i, st, body)
		}
	}
	for i := 0; i < 3; i++ {
		if st, body := g.call(t, sam, "DELETE", "/comments/"+cid+"/like", nil); st != 200 || body["like_count"] != float64(0) {
			t.Fatalf("comment unlike repeat %d: %d %v", i, st, body)
		}
	}
}

func TestRepeatedCommentSendWithOneKeyPostsOnce(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	sam := g.person(t, "sam")
	post := g.post(t, ada, "ankara dress", 2)
	key := map[string]string{"Idempotency-Key": "send-1"}

	var first string
	for i := 0; i < 3; i++ {
		st, body := g.callWith(t, sam, "POST", "/posts/"+post+"/comments", map[string]any{"body": "does it come in blue?"}, key)
		if st != 201 {
			t.Fatalf("send %d: %d %v", i, st, body)
		}
		id, _ := body["id"].(string)
		if i == 0 {
			first = id
		} else if id != first {
			t.Fatalf("a retried send returns the first comment: %s then %s", first, id)
		}
	}
	if n := g.count(t, `SELECT comment_count FROM post WHERE id = $1`, post); n != 1 {
		t.Fatalf("one key counts one comment: %d", n)
	}
	if n := g.count(t, `SELECT count(*) FROM comment WHERE post_id = $1`, post); n != 1 {
		t.Fatalf("one key stores one comment: %d", n)
	}
	if n := g.count(t, `SELECT count(*) FROM notification WHERE account_id = $1 AND kind = 'comment'`, ada.AccountID); n != 1 {
		t.Fatalf("one key notifies the author once: %d", n)
	}

	g.callWith(t, sam, "POST", "/posts/"+post+"/comments", map[string]any{"body": "and in red?"}, map[string]string{"Idempotency-Key": "send-2"})
	g.call(t, sam, "POST", "/posts/"+post+"/comments", map[string]any{"body": "no key, own comment"})
	g.call(t, sam, "POST", "/posts/"+post+"/comments", map[string]any{"body": "no key, own comment"})
	if n := g.count(t, `SELECT comment_count FROM post WHERE id = $1`, post); n != 4 {
		t.Fatalf("another key and keyless sends each count: %d", n)
	}
}
