package service_test

import "testing"

// A price with no currency is in the designer's own country's currency; with
// no country to read it from it is refused, never taken to be naira. A post
// with no price carries no currency.
func TestPostAndReelPricesNeverAssumeNaira(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	e.exec(t, `UPDATE account SET profile_location = NULL WHERE id = $1`, ada.AccountID) // a designer who has named no country
	errCode := func(r srReply) string {
		m, _ := r.json(t)["error"].(map[string]any)
		code, _ := m["code"].(string)
		return code
	}

	// No country on the profile: a bare amount has no currency to be in.
	m := e.upload2(t, ada)
	r := e.call(t, ada, "POST", "/api/v1/posts", map[string]any{"caption": "Linen set", "base_price_cents": 12_000,
		"media": []any{map[string]any{"media_id": m, "alt_text": "Linen"}}})
	if r.Status != 422 || errCode(r) != "price_currency_missing" {
		t.Fatalf("a bare price with no country: %d %s", r.Status, r.Raw)
	}
	reel := e.upload(t, ada, "reel", 10_000)
	r = e.call(t, ada, "POST", "/api/v1/posts", map[string]any{"kind": "reel", "caption": "Runway", "base_price_cents": 12_000,
		"media": []any{map[string]any{"media_id": reel, "alt_text": "Runway look"}}})
	if r.Status != 422 || errCode(r) != "price_currency_missing" {
		t.Fatalf("a bare Reel price with no country: %d %s", r.Status, r.Raw)
	}

	// No price: no currency at all.
	r = e.call(t, ada, "POST", "/api/v1/posts", map[string]any{"caption": "Quote on request",
		"media": []any{map[string]any{"media_id": m, "alt_text": "Linen"}}})
	if r.Status != 201 || r.json(t)["currency"] != "" || r.json(t)["base_price_cents"] != nil {
		t.Fatalf("an unpriced post: %d %s", r.Status, r.Raw)
	}

	// The profile's country prices it: Ghana, so cedis.
	e.exec(t, `UPDATE account SET profile_location = '{"city":"Accra","state":"","country":"GH"}' WHERE id = $1`, ada.AccountID)
	m = e.upload2(t, ada)
	// A price in another currency than the cedi is refused; one in cedi is taken.
	if r = e.call(t, ada, "POST", "/api/v1/posts", map[string]any{"caption": "Kente set", "price": map[string]any{"amount_minor": 90_000, "currency": "USD"},
		"media": []any{map[string]any{"media_id": m, "alt_text": "Kente"}}}); r.Status != 422 || errCode(r) != "price_currency_mismatch" {
		t.Fatalf("dollars from a designer paid in cedi: %d %s", r.Status, r.Raw)
	}
	r = e.call(t, ada, "POST", "/api/v1/posts", map[string]any{"caption": "Kente set", "base_price_cents": 90_000,
		"media": []any{map[string]any{"media_id": m, "alt_text": "Kente"}}})
	if r.Status != 201 || r.json(t)["currency"] != "GHS" || r.json(t)["base_price_cents"].(float64) != 90_000 {
		t.Fatalf("a bare price in Ghana: %d %s", r.Status, r.Raw)
	}
	r = e.postReel(t, ada, reel, "Runway")
	if r.Status != 202 {
		t.Fatalf("an unpriced Reel: %d %s", r.Status, r.Raw)
	}
	r = e.call(t, ada, "POST", "/api/v1/posts", map[string]any{"kind": "reel", "caption": "Runway priced", "base_price_cents": 90_000,
		"media": []any{map[string]any{"media_id": e.upload(t, ada, "reel", 10_000), "alt_text": "Runway look"}}})
	if r.Status != 202 {
		t.Fatalf("a bare Reel price in Ghana: %d %s", r.Status, r.Raw)
	}
	if n := e.scalar(t, `SELECT count(*) FROM post WHERE caption = 'Runway' AND currency IS NULL`); n != 1 {
		t.Fatalf("an unpriced Reel carries a currency: %d", n)
	}
	if n := e.scalar(t, `SELECT count(*) FROM post WHERE caption = 'Runway priced' AND currency = 'GHS' AND base_price_cents = 90000`); n != 1 {
		t.Fatalf("a bare Reel price in Ghana is not in cedis: %d", n)
	}
}

// Earnings with no payment yet read in the designer's own currency, and in
// none when the profile names no country.
func TestEmptyEarningsNeverAssumeNaira(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	e.exec(t, `UPDATE account SET profile_location = NULL WHERE id = $1`, ada.AccountID)
	r := e.call(t, ada, "GET", "/api/v1/designer/earnings", nil)
	if r.Status != 200 || r.json(t)["currency"] != "" {
		t.Fatalf("earnings with no country: %d %s", r.Status, r.Raw)
	}
	e.exec(t, `UPDATE account SET profile_location = '{"city":"","state":"","country":"KE"}' WHERE id = $1`, ada.AccountID)
	r = e.call(t, ada, "GET", "/api/v1/designer/earnings", nil)
	if r.Status != 200 || r.json(t)["currency"] != "KES" {
		t.Fatalf("earnings in Kenya: %d %s", r.Status, r.Raw)
	}
}
