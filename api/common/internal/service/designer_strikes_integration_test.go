package service_test

import (
	"context"
	"fmt"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/sweep"
)

// Designer strikes (flows/designer.md §3): each escrow-timeout refund records
// one; the third uncleared in 90 days pauses the designer's posts until staff
// clear it. The live-stream strikes (account_strike) are a separate count.

// stalledOrder is a paid order of the designer that was funded 15 days ago and never started.
func stalledOrder(t *testing.T, e *env, designer *service.Principal, tag string) string {
	t.Helper()
	customer := e.signIn(t, "uid-"+tag+"-customer", tag+"-customer@example.com")
	id := insertPaymentOrder(t, e, customer, designer, "apr_"+tag, "held", "paid")
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO order_event (request_id, kind, actor, created_at) VALUES ($1, 'paid', 'customer', now() - interval '15 days')`, id)
		return err
	})
	return id
}

func countWhere(t *testing.T, e *env, sql string, args ...any) (n int) {
	t.Helper()
	e.system(t, func(ctx context.Context, tx pgx.Tx) error { return tx.QueryRow(ctx, sql, args...).Scan(&n) })
	return n
}

func TestThreeEscrowTimeoutRefundsPauseTheDesignerUntilStaffClearIt(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	r := newOrderRig(t, e, "strike")
	job := &sweep.Sweeper{DB: e.db, Services: e.s, Now: e.s.Now}
	request := r.in
	request.Fabric, request.Colour = "Aso Oke", "Rose"

	pausedAt := func() bool {
		me, err := e.s.Me(ctx, r.designer)
		if err != nil {
			t.Fatal(err)
		}
		return me.Designer.PausedAt != nil
	}
	strikes := func() int {
		return countWhere(t, e, `SELECT count(*) FROM designer_strike WHERE designer_id = $1 AND cleared_at IS NULL`, *r.designer.DesignerID)
	}

	for i := 1; i <= 2; i++ {
		stalledOrder(t, e, r.designer, fmt.Sprintf("strike%d", i))
	}
	if err := job.Orders(ctx); err != nil {
		t.Fatal(err)
	}
	if err := job.Orders(ctx); err != nil { // a second pass strikes nothing twice
		t.Fatal(err)
	}
	if got := strikes(); got != 2 || pausedAt() {
		t.Fatalf("two strikes do not pause: strikes %d paused %v", got, pausedAt())
	}
	if got := countWhere(t, e, `SELECT count(*) FROM account_strike WHERE account_id = $1`, r.designer.AccountID); got != 0 {
		t.Fatalf("designer strikes never touch the live-stream strikes: %d", got)
	}

	stalledOrder(t, e, r.designer, "strike3")
	if err := job.Orders(ctx); err != nil {
		t.Fatal(err)
	}
	if got := strikes(); got != 3 || !pausedAt() {
		t.Fatalf("the third strike pauses: strikes %d paused %v", got, pausedAt())
	}
	if got := countWhere(t, e, `SELECT count(*) FROM notification WHERE account_id = $1 AND text LIKE 'Your posts are paused%'`, r.designer.AccountID); got != 1 {
		t.Fatalf("the designer is told once they are paused: %d", got)
	}
	if _, err := e.s.CreateRequest(ctx, r.customer, r.post, request); code(err) != "post_unavailable" {
		t.Fatalf("a paused designer's post serves post_unavailable: %v", err)
	}

	staff := *r.customer
	staff.IsStaff = true
	list, err := e.s.PausedDesigners(ctx, &staff, service.Paging{Limit: 20})
	if err != nil || !strings.Contains(fmt.Sprintf("%+v", list), r.designer.Username) {
		t.Fatalf("staff see the paused designer: %v %v", err, list)
	}
	if _, err := e.s.PausedDesigners(ctx, r.customer, service.Paging{Limit: 20}); code(err) != "forbidden" {
		t.Fatalf("the paused list is staff-only: %v", err)
	}
	if err := e.s.ClearDesignerPause(ctx, r.customer, r.designer.Username); code(err) != "forbidden" {
		t.Fatalf("clearing is staff-only: %v", err)
	}
	if err := e.s.ClearDesignerPause(ctx, &staff, r.designer.Username); err != nil {
		t.Fatal(err)
	}
	if pausedAt() || strikes() != 0 {
		t.Fatalf("clearing lifts the pause and the strikes: strikes %d paused %v", strikes(), pausedAt())
	}
	if err := e.s.ClearDesignerPause(ctx, &staff, r.designer.Username); code(err) != "not_paused" {
		t.Fatalf("clearing twice: %v", err)
	}
	if _, err := e.s.CreateRequest(ctx, r.customer, r.post, request); err != nil {
		t.Fatalf("once cleared the designer takes requests again: %v", err)
	}
}

func TestStrikesOlderThan90DaysDoNotCount(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	r := newOrderRig(t, e, "strikeold")
	job := &sweep.Sweeper{DB: e.db, Services: e.s, Now: e.s.Now}
	for i := 1; i <= 2; i++ {
		id := stalledOrder(t, e, r.designer, fmt.Sprintf("strikeold%d", i))
		if err := job.Orders(ctx); err != nil {
			t.Fatal(err)
		}
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			_, err := tx.Exec(ctx, `UPDATE designer_strike SET created_at = now() - interval '100 days' WHERE request_id = $1`, id)
			return err
		})
	}
	stalledOrder(t, e, r.designer, "strikeold3")
	if err := job.Orders(ctx); err != nil {
		t.Fatal(err)
	}
	me, err := e.s.Me(ctx, r.designer)
	if err != nil || me.Designer.PausedAt != nil {
		t.Fatalf("two old strikes and one new are not three in 90 days: %v %+v", err, me.Designer)
	}
}
