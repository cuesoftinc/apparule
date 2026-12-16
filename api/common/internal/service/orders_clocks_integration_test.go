package service_test

import (
	"context"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/sweep"
)

// The due-date clocks (order-lifecycle.md §1): reminders to the designer at
// due_at and due_at+7, the shopper's refund at due_at+14, and the strikes an
// escrow-timeout refund records (flows/designer.md §3).

func (r heldRig) sweepOrders(t *testing.T) {
	t.Helper()
	job := &sweep.Sweeper{DB: r.e.db, Services: r.e.s, Now: r.e.s.Now}
	if err := job.Orders(context.Background()); err != nil {
		t.Fatal(err)
	}
}

// dueAgo puts the order's due_at the given number of days in the past.
func (r heldRig) dueAgo(t *testing.T, status string, days int) {
	t.Helper()
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE request SET status = $2, due_at = now() - make_interval(days => $3) WHERE id = $1`, r.id, status, days)
		return err
	})
}

func (r heldRig) notes(t *testing.T, accountID, like string) (n int) {
	t.Helper()
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM notification WHERE account_id = $1 AND payload_ref = $2 AND text LIKE $3`,
			accountID, r.id, like).Scan(&n)
	})
	return n
}

func (r heldRig) eventCount(t *testing.T, kind string) (n int) {
	t.Helper()
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM order_event WHERE request_id = $1 AND kind = $2`, r.id, kind).Scan(&n)
	})
	return n
}

func TestAnOrderPastItsDueDateRemindsTheDesignerOnceAtEachClock(t *testing.T) {
	r := heldOrder(t, "due1", "in_progress")

	r.dueAgo(t, "in_progress", -2) // due in two days: nothing yet
	r.sweepOrders(t)
	if r.eventCount(t, "due_reminder") != 0 || r.notes(t, r.designer.AccountID, "%past its due date%") != 0 {
		t.Fatal("an order not yet due gets no reminder")
	}

	r.dueAgo(t, "in_progress", 1)
	r.sweepOrders(t)
	r.sweepOrders(t) // a second pass sends nothing more
	if got := r.eventCount(t, "due_reminder"); got != 1 {
		t.Fatalf("due_at reminder events: %d", got)
	}
	if got := r.notes(t, r.designer.AccountID, "%past its due date%"); got != 1 {
		t.Fatalf("the designer is reminded once at due_at, got %d", got)
	}
	if r.eventCount(t, "due_reminder_7") != 0 || r.eventCount(t, "refund_open") != 0 {
		t.Fatal("the later clocks have not struck")
	}
	if got := r.notes(t, r.customer.AccountID, "%past its due date%"); got != 0 {
		t.Fatalf("the reminders go to the designer, not the shopper: %d", got)
	}

	r.dueAgo(t, "in_progress", 8)
	r.sweepOrders(t)
	r.sweepOrders(t)
	if got := r.eventCount(t, "due_reminder_7"); got != 1 {
		t.Fatalf("due_at+7 reminder events: %d", got)
	}
	if got := r.notes(t, r.designer.AccountID, "%a week past its due date%"); got != 1 {
		t.Fatalf("the designer is reminded again at due_at+7, got %d", got)
	}
	order, err := r.e.s.Order(context.Background(), r.customer, r.id)
	if err != nil || order.RefundOpen {
		t.Fatalf("no refund before due_at+14: %v %+v", err, order.RefundOpen)
	}
}

func TestAShippedOrderIsNotChasedPastItsDueDate(t *testing.T) {
	r := heldOrder(t, "due2", "shipped")
	r.dueAgo(t, "shipped", 30)
	r.sweepOrders(t)
	for _, kind := range []string{"due_reminder", "due_reminder_7", "refund_open"} {
		if r.eventCount(t, kind) != 0 {
			t.Fatalf("%s fired on a shipped order", kind)
		}
	}
}

func TestTheRefundOpensAtDueDatePlus14AndTheShopperTakesItAsADispute(t *testing.T) {
	r := heldOrder(t, "due3", "in_progress")
	ctx := context.Background()

	r.dueAgo(t, "in_progress", 13)
	r.sweepOrders(t)
	if _, err := r.e.s.Dispute(ctx, r.customer, r.id, "overdue", nil); err == nil {
		t.Fatal("a refund before due_at+14 is refused")
	} else if apiErr, ok := err.(*service.Error); !ok || apiErr.Code != "refund_not_open" {
		t.Fatalf("want refund_not_open, got %v", err)
	}

	r.dueAgo(t, "in_progress", 15)
	r.sweepOrders(t)
	r.sweepOrders(t)
	if got := r.eventCount(t, "refund_open"); got != 1 {
		t.Fatalf("refund_open events: %d", got)
	}
	if r.notes(t, r.customer.AccountID, "%request a refund%") != 1 || r.notes(t, r.designer.AccountID, "%can now request a refund%") != 1 {
		t.Fatal("both sides are told once the refund opens")
	}
	order, err := r.e.s.Order(ctx, r.customer, r.id)
	if err != nil || !order.RefundOpen {
		t.Fatalf("the shopper sees the refund open: %v %+v", err, order.RefundOpen)
	}
	if _, err := r.e.s.Dispute(ctx, r.designer, r.id, "overdue", nil); err == nil {
		t.Fatal("only the shopper takes the overdue refund")
	}
	disputed, err := r.e.s.Dispute(ctx, r.customer, r.id, "overdue", nil)
	if err != nil || disputed.Status != "disputed" || disputed.Dispute == nil || disputed.Dispute.Reason != "overdue" {
		t.Fatalf("the refund request is a dispute for staff: %v %+v", err, disputed)
	}
	if disputed.RefundOpen {
		t.Fatal("a disputed order no longer offers the refund")
	}
	if bal, pend, frozen := r.earnings(t); bal != 0 || pend != 0 || frozen != 90_000 {
		t.Fatalf("the payment is frozen until staff decide: %d %d %d", bal, pend, frozen)
	}
}

// The quote window (flows/designer.md §2, A-7): a quote left 7 days cancels the
// order and tells both sides; a requote while quoted does not restart the clock.
func TestAQuoteExpiresAfterSevenDaysAndARequoteDoesNotRestartTheClock(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	r := newOrderRig(t, e, "qexp")
	in := r.in
	in.Fabric, in.Colour = "Aso Oke", "Rose"
	order, err := e.s.CreateRequest(ctx, r.customer, r.post, in)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.Quote(ctx, r.designer, order.ID, 4_500_000, "2026-11-30", ""); err != nil {
		t.Fatal(err)
	}
	age := func(days int) {
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			_, err := tx.Exec(ctx, `UPDATE request SET quoted_at = now() - make_interval(days => $2) WHERE id = $1`, order.ID, days)
			return err
		})
	}
	sweep := func() {
		job := &sweep.Sweeper{DB: e.db, Services: e.s, Now: e.s.Now}
		if err := job.Orders(ctx); err != nil {
			t.Fatal(err)
		}
	}
	status := func() string {
		got, err := e.s.Order(ctx, r.customer, order.ID)
		if err != nil {
			t.Fatal(err)
		}
		return got.Status
	}

	age(6)
	if _, err := e.s.Quote(ctx, r.designer, order.ID, 4_000_000, "2026-11-30", ""); err != nil {
		t.Fatal(err) // a requote while quoted
	}
	sweep()
	if status() != "quoted" {
		t.Fatalf("six days in the quote still stands: %s", status())
	}
	var days float64
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT extract(epoch FROM now() - quoted_at) / 86400 FROM request WHERE id = $1`, order.ID).Scan(&days)
	})
	if days < 5.9 {
		t.Fatalf("a requote restarted the 7-day clock: the quote is %.1f days old", days)
	}
	age(8)
	sweep()
	sweep()
	if got := status(); got != "cancelled" {
		t.Fatalf("a quote left past 7 days cancels: %s", got)
	}
	for _, who := range []*service.Principal{r.customer, r.designer} {
		var n int
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			return tx.QueryRow(ctx, `SELECT count(*) FROM notification WHERE account_id = $1 AND payload_ref = $2 AND kind = 'status_change'`, who.AccountID, order.ID).Scan(&n)
		})
		if n == 0 {
			t.Fatalf("%s was not told the quote expired", who.AccountID)
		}
	}
}
