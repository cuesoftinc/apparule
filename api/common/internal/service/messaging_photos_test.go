package service_test

import (
	"context"
	"fmt"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// uploadPhotos reserves one ticket for count photos and fills its batch as the upload service does.
func (c *chat) uploadPhotos(t *testing.T, u *chatUser, conv string, count int) []string {
	t.Helper()
	status, batch := c.do(t, u, "POST", "/conversations/"+conv+"/attachments/tickets", map[string]any{"count": count})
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

func TestOneMessageCarriesSeveralPhotos(t *testing.T) {
	c := newChat(t)
	amara, kiki, mallory := c.designer(t, "amara"), c.user(t, "kiki"), c.user(t, "mallory")
	c.follow(t, kiki, amara)
	conv := c.open(t, amara, kiki, "hello")
	ids := c.uploadPhotos(t, amara, conv, 3)

	if status, out := c.do(t, amara, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "image", "media_ids": []string{ids[0], ids[0]}}); status != 422 {
		t.Fatalf("one photo twice: %d %v", status, out)
	}
	status, msg := c.do(t, amara, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "image", "media_ids": ids, "body": "three fabrics"}, "Idempotency-Key", "multi-1")
	atts, _ := msg["attachments"].([]any)
	if status != 201 || len(atts) != 3 || !strings.HasPrefix(str(msg, "image_url"), "https://signed.test/") {
		t.Fatalf("send three photos: %d %v", status, msg)
	}
	for i, a := range atts {
		got := a.(map[string]any)
		if str(got, "id") != ids[i] || !strings.Contains(str(got, "url"), "/messages/"+conv+"/"+ids[i]) {
			t.Fatalf("photo %d out of order or unsigned: %v", i, got)
		}
	}
	if status, again := c.do(t, amara, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "image", "media_ids": ids, "body": "three fabrics"}, "Idempotency-Key", "multi-1"); status != 201 || str(again, "id") != str(msg, "id") {
		t.Fatalf("a repeated send: %d %v", status, again)
	}
	if status, _ := c.do(t, amara, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "image", "media_ids": ids[:2], "body": "three fabrics"}, "Idempotency-Key", "multi-1"); status != 409 {
		t.Fatalf("the key reused with fewer photos: %d", status)
	}

	// A member sees every photo; a stranger sees the conversation and its photos not at all.
	_, got := c.do(t, kiki, "GET", "/conversations/"+conv+"/messages?limit=1", nil)
	if a, _ := items(t, got)[0]["attachments"].([]any); len(a) != 3 {
		t.Fatalf("the recipient sees the photos: %v", got)
	}
	if status, _ := c.do(t, mallory, "GET", "/conversations/"+conv+"/messages", nil); status != 404 {
		t.Fatalf("a stranger reads the conversation: %d", status)
	}
	if n := c.asAccountCount(t, mallory, `SELECT count(*) FROM message_attachment`); n != 0 {
		t.Fatalf("row-level security shows a stranger %d attachment rows", n)
	}
	if n := c.asAccountCount(t, kiki, `SELECT count(*) FROM message_attachment`); n != 3 {
		t.Fatalf("a member sees %d attachment rows", n)
	}

	// Deleting the message erases every photo and its object.
	if status, _ := c.do(t, amara, "DELETE", "/conversations/"+conv+"/messages/"+str(msg, "id"), nil); status != 204 {
		t.Fatal("delete the photo message")
	}
	for _, id := range ids {
		if _, ok := c.store.objects[fmt.Sprintf("apparule/test/messages/%s/%s.jpg", conv, id)]; ok {
			t.Fatalf("photo %s outlived its message", id)
		}
	}
	var left int
	c.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM message_attachment`).Scan(&left)
	})
	if left != 0 {
		t.Fatalf("%d attachment rows outlived the message", left)
	}
	_, got = c.do(t, kiki, "GET", "/conversations/"+conv+"/messages?limit=1", nil)
	if m := items(t, got)[0]; m["attachments"] != nil || m["image_url"] != nil || m["deleted"] != true {
		t.Fatalf("the erased message still shows photos: %v", m)
	}
}

func TestReplyCarriesTheQuotedMessage(t *testing.T) {
	c := newChat(t)
	amara, kiki := c.designer(t, "amara"), c.user(t, "kiki")
	c.follow(t, kiki, amara)
	conv := c.open(t, amara, kiki, "hello")
	status, first := c.do(t, amara, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "text", "body": strings.Repeat("a", 200)})
	if status != 201 {
		t.Fatalf("first: %d %v", status, first)
	}
	status, reply := c.do(t, kiki, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "text", "body": "yes please", "reply_to_id": str(first, "id")})
	quote, _ := reply["reply_to"].(map[string]any)
	if status != 201 || str(reply, "reply_to_id") != str(first, "id") || str(quote, "id") != str(first, "id") ||
		len([]rune(str(quote, "preview"))) != 121 || quote["sender"] == nil {
		t.Fatalf("reply: %d %v", status, reply)
	}
	_, got := c.do(t, amara, "GET", "/conversations/"+conv+"/messages?limit=1", nil)
	if q, _ := items(t, got)[0]["reply_to"].(map[string]any); str(q, "id") != str(first, "id") {
		t.Fatalf("the quote on a read: %v", got)
	}
	nneka := c.user(t, "nneka")
	other := c.open(t, amara, nneka, "hi")
	c.do(t, nneka, "POST", "/conversations/"+other+"/accept", nil)
	if status, out := c.do(t, kiki, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "text", "body": "x", "reply_to_id": "00000000-0000-4000-8000-0000000000ab"}); status != 422 {
		t.Fatalf("a reply to nothing: %d %v", status, out)
	}
	status, oneMore := c.do(t, amara, "POST", "/conversations/"+other+"/messages", map[string]any{"kind": "text", "body": "elsewhere"})
	if status != 201 {
		t.Fatalf("a message in another conversation: %d %v", status, oneMore)
	}
	if status, out := c.do(t, kiki, "POST", "/conversations/"+conv+"/messages", map[string]any{"kind": "text", "body": "x", "reply_to_id": str(oneMore, "id")}); status != 422 {
		t.Fatalf("a reply quoting another conversation: %d %v", status, out)
	}
	// Once the original is deleted the quote reads as deleted and shows no words.
	c.do(t, amara, "DELETE", "/conversations/"+conv+"/messages/"+str(first, "id"), nil)
	_, got = c.do(t, kiki, "GET", "/conversations/"+conv+"/messages?limit=1", nil)
	if q, _ := items(t, got)[0]["reply_to"].(map[string]any); q["deleted"] != true || str(q, "preview") != "" {
		t.Fatalf("the quote of a deleted message: %v", got)
	}
}
