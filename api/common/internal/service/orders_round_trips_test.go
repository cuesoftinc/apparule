package service_test

import (
	"context"
	"fmt"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/cuesoftinc/apparule/api/common/internal/outbox"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// An order's writes were the slowest requests of the app on staging (N269, N302): each statement is a round trip of
// about 39 ms to the database, a transaction holds its connection for all of them, and the pool is three connections.
// These hold each step of the order to the trips it needs, so a handler that grows another statement fails the build.
// Counting is the tracer of me_round_trips_test.go: a statement, a batch, or a prepare is one trip.
func TestOrderStepsHoldTheirRoundTripBudgets(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	stub := newProviderStub()
	stub.verify = func(r *http.Request) (*http.Response, error) {
		ref := strings.TrimPrefix(r.URL.EscapedPath(), "/transaction/verify/")
		return respond(r, 200, fmt.Sprintf(`{"status":true,"data":{"id":4242,"status":"abandoned","reference":%q,"amount":70000,"currency":"NGN","domain":"test"}}`, ref))
	}
	e.s.PaystackHTTPClient = &http.Client{Transport: stub}
	e.s.PaystackBaseURL = "https://api.paystack.test"
	e.s.Config.Ads.PublicWebURL = "https://apparule.test"
	warm, r := newOrderRig(t, e, "warm"), newOrderRig(t, e, "trips")

	cfg := e.s.DB.Pool.Config()
	count := &trips{}
	cfg.ConnConfig.Tracer = count
	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	e.s.DB = &repository.DB{Pool: pool}

	// The first order prepares the statements on the connections, as production's first request on one does (a batch
	// prepares all of its new statements in one more trip); the budgets count the second.
	for _, rig := range []orderRig{warm, r} {
		counting := rig.designer == r.designer
		step := func(what string, budget int64, run func() error) {
			t.Helper()
			count.n.Store(0)
			if err := run(); err != nil {
				t.Fatalf("%s: %v", what, err)
			}
			if got := count.n.Swap(0); counting && got > budget {
				t.Errorf("%s made %d round trips; its budget is %d", what, got, budget)
			}
		}
		in := rig.in
		needed := time.Now().AddDate(0, 0, 21).Format("2006-01-02")
		in.Fabric, in.Colour, in.TargetDate = "Aso Oke", "Rose", &needed
		due := time.Now().AddDate(0, 0, 14).Format("2006-01-02")
		var id, ref string
		step("create request", 12, func() error {
			o, err := e.s.CreateRequest(ctx, rig.customer, rig.post, in)
			if o != nil {
				id = o.ID
			}
			return err
		})
		step("quote", 9, func() error { _, err := e.s.Quote(ctx, rig.designer, id, 70_000, due, ""); return err })
		step("requote", 8, func() error { _, err := e.s.Quote(ctx, rig.designer, id, 71_000, due, ""); return err })
		step("pay", 8, func() error {
			o, err := e.s.Pay(ctx, rig.customer, id)
			if o != nil && o.Checkout != nil {
				ref = o.Checkout.Reference
			}
			return err
		})
		step("verify payment", 3, func() error { _, err := e.s.VerifyPayment(ctx, rig.customer, id, ref, false); return err })
		step("read the order", 3, func() error { _, err := e.s.Order(ctx, rig.customer, id); return err })
	}
}

// Every write answers after the outbox is published and its consumers settled (S-14), so the publisher and the
// ledger run inside the slowest requests: each is one trip a statement, not a transaction of three.
func TestOutboxPublishAndLedgerHoldTheirRoundTripBudgets(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	cfg := e.db.Pool.Config()
	count := &trips{}
	cfg.ConnConfig.Tracer = count
	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	db := &repository.DB{Pool: pool}
	pub := &outbox.Publisher{DB: db, Producer: &sender{e: e, t: t}, Interval: time.Hour, Wake: func(context.Context, []string) {}}
	ledger := outbox.Ledger{DB: db}
	for round := range 2 { // the first round prepares the statements
		e.enqueue(t, "a", "b")
		count.n.Store(0)
		if n, err := pub.Flush(ctx); err != nil || n != 2 {
			t.Fatalf("flush = %d, %v", n, err)
		}
		flushed := count.n.Swap(0)
		rows, err := ledger.Unsettled(ctx, 0)
		if err != nil || len(rows) != 2 {
			t.Fatalf("unsettled = %d, %v", len(rows), err)
		}
		listed := count.n.Swap(0)
		if err := ledger.Settled(ctx, []int64{rows[0].ID, rows[1].ID}); err != nil {
			t.Fatal(err)
		}
		settled := count.n.Swap(0)
		if round == 1 && (flushed > 2 || listed > 1 || settled > 1) {
			t.Errorf("flush %d trips (budget 2), unsettled %d (budget 1), settled %d (budget 1)", flushed, listed, settled)
		}
	}
}

// A profile page was a transaction of seven trips: the designer, then the block, the follow, the rating and the age
// band in one more.
func TestSignedInProfileIsTheSessionAndFourRoundTrips(t *testing.T) {
	e := srSetup(t)
	ada, viewer := e.designer(t, "ada"), e.user(t, "viewer")
	e.adults(t, ada, viewer)
	count := countTrips(t, e)
	e.call(t, viewer, "GET", "/api/v1/profiles/ada", nil)
	count.n.Store(0)

	r := e.call(t, viewer, "GET", "/api/v1/profiles/ada", nil)
	if r.Status != 200 || r.json(t)["kind"] != "designer" {
		t.Fatalf("profile: %d %s", r.Status, r.Raw)
	}
	count.want(t, "GET /profiles/{username}", 5)
}
