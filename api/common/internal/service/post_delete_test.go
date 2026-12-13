package service_test

import (
	"context"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// Deleting a post: only its author may, a repeat answers as the first did, the
// post's comments, likes and notifications go with it, and an order placed on it
// keeps its caption and picture and loses only its link.
func TestAuthorDeletesPostAndEverythingOnItGoes(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	bea := g.maker(t, "bea")
	sam := g.person(t, "sam")
	post := g.post(t, ada, "ankara dress", 2)
	other := g.post(t, ada, "second look", 3)
	g.postMedia(t, post)
	const thumb = "apparule/test/look.jpg"
	ctx := context.Background()
	if err := g.store.Put(ctx, thumb, []byte("jpg"), "image/jpeg"); err != nil {
		t.Fatal(err)
	}
	g.call(t, sam, "POST", "/posts/"+post+"/like", nil)
	g.comment(t, sam, post, "love it", nil)
	g.call(t, sam, "POST", "/posts/"+other+"/like", nil)
	if n := g.count(t, `SELECT count(*) FROM notification WHERE payload_ref = $1`, post); n != 2 {
		t.Fatalf("the author is told of the like and the comment: %d", n)
	}

	if st, _ := g.call(t, nil, "DELETE", "/posts/"+post, nil); st != 401 {
		t.Fatalf("signed out: %d", st)
	}
	if st, _ := g.call(t, bea, "DELETE", "/posts/"+post, nil); st != 403 {
		t.Fatalf("another designer may not delete: %d", st)
	}
	if st, _ := g.call(t, sam, "DELETE", "/posts/"+post, nil); st != 403 {
		t.Fatalf("a shopper may not delete: %d", st)
	}
	if n := g.count(t, `SELECT count(*) FROM post WHERE id = $1`, post); n != 1 {
		t.Fatalf("a refused delete leaves the post: %d", n)
	}

	// An order placed on the post, with its picture frozen at the post's first image.
	order := g.orderOn(t, post, sam, ada, thumb)

	for i := 0; i < 3; i++ {
		if st, b := g.call(t, ada, "DELETE", "/posts/"+post, nil); st != 204 {
			t.Fatalf("delete %d by the author answers 204: %d %v", i, st, b)
		}
	}
	for table, col := range map[string]string{"post": "id", "comment": "post_id", "post_like": "post_id", "post_media": "post_id"} {
		if n := g.count(t, `SELECT count(*) FROM `+table+` WHERE `+col+` = $1`, post); n != 0 {
			t.Fatalf("%s still holds the deleted post: %d", table, n)
		}
	}
	if n := g.count(t, `SELECT count(*) FROM notification WHERE payload_ref = $1`, post); n != 0 {
		t.Fatalf("the like and comment notifications go with the post: %d", n)
	}
	if n := g.count(t, `SELECT count(*) FROM post WHERE id = $1`, other); n != 1 {
		t.Fatalf("the author's other post stays: %d", n)
	}
	if n := g.count(t, `SELECT count(*) FROM notification WHERE payload_ref = $1`, other); n != 1 {
		t.Fatalf("notifications about other posts stay: %d", n)
	}
	if st, _ := g.call(t, sam, "GET", "/posts/"+post, nil); st != 404 {
		t.Fatalf("the deleted post reads not found: %d", st)
	}

	if n := g.count(t, `SELECT count(*) FROM request WHERE id = $1 AND post_id IS NULL AND post_caption = 'ankara dress' AND post_thumb_key = $2`, order, thumb); n != 1 {
		t.Fatalf("the order keeps its caption and picture and loses only its link: %d", n)
	}
	if _, err := g.store.Get(ctx, thumb); err != nil {
		t.Fatalf("the picture an order still shows is kept: %v", err)
	}
	if st, b := g.call(t, sam, "GET", "/requests/"+order, nil); st != 200 {
		t.Fatalf("the shopper still reads the order: %d %v", st, b)
	}
}

// A deleted post's pictures that nothing else shows are removed with it.
func TestDeletedPostPicturesNothingShowsAreRemoved(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	post := g.post(t, ada, "ankara dress", 2)
	g.postMedia(t, post)
	const key = "apparule/test/look.jpg"
	ctx := context.Background()
	if err := g.store.Put(ctx, key, []byte("jpg"), "image/jpeg"); err != nil {
		t.Fatal(err)
	}
	if st, _ := g.call(t, ada, "DELETE", "/posts/"+post, nil); st != 204 {
		t.Fatalf("delete: %d", st)
	}
	if _, err := g.store.Get(ctx, key); err == nil {
		t.Fatal("the picture of a deleted post stays in storage")
	}
}

// orderOn inserts a request on the post, frozen the way the service freezes it.
func (g *glue) orderOn(t *testing.T, post string, customer, designer *service.Principal, thumb string) string {
	t.Helper()
	var id string
	g.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `INSERT INTO request (post_id, post_caption, post_thumb_key, customer_account_id, designer_id, designer_account_id, currency, delivery, snapshot)
			VALUES ($1, 'ankara dress', $2, $3, $4, $5, 'NGN', '{}', '{}') RETURNING id`,
			post, thumb, customer.AccountID, *designer.DesignerID, designer.AccountID).Scan(&id)
	})
	return id
}
