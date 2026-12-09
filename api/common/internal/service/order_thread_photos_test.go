package service_test

import (
	"context"
	"fmt"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// uploadOrderPhotos reserves one ticket of the order's thread for count photos
// and fills its batch as the upload service does.
func (c *chat) uploadOrderPhotos(t *testing.T, u *chatUser, order string, count int) []string {
	t.Helper()
	status, batch := c.do(t, u, "POST", "/requests/"+order+"/attachments/tickets", map[string]any{"count": count})
	if status != 201 {
		t.Fatalf("ticket for %d photos: %d %v", count, status, batch)
	}
	rows := make([]repository.MediaRow, count)
	for i := range rows {
		key := fmt.Sprintf("apparule/test/tmp/attachment/%s/%d.jpg", str(batch, "id"), i)
		c.store.objects[key] = []byte("img")
		rows[i] = repository.MediaRow{AccountID: u.AccountID, Kind: "attachment", Key: key, Width: 100, Height: 100, Size: 3}
	}
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := repository.FillMediaBatch(ctx, tx, str(batch, "id"), rows)
		return err
	})
	var ids []string
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		r, err := tx.Query(ctx, `SELECT id::text FROM media WHERE batch_id = $1 ORDER BY position`, str(batch, "id"))
		if err != nil {
			return err
		}
		defer r.Close()
		for r.Next() {
			var id string
			if err := r.Scan(&id); err != nil {
				return err
			}
			ids = append(ids, id)
		}
		return r.Err()
	})
	return ids
}

// An order thread message carries up to ten photos through the chat's own
// gate, and quotes an earlier message of the same thread.
func TestOrderThreadCarriesPhotosAndReplies(t *testing.T) {
	c := newChat(t)
	kiki, amara, mallory := c.user(t, "kiki"), c.designer(t, "amara"), c.user(t, "mallory")
	order := c.order(t, kiki, amara, "requested")
	path := "/requests/" + order + "/messages"

	// Text still works, and an empty message is still refused.
	status, first := c.do(t, kiki, "POST", path, map[string]any{"body": "Can you do ivory?"})
	if status != 201 || first["reply_to"] != nil {
		t.Fatalf("text: %d %v", status, first)
	}
	if status, _ := c.do(t, kiki, "POST", path, map[string]any{"body": "  "}); status != 422 {
		t.Fatalf("an empty message: %d", status)
	}

	// The same caps as a chat: ten photos at most, each named once, and a ticket for eleven is refused.
	if status, _ := c.do(t, kiki, "POST", "/requests/"+order+"/attachments/tickets", map[string]any{"count": 11}); status != 422 {
		t.Fatalf("a ticket for eleven photos: %d", status)
	}
	ids := c.uploadOrderPhotos(t, kiki, order, 3)
	if status, out := c.do(t, kiki, "POST", path, map[string]any{"media_ids": []string{ids[0], ids[0]}}); status != 422 {
		t.Fatalf("one photo twice: %d %v", status, out)
	}
	// The designer cannot post the customer's uploads.
	if status, _ := c.do(t, amara, "POST", path, map[string]any{"media_ids": ids}); status != 422 {
		t.Fatalf("another party's photos: %d", status)
	}
	status, photos := c.do(t, kiki, "POST", path, map[string]any{"media_ids": ids, "reply_to_id": str(first, "id")})
	atts, _ := photos["attachments"].([]any)
	if status != 201 || len(atts) != 3 || !strings.HasPrefix(str(photos, "image_url"), "https://signed.test/") || photos["body"] != "" {
		t.Fatalf("three photos: %d %v", status, photos)
	}
	for i, a := range atts {
		got := a.(map[string]any)
		if str(got, "id") != ids[i] || !strings.Contains(str(got, "url"), "/attachments/"+order+"/"+ids[i]) {
			t.Fatalf("photo %d out of order or unsigned: %v", i, got)
		}
	}
	quote, _ := photos["reply_to"].(map[string]any)
	if str(quote, "id") != str(first, "id") || str(quote, "preview") != "Can you do ivory?" || str(quote, "kind") != "text" {
		t.Fatalf("the quote: %v", photos["reply_to"])
	}
	if status, _ := c.do(t, kiki, "POST", path, map[string]any{"media_ids": ids}); status != 422 {
		t.Fatalf("photos already posted: %d", status)
	}
	for _, id := range ids {
		if _, ok := c.store.objects[fmt.Sprintf("apparule/test/attachments/%s/%s.jpg", order, id)]; !ok {
			t.Fatalf("photo %s was not moved into the order", id)
		}
	}

	// The designer replies to the photos: the quote reads "3 photos" and names the customer.
	status, reply := c.do(t, amara, "POST", path, map[string]any{"body": "Lovely fabrics", "reply_to_id": str(photos, "id")})
	quote, _ = reply["reply_to"].(map[string]any)
	sender, _ := quote["sender"].(map[string]any)
	if status != 201 || str(quote, "preview") != "3 photos" || str(quote, "kind") != "image" || str(sender, "username") == "" {
		t.Fatalf("a reply to photos: %d %v", status, reply)
	}
	// A message of another thread is not quotable.
	other := c.order(t, kiki, amara, "requested")
	_, foreign := c.do(t, kiki, "POST", "/requests/"+other+"/messages", map[string]any{"body": "Another order"})
	if status, _ := c.do(t, kiki, "POST", path, map[string]any{"body": "x", "reply_to_id": str(foreign, "id")}); status != 422 {
		t.Fatalf("a quote from another thread: %d", status)
	}

	// Listing returns the photos and quotes; a stranger reads nothing, not even through the tables.
	_, listed := c.do(t, amara, "GET", path, nil)
	rows := items(t, listed)
	last := rows[len(rows)-1]
	if lq, _ := last["reply_to"].(map[string]any); str(lq, "preview") != "3 photos" {
		t.Fatalf("listed reply: %v", last)
	}
	var withPhotos int
	for _, r := range rows {
		if a, _ := r["attachments"].([]any); len(a) == 3 {
			withPhotos++
		}
	}
	if withPhotos != 1 {
		t.Fatalf("%d listed messages carry the photos", withPhotos)
	}
	if status, _ := c.do(t, mallory, "GET", path, nil); status != 404 {
		t.Fatalf("a stranger reads the thread: %d", status)
	}
	if n := c.asAccountCount(t, mallory, `SELECT count(*) FROM thread_message_attachment`); n != 0 {
		t.Fatalf("row-level security shows a stranger %d thread photo rows", n)
	}
	if n := c.asAccountCount(t, amara, `SELECT count(*) FROM thread_message_attachment`); n != 3 {
		t.Fatalf("a party sees %d thread photo rows", n)
	}
}

// A block closes the thread to photos, as it always did, and a reply stays text.
func TestOrderThreadPhotosStopWithABlock(t *testing.T) {
	c := newChat(t)
	kiki, amara := c.user(t, "kiki"), c.designer(t, "amara")
	order := c.order(t, kiki, amara, "requested")
	ids := c.uploadOrderPhotos(t, kiki, order, 1)
	c.sql(t, `INSERT INTO block (blocker_id, blocked_id) VALUES ($1, $2)`, amara.AccountID, kiki.AccountID)
	if status, _ := c.do(t, kiki, "POST", "/requests/"+order+"/messages", map[string]any{"media_ids": ids}); status != 403 {
		t.Fatalf("photos into a blocked thread: %d", status)
	}
	if status, _ := c.do(t, kiki, "POST", "/requests/"+order+"/messages", map[string]any{"body": "still text"}); status != 201 {
		t.Fatalf("text into a blocked thread: %d", status)
	}
}
