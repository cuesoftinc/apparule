package service_test

import (
	"context"
	"encoding/json"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// A request is quoted in its post's own currency, else its designer's own
// country's; a naira default never stands in for either.
func TestRequestCurrencyIsThePostsOrItsDesignersNeverAssumed(t *testing.T) {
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
	price, ghs, gbp := int64(65_000), "GHS", "GBP"
	accra := designer("uid-cur-accra", `{"city":"Accra","state":"","country":"GH"}`)
	leeds := designer("uid-cur-leeds", `{"city":"Leeds","state":"","country":"United Kingdom"}`)
	nowhere := designer("uid-cur-nowhere", `null`)

	for _, c := range []struct {
		name, post, want string
	}{
		{"a look priced in cedi", post(accra, &price, &ghs), "GHS"},
		{"a look priced in pounds by a designer in Ghana", post(accra, &price, &gbp), "GBP"},
		{"an unpriced look of a designer in the United Kingdom", post(leeds, nil, nil), "GBP"},
		{"a priced look of a designer with no country", post(nowhere, &price, &gbp), "GBP"},
	} {
		order, err := e.s.CreateRequest(ctx, customer, c.post, in)
		if err != nil {
			t.Fatalf("%s: %v", c.name, err)
		}
		if order.Currency != c.want {
			t.Fatalf("%s: request in %q, want %s", c.name, order.Currency, c.want)
		}
	}
	// Neither the look nor its designer names a currency: no request, never naira.
	if _, err := e.s.CreateRequest(ctx, customer, post(nowhere, nil, nil), in); code(err) != "post_unavailable" {
		t.Fatalf("an unpriced look of a designer with no country: %v", err)
	}
}
