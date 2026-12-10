package service_test

import (
	"net/http"
	"strings"
	"testing"

	"github.com/google/uuid"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// Staff read a disputed order, its snapshot and thread, and write into the
// thread; every read is kept, and anyone else is refused (flows/trust-safety.md).

func TestStaffReadAndWriteADisputedOrder(t *testing.T) {
	e := srSetup(t)
	staff, customer, designer := e.user(t, "ord-staff"), e.user(t, "ord-cust"), e.designer(t, "ord-des")
	other := e.user(t, "ord-other")
	e.exec(t, `UPDATE account SET is_staff = true WHERE id = $1`, staff.AccountID)
	disputed := insertPaymentOrder(t, e.env, customer, designer, "apr_ord1", "held", "disputed")
	e.exec(t, `UPDATE request SET dispute_reason = 'not_as_described' WHERE id = $1`, disputed)
	plain := insertPaymentOrder(t, e.env, customer, designer, "apr_ord2", "held", "delivered")
	closed := insertPaymentOrder(t, e.env, customer, designer, "apr_ord3", "released", "delivered")
	e.exec(t, `UPDATE request SET dispute_reason = 'other' WHERE id = $1`, closed)

	if r := e.call(t, customer, "POST", "/api/v1/requests/"+disputed+"/messages", map[string]any{"body": "The colours differ"}); r.Status != http.StatusCreated {
		t.Fatalf("the customer writes: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, designer, "POST", "/api/v1/requests/"+disputed+"/messages", map[string]any{"body": "They match the photos"}); r.Status != http.StatusCreated {
		t.Fatalf("the designer writes: %d %s", r.Status, r.Raw)
	}

	// Nobody but staff reads or writes through the staff routes.
	paths := []struct{ method, path string }{
		{"GET", "/api/v1/moderation/requests/" + disputed},
		{"GET", "/api/v1/moderation/requests/" + disputed + "/messages"},
		{"POST", "/api/v1/moderation/requests/" + disputed + "/messages"},
	}
	for _, who := range []*service.Principal{customer, designer, other} {
		for _, p := range paths {
			var body any
			if p.method == "POST" {
				body = map[string]any{"body": "hello"}
			}
			if r := e.call(t, who, p.method, p.path, body); r.Status != http.StatusForbidden || r.errCode(t) != "forbidden" {
				t.Fatalf("%s %s by a party or a stranger: %d %s", p.method, p.path, r.Status, r.Raw)
			}
		}
	}
	if got := e.scalar(t, `SELECT count(*) FROM staff_read_audit`); got != 0 {
		t.Fatalf("a refused read leaves no audit row: %d", got)
	}

	order := e.call(t, staff, "GET", "/api/v1/moderation/requests/"+disputed, nil)
	got := order.json(t)
	if order.Status != 200 || got["id"] != disputed || got["snapshot"] == nil || got["delivery"] == nil || got["status"] != "disputed" {
		t.Fatalf("staff read the order with its snapshot: %d %s", order.Status, order.Raw)
	}
	thread := e.call(t, staff, "GET", "/api/v1/moderation/requests/"+disputed+"/messages", nil).items(t)
	if len(thread) != 2 || thread[0]["body"] != "The colours differ" || thread[1]["body"] != "They match the photos" {
		t.Fatalf("staff read the thread, oldest first: %v", thread)
	}

	// An order with no dispute is not theirs to open; a resolved dispute can be read, not written into.
	for _, p := range []string{"/api/v1/moderation/requests/" + plain, "/api/v1/moderation/requests/" + plain + "/messages", "/api/v1/moderation/requests/" + uuid.NewString(), "/api/v1/moderation/requests/not-an-id"} {
		if r := e.call(t, staff, "GET", p, nil); r.Status != http.StatusNotFound {
			t.Fatalf("GET %s: %d %s", p, r.Status, r.Raw)
		}
	}
	if r := e.call(t, staff, "POST", "/api/v1/moderation/requests/"+plain+"/messages", map[string]any{"body": "hi"}); r.Status != http.StatusNotFound {
		t.Fatalf("writing into an order with no dispute: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, staff, "GET", "/api/v1/moderation/requests/"+closed, nil); r.Status != 200 {
		t.Fatalf("a resolved dispute is still readable: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, staff, "POST", "/api/v1/moderation/requests/"+closed+"/messages", map[string]any{"body": "hi"}); r.Status != http.StatusConflict || r.errCode(t) != "dispute_closed" {
		t.Fatalf("writing into a resolved dispute: %d %s", r.Status, r.Raw)
	}

	for _, body := range []any{"", "   ", strings.Repeat("a", 1001), nil} {
		if r := e.call(t, staff, "POST", "/api/v1/moderation/requests/"+disputed+"/messages", map[string]any{"body": body}); r.Status != http.StatusUnprocessableEntity {
			t.Fatalf("body %q: %d %s", body, r.Status, r.Raw)
		}
	}
	posted := e.call(t, staff, "POST", "/api/v1/moderation/requests/"+disputed+"/messages", map[string]any{"body": " We are looking at the photos "})
	if m := posted.json(t); posted.Status != http.StatusCreated || m["body"] != "We are looking at the photos" || m["staff"] != true || m["author_id"] != "support" {
		t.Fatalf("staff post: %d %s", posted.Status, posted.Raw)
	}

	// Both parties see support's message marked as support's, and were told.
	for _, p := range []*service.Principal{customer, designer} {
		msgs := e.call(t, p, "GET", "/api/v1/requests/"+disputed+"/messages", nil).items(t)
		if len(msgs) != 3 || msgs[2]["staff"] != true || msgs[2]["author_id"] != "support" || msgs[0]["staff"] != nil {
			t.Fatalf("the thread the parties read: %v", msgs)
		}
	}
	if n := e.scalar(t, `SELECT count(*) FROM notification WHERE payload_ref = $1 AND text LIKE 'Support wrote%'`, disputed); n != 2 {
		t.Fatalf("both parties are told: %d", n)
	}

	// The list shows what staff saw, and each of those is kept.
	list := e.call(t, staff, "GET", "/api/v1/moderation/disputes", nil).items(t)
	if len(list) != 1 || list[0]["order_id"] != disputed {
		t.Fatalf("disputes: %v", list)
	}
	counts := map[string]int{}
	for _, a := range []string{"list_disputes", "read_order", "read_thread", "post_thread"} {
		counts[a] = e.scalar(t, `SELECT count(*) FROM staff_read_audit WHERE request_id = $1 AND action = $2 AND staff_id = $3`, disputed, a, staff.AccountID)
	}
	if counts["list_disputes"] != 1 || counts["read_order"] != 1 || counts["read_thread"] != 1 || counts["post_thread"] != 1 {
		t.Fatalf("every staff read and write is audited: %v", counts)
	}
	if n := e.scalar(t, `SELECT count(*) FROM staff_read_audit WHERE request_id = $1`, closed); n != 1 {
		t.Fatalf("the read of a resolved dispute is kept too: %d", n)
	}
}

// Support's message never names the staff member who wrote it: not in the
// thread, not in the quote a reply carries, not in the Inbox's last message.
func TestSupportMessagesNameNoStaffMember(t *testing.T) {
	e := srSetup(t)
	staff, customer, designer := e.user(t, "mask-staff"), e.user(t, "mask-cust"), e.designer(t, "mask-des")
	e.exec(t, `UPDATE account SET is_staff = true WHERE id = $1`, staff.AccountID)
	order := insertPaymentOrder(t, e.env, customer, designer, "apr_mask1", "held", "disputed")
	e.exec(t, `UPDATE request SET dispute_reason = 'other' WHERE id = $1`, order)

	posted := e.call(t, staff, "POST", "/api/v1/moderation/requests/"+order+"/messages", map[string]any{"body": "We are looking into it"})
	if posted.Status != http.StatusCreated {
		t.Fatalf("staff post: %d %s", posted.Status, posted.Raw)
	}
	msgID := posted.json(t)["id"].(string)
	reply := e.call(t, customer, "POST", "/api/v1/requests/"+order+"/messages", map[string]any{"body": "Thank you", "reply_to_id": msgID})
	if reply.Status != http.StatusCreated {
		t.Fatalf("customer replies to support: %d %s", reply.Status, reply.Raw)
	}

	// Every place the parties read the order must leave out the staff member's account id and profile.
	var staffSeen []string
	check := func(where string, r srReply) {
		t.Helper()
		if r.Status != 200 {
			t.Fatalf("%s: %d %s", where, r.Status, r.Raw)
		}
		for _, secret := range []string{staff.AccountID, staff.Username} {
			if strings.Contains(string(r.Raw), secret) {
				staffSeen = append(staffSeen, where)
			}
		}
	}
	for _, who := range []*service.Principal{customer, designer} {
		thread := e.call(t, who, "GET", "/api/v1/requests/"+order+"/messages", nil)
		check("thread", thread)
		msgs := thread.items(t)
		if len(msgs) != 2 || msgs[1]["reply_to"] == nil {
			t.Fatalf("the thread: %s", thread.Raw)
		}
		quote := msgs[1]["reply_to"].(map[string]any)
		if quote["sender"] != nil || quote["preview"] != "We are looking into it" {
			t.Fatalf("a quote of support's message names no sender: %v", quote)
		}
		inbox := e.call(t, who, "GET", "/api/v1/inbox", nil)
		check("inbox", inbox)
	}
	// The customer's last message is their own; make support's the last one and read the Inbox again.
	if r := e.call(t, staff, "POST", "/api/v1/moderation/requests/"+order+"/messages", map[string]any{"body": "Resolved soon"}); r.Status != http.StatusCreated {
		t.Fatalf("staff post: %d %s", r.Status, r.Raw)
	}
	for _, who := range []*service.Principal{customer, designer} {
		inbox := e.call(t, who, "GET", "/api/v1/inbox", nil)
		check("inbox after support wrote last", inbox)
		var last map[string]any
		for _, row := range inbox.items(t) {
			if row["kind"] == "order" {
				last = row["last_message"].(map[string]any)
			}
		}
		if last == nil || last["sender_id"] != "support" {
			t.Fatalf("the Inbox's last message is support's, with no staff account: %s", inbox.Raw)
		}
	}
	if len(staffSeen) > 0 {
		t.Fatalf("the staff member's account id or username reached a party: %v", staffSeen)
	}
}
