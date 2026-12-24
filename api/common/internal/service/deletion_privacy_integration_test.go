package service_test

import (
	"context"
	"crypto/hmac"
	"crypto/sha512"
	"encoding/hex"
	"encoding/json"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// The payer's details Paystack sends with an event: none may be stored or passed on.
var payerDetails = []string{"ada@example.com", "Ada", "Obi", "+15550100", "4081", "Ada Obi"}

const paystackEventWithPayer = `{"event":"charge.success","data":{"id":4099260516,"status":"success","reference":"apr_privacy_1",
	"amount":4500000,"currency":"NGN","domain":"test","ip_address":"203.0.113.9","metadata":{"name":"Ada Obi"},
	"customer":{"email":"ada@example.com","first_name":"Ada","last_name":"Obi","phone":"+15550100"},
	"authorization":{"last4":"4081","account_name":"Ada Obi","bank":"Test Bank"}}}`

// A payout's transfer event carries the recipient's details the same way.
const paystackTransferWithPayer = `{"event":"transfer.failed","data":{"id":4099260516,"status":"success","reference":"po_0123456789abcdef0123456789abcdef",
	"amount":4500000,"currency":"NGN","domain":"test","transfer_code":"TRF_x","metadata":{"name":"Ada Obi"},
	"recipient":{"email":"ada@example.com","name":"Ada Obi","details":{"account_name":"Ada Obi","account_number":"0000004081","bank_name":"Test Bank"}},
	"customer":{"email":"ada@example.com","first_name":"Ada","last_name":"Obi","phone":"+15550100"}}}`

// A Paystack webhook is stored and handed to commerce with its money fields
// only: the payer's name, email, phone and card never reach provider_event or
// the outbox.
func TestAWebhookKeepsNothingThatNamesThePayer(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	// A charge settles from Paystack's verify answer (its own fields only), so the event that still carries the
	// payer through to storage is a transfer's.
	e.stubPaystackTransfers(map[string]string{"po_0123456789abcdef0123456789abcdef": "failed"})
	body := []byte(paystackTransferWithPayer)
	mac := hmac.New(sha512.New, []byte(paystackSecret))
	_, _ = mac.Write(body)
	if err := e.s.ReceiveWebhook(ctx, body, hex.EncodeToString(mac.Sum(nil))); err != nil {
		t.Fatal(err)
	}
	var stored string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT payload::text FROM provider_event WHERE payload->>'reference' = 'po_0123456789abcdef0123456789abcdef'`).Scan(&stored)
	})
	events := e.outbox(t, kafka.EventPaymentsProviderEvent)
	if len(events) != 1 {
		t.Fatalf("queued %d provider events, want 1", len(events))
	}
	sent, _ := json.Marshal(events[0]["payload"])
	for where, text := range map[string]string{"provider_event": stored, "outbox": string(sent)} {
		for _, detail := range payerDetails {
			if strings.Contains(text, detail) {
				t.Errorf("%s keeps %q: %s", where, detail, text)
			}
		}
		for _, field := range []string{`"amount": 4500000`, `"reference": "po_0123456789abcdef0123456789abcdef"`, `"id": 4099260516`, `"currency": "NGN"`, `"status": "success"`} {
			if !strings.Contains(strings.ReplaceAll(strings.ReplaceAll(text, `":`, `": `), `":  `, `": `), field) {
				t.Errorf("%s lost %s: %s", where, field, text)
			}
		}
	}
}

// Events stored before the money fields were the rule lose the payer's
// details on the next retention sweep, and keep the money fields.
func TestRetentionScrubsThePayerFromStoredEvents(t *testing.T) {
	e := signinSetup(t)
	ctx := context.Background()
	var data struct {
		Data json.RawMessage `json:"data"`
	}
	if err := json.Unmarshal([]byte(paystackEventWithPayer), &data); err != nil {
		t.Fatal(err)
	}
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO provider_event (provider, provider_key, event, payload) VALUES ('paystack', 'old-raw', 'charge.success', $1)`, []byte(data.Data))
		return err
	})
	if err := e.sweeper().Retention(ctx); err != nil {
		t.Fatalf("retention: %v", err)
	}
	var keys []string
	var amount int64
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		if err := tx.QueryRow(ctx, `SELECT (payload->>'amount')::bigint FROM provider_event WHERE provider_key = 'old-raw'`).Scan(&amount); err != nil {
			return err
		}
		rows, err := tx.Query(ctx, `SELECT jsonb_object_keys(payload) FROM provider_event WHERE provider_key = 'old-raw' ORDER BY 1`)
		if err != nil {
			return err
		}
		keys, err = pgx.CollectRows(rows, pgx.RowTo[string])
		return err
	})
	if got, want := strings.Join(keys, ","), "amount,currency,domain,id,reference,status"; got != want {
		t.Fatalf("stored event keeps %s, want %s", got, want)
	}
	if amount != 4500000 {
		t.Fatalf("amount = %d", amount)
	}
	for _, k := range keys {
		found := false
		for _, f := range repository.ProviderEventFields {
			found = found || f == k
		}
		if !found {
			t.Fatalf("%s is not a money field", k)
		}
	}
}

const orderWithPerson = `UPDATE request SET
	delivery = '{"recipient_name": "Ada Obi", "phone": "+15550100", "line1": "1 Long Road", "line2": "Flat 2", "city": "Lagos", "state": "LA", "country": "NG"}',
	snapshot = '{"method": "capture", "measured_at": "2026-11-01T00:00:00Z", "measurements": [{"name": "chest", "value_cm": 92}]}',
	notes = 'Call me on +15550100', tracking = 'TRK123', dispute_detail = 'Ada was not home'
	WHERE customer_account_id = $1`

// The order a deleted customer placed stays as a transaction record, but the
// recipient, phone, address, the whole measurement copy (values, method and
// date), notes, tracking and dispute words go; the country and the amounts
// stay. The designer reading the order back sees none of it.
func TestADeletedCustomersOrderKeepsNothingThatNamesThem(t *testing.T) {
	a := adsSetup(t)
	ctx := context.Background()
	ada := a.viewer(t)
	a.withOrder(t, ada.AccountID, "delivered")
	a.execAll(t, []any{orderWithPerson, ada.AccountID})
	designer := a.refresh(t, a.signIn(t, "g-designer", "designer@example.com"))
	order := a.text(t, `SELECT id::text FROM request WHERE customer_account_id = $1`, ada.AccountID)
	person := []string{"Ada", "+15550100", "Long Road", "Flat 2", "Lagos", "TRK123", "chest", "value_cm", "capture", "2026-11-01"}

	a.deleteAndAge(t, ada)
	if err := a.sweeper().Retention(ctx); err != nil {
		t.Fatalf("retention: %v", err)
	}
	row := a.text(t, `SELECT delivery::text || '|' || snapshot::text || '|' || notes
		|| '|' || (tracking IS NULL) || '|' || (dispute_detail IS NULL) || '|' || post_caption FROM request WHERE customer_account_id = $1`, ada.AccountID)
	for _, detail := range person {
		if strings.Contains(row, detail) {
			t.Errorf("the kept order still holds %q: %s", detail, row)
		}
	}
	if !strings.Contains(row, `"country": "NG"`) || !strings.HasSuffix(row, `|{"measurements": []}||true|true|A gown`) {
		t.Fatalf("the kept order = %s, want the country, no measurement copy and what was bought", row)
	}
	read, err := a.s.Order(ctx, designer, order)
	if err != nil {
		t.Fatalf("the designer reads the kept order: %v", err)
	}
	served, err := json.Marshal(read.Snapshot.Values)
	if err != nil {
		t.Fatal(err)
	}
	if string(served) != `{"measurements":[]}` {
		t.Fatalf("the designer is served %s, want an erased copy with no method or date", served)
	}
	for _, detail := range person {
		if strings.Contains(string(served), detail) {
			t.Errorf("the designer is served %q from the deleted customer's measuring: %s", detail, served)
		}
	}
}

// A deleted designer's orders keep the customer's delivery and measurements:
// those belong to the customer, who is still here.
func TestADeletedDesignerLeavesTheCustomersOrderWhole(t *testing.T) {
	a := adsSetup(t)
	ctx := context.Background()
	ada := a.viewer(t)
	a.withOrder(t, ada.AccountID, "delivered")
	a.execAll(t, []any{orderWithPerson, ada.AccountID})
	designer := a.refresh(t, a.signIn(t, "g-designer", "designer@example.com"))

	a.deleteAndAge(t, designer)
	if err := a.sweeper().Retention(ctx); err != nil {
		t.Fatalf("retention: %v", err)
	}
	if got := a.text(t, `SELECT (delivery->>'recipient_name') || '|' || (snapshot->'measurements'->0->>'value_cm') || '|' || notes
		FROM request WHERE customer_account_id = $1`, ada.AccountID); got != "Ada Obi|92|Call me on +15550100" {
		t.Fatalf("the customer's order = %q, want it whole", got)
	}
	if got := a.text(t, `SELECT display_name FROM account WHERE id = $1`, designer.AccountID); got != "Deleted user" {
		t.Fatalf("the designer = %q, want anonymised", got)
	}
}

// A withdrawn or declined order's measurement copy is erased 30 days after it
// closes (flows/request.md §2); a delivered one and a recent one keep theirs.
func TestAWithdrawnOrdersMeasurementsGoAfterThirtyDays(t *testing.T) {
	a := adsSetup(t)
	ctx := context.Background()
	cases := map[string]struct {
		status string
		days   int
		erased bool
	}{
		"cancelled long ago": {"cancelled", 31, true},
		"declined long ago":  {"declined", 31, true},
		"cancelled recently": {"cancelled", 29, false},
		"delivered long ago": {"delivered", 31, false},
	}
	people := map[string]string{}
	first := true
	for name, c := range cases {
		p := a.viewer(t)
		people[name] = p.AccountID
		if first {
			a.withOrder(t, p.AccountID, c.status)
			first = false
		} else {
			a.execAll(t, []any{`INSERT INTO request (post_caption, customer_account_id, designer_id, designer_account_id, status, delivery, snapshot, currency)
				SELECT 'A gown', $1, designer_id, designer_account_id, $2, '{}', '{}', currency FROM request LIMIT 1`, p.AccountID, c.status})
		}
		a.execAll(t, []any{orderWithPerson, p.AccountID},
			[]any{`UPDATE request SET terminal_at = now() - make_interval(days => $2) WHERE customer_account_id = $1`, p.AccountID, c.days})
	}
	if err := a.sweeper().Retention(ctx); err != nil {
		t.Fatalf("retention: %v", err)
	}
	for name, c := range cases {
		got := a.text(t, `SELECT (snapshot->'measurements')::text || '|' || (snapshot->>'method') FROM request WHERE customer_account_id = $1`, people[name])
		want := `[{"name": "chest", "value_cm": 92}]|capture`
		if c.erased {
			want = "[]|capture"
		}
		if got != want {
			t.Errorf("%s: snapshot = %s, want %s", name, got, want)
		}
	}
}
