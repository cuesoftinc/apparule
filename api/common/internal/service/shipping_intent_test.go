package service_test

import (
	"context"
	"errors"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/shipping"
)

// noLookup is a carrier that cannot be asked whether a purchase went through, as DHL cannot.
type noLookup struct{ shipping.Carrier }

func intentOf(t *testing.T, e *env, id string) (state string, attempts int) {
	t.Helper()
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT state, attempts FROM shipment_label_intent WHERE request_id = $1`, id).Scan(&state, &attempts)
	})
	return state, attempts
}

// labelRig is a paid order, in progress, whose carrier sells a label on every call, as one with no idempotency does.
func labelRig(t *testing.T, tag string) (*env, *shipRig) {
	e, r := newShipRig(t, tag)
	r.fake.NoDedupe = true
	settleShipped(t, e, r, shipping.Rate{})
	return e, r
}

func TestACrashBetweenBuyingAndSavingTheLabelNeverBuysTwice(t *testing.T) {
	e, r := labelRig(t, "shipc")
	ctx := context.Background()
	id := r.order.ID
	// The carrier sells the label; the answer is lost and the lookup is down too, as when the process dies.
	r.fake.DropReply, r.fake.FailFind = errors.New("connection reset"), errors.New("lookup down")
	if _, err := e.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil); err == nil {
		t.Fatal("the lost answer must fail the first try")
	}
	if got, _ := e.s.Order(ctx, r.designer, id); got.Status != "in_progress" || got.Tracking != nil {
		t.Fatalf("nothing is recorded yet: %s %v", got.Status, got.Tracking)
	}
	if state, _ := intentOf(t, e, id); state != "pending" {
		t.Fatalf("the intent was written before the carrier was asked and stays pending: %s", state)
	}
	// The process is back: the carrier answers lookups again.
	r.fake.DropReply, r.fake.FailFind = nil, nil
	if _, err := e.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil); err != nil {
		t.Fatal(err)
	}
	if r.fake.Purchases != 1 {
		t.Fatalf("the carrier sold %d labels for one order", r.fake.Purchases)
	}
	mine, _ := e.s.Order(ctx, r.designer, id)
	if mine.Status != "shipped" || mine.Tracking == nil || mine.Shipping.TrackingNumber == nil || !strings.HasPrefix(*mine.Tracking, "FK") || mine.Shipping.LabelURL == nil {
		t.Fatalf("the label bought before the crash was not recorded: %+v", mine.Shipping)
	}
	if state, _ := intentOf(t, e, id); state != "bought" {
		t.Fatalf("intent %s", state)
	}
}

func TestTwoCallsAtOnceBuyOneLabel(t *testing.T) {
	e, r := labelRig(t, "shipk")
	ctx := context.Background()
	id := r.order.ID
	r.fake.BuyDelay = 400 * time.Millisecond // the second call arrives while the first is at the carrier
	var wg sync.WaitGroup
	errs := make([]error, 2)
	for i := range errs {
		wg.Add(1)
		go func() {
			defer wg.Done()
			_, errs[i] = e.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil)
		}()
	}
	wg.Wait()
	if r.fake.Purchases != 1 {
		t.Fatalf("two calls bought %d labels", r.fake.Purchases)
	}
	won := 0
	for _, err := range errs {
		switch {
		case err == nil:
			won++
		case code(err) != "label_in_progress" && code(err) != "invalid_transition":
			t.Errorf("the second call failed oddly: %v", err)
		}
	}
	if won != 1 {
		t.Fatalf("%d calls shipped the order", won)
	}
	if got, _ := e.s.Order(ctx, r.designer, id); got.Status != "shipped" || got.Tracking == nil {
		t.Fatalf("order %s", got.Status)
	}
}

func TestALabelBoughtBeforeAnEarlierCrashIsRecordedFromTheIntentWithoutAsking(t *testing.T) {
	e, r := labelRig(t, "shipb")
	ctx := context.Background()
	id := r.order.ID
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO shipment_label_intent (request_id, idempotency_key, adapter, rate_id, state, label)
			VALUES ($1, 'k', 'fake', 'x', 'bought', '{"Carrier":"fake","CarrierRef":"shp_old","TrackingNumber":"FKOLD1","LabelURL":"https://labels.apparule.invalid/old.pdf","CostCents":0}')`, id)
		return err
	})
	if _, err := e.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil); err != nil {
		t.Fatal(err)
	}
	mine, _ := e.s.Order(ctx, r.designer, id)
	if r.fake.Purchases != 0 || mine.Tracking == nil || *mine.Tracking != "FKOLD1" {
		t.Fatalf("%d purchases, tracking %v", r.fake.Purchases, mine.Tracking)
	}
}

func TestAStalePendingIntentTheCarrierKnowsNothingOfBuysOnce(t *testing.T) {
	e, r := labelRig(t, "shipt")
	ctx := context.Background()
	id := r.order.ID
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO shipment_label_intent (request_id, idempotency_key, adapter, rate_id, state, claimed_at)
			VALUES ($1, 'k', 'fake', 'x', 'pending', now() - interval '1 hour')`, id)
		return err
	})
	if _, err := e.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil); err != nil {
		t.Fatal(err)
	}
	if _, attempts := intentOf(t, e, id); r.fake.Purchases != 1 || attempts != 2 {
		t.Fatalf("%d purchases, %d attempts", r.fake.Purchases, attempts)
	}
}

func TestAFreshPendingIntentTheCarrierKnowsNothingOfIsLeftToItsTry(t *testing.T) {
	e, r := labelRig(t, "shipp2")
	ctx := context.Background()
	id := r.order.ID
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO shipment_label_intent (request_id, idempotency_key, adapter, rate_id, state) VALUES ($1, 'k', 'fake', 'x', 'pending')`, id)
		return err
	})
	if _, err := e.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil); code(err) != "label_in_progress" || r.fake.Purchases != 0 {
		t.Fatalf("%v after %d purchases", err, r.fake.Purchases)
	}
}

func TestACarrierThatCannotBeAskedIsNeverBoughtFromAgainOnAStaleIntent(t *testing.T) {
	e, r := labelRig(t, "shipn2")
	ctx := context.Background()
	id := r.order.ID
	e.s.Shipping = noLookup{r.fake}
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO shipment_label_intent (request_id, idempotency_key, adapter, rate_id, state, claimed_at)
			VALUES ($1, 'k', 'fake', 'x', 'pending', now() - interval '1 hour')`, id)
		return err
	})
	if _, err := e.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil); code(err) != "label_unconfirmed" || r.fake.Purchases != 0 {
		t.Fatalf("%v after %d purchases", err, r.fake.Purchases)
	}
}

func TestACarrierRefusalMarksTheIntentFailedAndAnotherTryMayBuy(t *testing.T) {
	e, r := labelRig(t, "shipr")
	ctx := context.Background()
	id := r.order.ID
	r.fake.FailLabel = shipping.ErrRateGone
	if _, err := e.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil); code(err) != "shipping_rate_gone" {
		t.Fatalf("%v", err)
	}
	if state, _ := intentOf(t, e, id); state != "failed" {
		t.Fatalf("intent %s", state)
	}
	r.fake.FailLabel = nil
	if _, err := e.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil); err != nil {
		t.Fatal(err)
	}
	if state, attempts := intentOf(t, e, id); r.fake.Purchases != 1 || state != "bought" || attempts != 2 {
		t.Fatalf("%d purchases, %s after %d attempts", r.fake.Purchases, state, attempts)
	}
}

func TestTheReceiversEmailIsTheShoppersAccountEmailAndStaysOffTheShipment(t *testing.T) {
	e, r := newShipRig(t, "shipm")
	ctx := context.Background()
	id := r.order.ID
	var email string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT email FROM account WHERE id = $1`, r.customer.AccountID).Scan(&email)
	})
	if email == "" {
		t.Fatal("the shopper has no email to read")
	}
	settleShipped(t, e, r, shipping.Rate{})
	if got := r.fake.LastQuote.To.Email; got != email {
		t.Fatalf("the quote carried %q, not %q", got, email)
	}
	if _, err := e.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil); err != nil {
		t.Fatal(err)
	}
	if got := r.fake.LastLabel.To.Email; got != email {
		t.Fatalf("the label request carried %q, not %q", got, email)
	}
	mine, _ := e.s.Order(ctx, r.designer, id)
	theirs, _ := e.s.Order(ctx, r.customer, id)
	if mine.Shipping.ShipTo.Email != "" || theirs.Shipping.ShipTo.Email != "" {
		t.Fatalf("the email was kept on the shipment: %q %q", mine.Shipping.ShipTo.Email, theirs.Shipping.ShipTo.Email)
	}
}

func TestTheLookupInTheSameCallCoversTheDraftThatCallUsed(t *testing.T) {
	e, r := labelRig(t, "shipd2")
	ctx := context.Background()
	id := r.order.ID
	// The purchase comes from a draft the carrier files it under, and the answer is lost on the way back.
	r.fake.DraftRef, r.fake.DropReply = "draft_7", errors.New("connection reset")
	if _, err := e.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil); err != nil {
		t.Fatalf("the lookup should have found the label bought from draft_7: %v", err)
	}
	if r.fake.Purchases != 1 {
		t.Fatalf("%d labels bought", r.fake.Purchases)
	}
	if got, _ := e.s.Order(ctx, r.designer, id); got.Status != "shipped" || got.Tracking == nil {
		t.Fatalf("order %s", got.Status)
	}
}

func TestTheIntentKeepsNoCopyOfTheLabelOnceTheShipmentHoldsIt(t *testing.T) {
	e, r := labelRig(t, "shipd4")
	ctx := context.Background()
	id := r.order.ID
	r.fake.DraftRef = "draft_9" // the purchase is made from a draft the intent keeps
	if _, err := e.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil); err != nil {
		t.Fatal(err)
	}
	var label *string
	var tried []string
	var state string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT state, label::text, tried FROM shipment_label_intent WHERE request_id = $1`, id).Scan(&state, &label, &tried)
	})
	if state != "bought" || label != nil || len(tried) != 0 {
		t.Fatalf("the intent kept a copy: %s %v %v", state, label, tried)
	}
}

func TestADraftThatCannotBeKeptStopsThePurchaseBeforeTheCarrierIsAsked(t *testing.T) {
	e, r := labelRig(t, "shipd3")
	ctx := context.Background()
	id := r.order.ID
	r.fake.DraftRef = "draft_8"
	// A database that cannot take the draft: the intent row is gone, so adding to it affects nothing, and the
	// write is made to fail by a trigger.
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `CREATE FUNCTION refuse_tried() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'no'; END $$;
			CREATE TRIGGER refuse_tried BEFORE UPDATE OF tried ON shipment_label_intent FOR EACH ROW EXECUTE FUNCTION refuse_tried()`)
		return err
	})
	if _, err := e.s.SetStatus(ctx, r.designer, id, "shipped", nil, nil); err == nil || r.fake.Purchases != 0 {
		t.Fatalf("%v after %d purchases", err, r.fake.Purchases)
	}
}

func TestALabelIsNotDroppedFromTheIntentWhenTheShipmentCannotTakeIt(t *testing.T) {
	e, r := labelRig(t, "shipx")
	id := r.order.ID
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO shipment_label_intent (request_id, idempotency_key, adapter, rate_id, state, tried, label)
			VALUES ($1, 'k', 'fake', 'x', 'bought', '{d1}', '{"TrackingNumber":"FKKEEP1"}')`, id)
		if err != nil {
			return err
		}
		// A shipment no longer waiting for its label: the update matches nothing.
		_, err = tx.Exec(ctx, `UPDATE shipment SET status = 'quoted', selected = NULL WHERE request_id = $1`, id)
		return err
	})
	var recordErr error
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		recordErr = repository.RecordLabel(ctx, tx, id, shipping.Label{TrackingNumber: "FKKEEP1"})
		return nil
	})
	if recordErr == nil {
		t.Fatal("a label the shipment did not take was reported saved")
	}
	var label *string
	var tried []string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT label::text, tried FROM shipment_label_intent WHERE request_id = $1`, id).Scan(&label, &tried)
	})
	if label == nil || len(tried) != 1 {
		t.Fatalf("the intent lost the only copy of the label: %v %v", label, tried)
	}
}
