package service_test

import (
	"context"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/sweep"
)

// A cancelled or declined order's measurement copy is erased 30 days after the
// order closes; the method and date stay (flows/request.md §2, §6).

type snapshotState struct {
	measurements int
	method       string
	measuredAt   string
	missing      bool
}

func readSnapshot(t *testing.T, e *env, orderID string) (s snapshotState) {
	t.Helper()
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT jsonb_array_length(snapshot->'measurements'), coalesce(snapshot->>'method', ''), coalesce(snapshot->>'measured_at', ''),
				snapshot ? 'missing'
			FROM request WHERE id = $1`, orderID).Scan(&s.measurements, &s.method, &s.measuredAt, &s.missing)
	})
	return s
}

func TestAWithdrawnOrdersMeasurementsLeaveThirtyDaysAfterItCloses(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	needed := time.Now().AddDate(0, 0, 30).Format("2006-01-02")

	place := func(tag string) (orderRig, string) {
		r := newOrderRig(t, e, tag)
		r.in.Fabric, r.in.Colour, r.in.TargetDate = "Aso Oke", "Indigo", &needed
		order, err := e.s.CreateRequest(ctx, r.customer, r.post, r.in)
		if err != nil {
			t.Fatal(err)
		}
		return r, order.ID
	}
	closedDaysAgo := func(id string, days int) {
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			_, err := tx.Exec(ctx, `UPDATE request SET terminal_at = now() - make_interval(days => $2),
				snapshot = snapshot || '{"missing": ["waist"]}' WHERE id = $1`, id, days)
			return err
		})
	}

	withdrawn, withdrawnID := place("purge-cancel")
	if _, err := e.s.Cancel(ctx, withdrawn.customer, withdrawnID); err != nil {
		t.Fatal(err)
	}
	declined, declinedID := place("purge-decline")
	if _, err := e.s.Decline(ctx, declined.designer, declinedID, "workload"); err != nil {
		t.Fatal(err)
	}
	recent, recentID := place("purge-recent")
	if _, err := e.s.Cancel(ctx, recent.customer, recentID); err != nil {
		t.Fatal(err)
	}
	_, openID := place("purge-open")

	closedDaysAgo(withdrawnID, 31)
	closedDaysAgo(declinedID, 31)
	closedDaysAgo(recentID, 29)

	for name, id := range map[string]string{"cancelled": withdrawnID, "declined": declinedID, "recent": recentID, "open": openID} {
		if got := readSnapshot(t, e, id); got.measurements != 2 || got.method == "" {
			t.Fatalf("%s order before the sweep: %+v", name, got)
		}
	}

	job := &sweep.Sweeper{DB: e.db, Store: e.store, Services: e.s, Now: time.Now, Limits: e.s.Config.Limits, Settle: func(context.Context) {}}
	if err := job.Retention(ctx); err != nil {
		t.Fatalf("retention: %v", err)
	}

	for name, id := range map[string]string{"cancelled": withdrawnID, "declined": declinedID} {
		got := readSnapshot(t, e, id)
		if got.measurements != 0 || got.missing || got.method == "" || got.measuredAt == "" {
			t.Errorf("a %s order closed 31 days ago keeps its method and date and loses its measurements and what they went without: %+v", name, got)
		}
	}
	for name, id := range map[string]string{"closed 29 days ago": recentID, "still open": openID} {
		if got := readSnapshot(t, e, id); got.measurements != 2 {
			t.Errorf("an order %s keeps its measurements: %+v", name, got)
		}
	}
}
