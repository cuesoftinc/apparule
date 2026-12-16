package service_test

import (
	"context"
	"encoding/json"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// A request is quoted in the currency its designer is paid out in, set by the
// server from the designer's profile country: naira for a designer paid
// through Paystack, else the country's. A look priced in another currency is
// never relabelled, and a naira default never stands in for a missing country.
func TestRequestCurrencyIsTheDesignersPayoutCurrencyNeverAssumed(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	customer := e.signIn(t, "uid-cur-customer", "cur-customer@example.com")
	ready(e, t, customer)
	sess, err := e.s.CreateManualSession(ctx, customer, []service.ManualInput{{Name: "bust", ValueCM: 92}}, nil, nil, "")
	if err != nil {
		t.Fatal(err)
	}
	var in service.RequestInput
	raw, _ := json.Marshal(map[string]any{"session_id": sess.ID, "delivery": map[string]string{
		"recipient_name": "Kiki", "phone": "+447700900000", "line1": "1 Road", "city": "Leeds", "state": "West Yorkshire", "country": "GB"}})
	_ = json.Unmarshal(raw, &in)

	designer := func(uid, location string) string {
		d := e.signIn(t, uid, uid+"@example.com")
		if _, err := enableAdultDesigner(e.s, ctx, d, "Designer "+uid, ""); err != nil {
			t.Fatal(err)
		}
		d = e.refresh(t, d)
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			if _, err := tx.Exec(ctx, `UPDATE designer_profile SET kyc_state = 'verified' WHERE id = $1`, *d.DesignerID); err != nil {
				return err
			}
			_, err := tx.Exec(ctx, `UPDATE account SET profile_location = $2::jsonb WHERE id = $1`, d.AccountID, location)
			return err
		})
		return *d.DesignerID
	}
	post := func(designerID string, price *int64, cur *string) string {
		var id string
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			return tx.QueryRow(ctx, `INSERT INTO post (designer_id, caption, turnaround_days, base_price_cents, currency)
				VALUES ($1, 'A look', 14, $2, $3) RETURNING id`, designerID, price, cur).Scan(&id)
		})
		return id
	}
	price, ghs, gbp, usd, ngn := int64(65_000), "GHS", "GBP", "USD", "NGN"
	accra := designer("uid-cur-accra", `{"city":"Accra","state":"","country":"GH"}`)
	leeds := designer("uid-cur-leeds", `{"city":"Leeds","state":"","country":"United Kingdom"}`)
	lagos := designer("uid-cur-lagos", `{"city":"Lagos","state":"","country":"Nigeria"}`)
	nowhere := designer("uid-cur-nowhere", `null`)

	for _, c := range []struct {
		name, post, want string
	}{
		{"a look priced in cedi", post(accra, &price, &ghs), "GHS"},
		{"an unpriced look of a designer in the United Kingdom", post(leeds, nil, nil), "GBP"},
		{"a look priced in naira in Nigeria", post(lagos, &price, &ngn), "NGN"},
		{"an unpriced look in Nigeria", post(lagos, nil, nil), "NGN"},
	} {
		order, err := e.s.CreateRequest(ctx, customer, c.post, in)
		if err != nil {
			t.Fatalf("%s: %v", c.name, err)
		}
		if order.Currency != c.want {
			t.Fatalf("%s: request in %q, want %s", c.name, order.Currency, c.want)
		}
	}
	// A look priced in a currency its designer is no longer paid in is refused, never relabelled.
	for name, id := range map[string]string{
		"pounds by a designer in Ghana":    post(accra, &price, &gbp),
		"dollars by a designer in Nigeria": post(lagos, &price, &usd),
	} {
		if _, err := e.s.CreateRequest(ctx, customer, id, in); code(err) != "price_currency_changed" {
			t.Fatalf("a look priced in %s: %v", name, err)
		}
	}
	// The designer names no country: no request, never naira.
	for name, id := range map[string]string{"priced": post(nowhere, &price, &gbp), "unpriced": post(nowhere, nil, nil)} {
		if _, err := e.s.CreateRequest(ctx, customer, id, in); code(err) != "post_unavailable" {
			t.Fatalf("a %s look of a designer with no country: %v", name, err)
		}
	}
}
