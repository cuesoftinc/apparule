package service_test

import (
	"context"
	"testing"

	"github.com/jackc/pgx/v5"
)

// The rest of the order clocks (order-lifecycle.md §1): the quote that expires
// after 7 days with its reminder at 5, the escrow refund at 14 days after
// payment with the strike it records, and the shopper's arrival reminders.

func (r heldRig) setOrder(t *testing.T, sql string, args ...any) {
	t.Helper()
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, sql, append([]any{r.id}, args...)...)
		return err
	})
}

func (r heldRig) status(t *testing.T) (s string) {
	t.Helper()
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT status FROM request WHERE id = $1`, r.id).Scan(&s)
	})
	return s
}

func TestAQuoteIsRemindedOnceAtFiveDaysAndExpiresAtSeven(t *testing.T) {
	r := heldOrder(t, "quoteclock", "quoted")
	reminder := "%expires in 2 days%"

	r.setOrder(t, `UPDATE request SET quoted_at = now() - interval '4 days' WHERE id = $1`)
	r.sweepOrders(t)
	if r.eventCount(t, "quote_reminder") != 0 || r.status(t) != "quoted" {
		t.Fatal("a quote of four days is neither reminded nor expired")
	}

	r.setOrder(t, `UPDATE request SET quoted_at = now() - interval '6 days' WHERE id = $1`)
	r.sweepOrders(t)
	r.sweepOrders(t) // a second pass reminds nothing more
	if got := r.notes(t, r.customer.AccountID, reminder); got != 1 || r.eventCount(t, "quote_reminder") != 1 {
		t.Fatalf("the shopper is reminded once, got %d", got)
	}
	if r.status(t) != "quoted" {
		t.Fatalf("a quote of six days still stands: %s", r.status(t))
	}

	r.setOrder(t, `UPDATE request SET quoted_at = now() - interval '8 days' WHERE id = $1`)
	r.sweepOrders(t)
	if r.status(t) != "cancelled" {
		t.Fatalf("a quote of eight days expires: %s", r.status(t))
	}
	for _, id := range []string{r.customer.AccountID, r.designer.AccountID} {
		if got := r.notes(t, id, "%expired"); got != 1 {
			t.Fatalf("both sides are told the quote expired once, got %d", got)
		}
	}
}

func TestAnEscrowTimeoutRefundsAtFourteenDaysAndRecordsOneStrike(t *testing.T) {
	r := heldOrder(t, "escrowclock", "paid")
	strikes := func() int {
		return countWhere(t, r.e, `SELECT count(*) FROM designer_strike WHERE request_id = $1`, r.id)
	}

	r.setOrder(t, `UPDATE order_event SET created_at = now() - interval '13 days' WHERE request_id = $1 AND kind = 'paid'`)
	r.sweepOrders(t)
	if r.status(t) != "paid" || strikes() != 0 {
		t.Fatalf("an order paid 13 days ago waits: %s, %d strikes", r.status(t), strikes())
	}

	r.setOrder(t, `UPDATE order_event SET created_at = now() - interval '15 days' WHERE request_id = $1 AND kind = 'paid'`)
	r.sweepOrders(t)
	r.sweepOrders(t)
	if r.status(t) != "refunded" || strikes() != 1 {
		t.Fatalf("an order paid 15 days ago is refunded with one strike: %s, %d strikes", r.status(t), strikes())
	}
	if got := r.notes(t, r.designer.AccountID, "%was refunded: work didn't start within 14 days"); got != 1 {
		t.Fatalf("the designer is told of the refund once, got %d", got)
	}
}

func TestAShippedOrderRemindsTheShopperAtSevenAndTwelveDays(t *testing.T) {
	r := heldOrder(t, "arrivalclock", "shipped")
	arrival := "Did order #%arrive?%"
	ago := func(days int) {
		r.setOrder(t, `UPDATE request SET shipped_at = now() - make_interval(days => $2) WHERE id = $1`, days)
		r.sweepOrders(t)
		r.sweepOrders(t)
	}

	ago(6)
	if r.eventCount(t, "reminder_7") != 0 || r.eventCount(t, "reminder_12") != 0 {
		t.Fatal("no reminder before day seven")
	}
	ago(8)
	if r.eventCount(t, "reminder_7") != 1 || r.eventCount(t, "reminder_12") != 0 {
		t.Fatal("the day-seven reminder goes once, the day-twelve one waits")
	}
	ago(13)
	if r.eventCount(t, "reminder_7") != 1 || r.eventCount(t, "reminder_12") != 1 {
		t.Fatal("the day-twelve reminder goes once")
	}
	if got := r.notes(t, r.customer.AccountID, arrival); got != 2 {
		t.Fatalf("the shopper gets two arrival reminders, got %d", got)
	}
	if got := r.notes(t, r.designer.AccountID, arrival); got != 0 {
		t.Fatalf("the designer gets none: %d", got)
	}
	if r.status(t) != "shipped" {
		t.Fatalf("the order is still shipped before day fourteen: %s", r.status(t))
	}
}
