package service_test

import (
	"encoding/json"
	"io"
	"net/http"
	"strings"
	"testing"
)

// paystackBankList answers Paystack's GET /bank in tests: two Nigerian
// banks, a deleted one and a duplicate over two cursor pages, and one
// Ghanaian bank.
func paystackBankList(r *http.Request) *http.Response {
	page := map[string]any{"status": true, "data": []map[string]any{}, "meta": map[string]any{"next": nil}}
	switch r.URL.Query().Get("country") {
	case "nigeria":
		if r.URL.Query().Get("next") == "" {
			page["data"] = []map[string]any{
				{"name": "Zenith Bank", "code": "057", "active": true, "is_deleted": false},
				{"name": "Old Bank", "code": "999", "active": true, "is_deleted": true},
			}
			page["meta"] = map[string]any{"next": "page-2"}
		} else {
			page["data"] = []map[string]any{
				{"name": "Guaranty Trust Bank", "code": "058", "active": true, "is_deleted": false},
				{"name": "Zenith Bank", "code": "057", "active": true, "is_deleted": false},
			}
		}
	case "ghana":
		page["data"] = []map[string]any{{"name": "GCB Bank", "code": "040100", "active": true, "is_deleted": false}}
	}
	raw, _ := json.Marshal(page)
	return &http.Response{StatusCode: http.StatusOK, Header: http.Header{"Content-Type": {"application/json"}},
		Body: io.NopCloser(strings.NewReader(string(raw))), Request: r}
}

func TestTryOnReadsThePostsGarmentAndSavesTheCallersChoice(t *testing.T) {
	g := glueSetup(t)
	ada, viewer, bola := g.maker(t, "ada"), g.person(t, "viewer"), g.maker(t, "bola")
	post := g.post(t, ada, "Mermaid dress\nhand-beaded", 1)
	g.exec(t, `UPDATE post SET base_price_cents = 14800000, currency = 'GHS', turnaround_days = 14 WHERE id = $1`, post)
	g.exec(t, `UPDATE account SET profile_location = '{"city":"Accra","state":"","country":"GH"}' WHERE id = $1`, ada.AccountID)

	// Before the designer describes the garment: the post's own terms, no options.
	st, look := g.call(t, viewer, "GET", "/posts/"+post+"/try-on", nil)
	if st != 200 || look["title"] != "Mermaid dress" || look["city"] != "Accra" || look["lead_days"] != float64(14) ||
		len(look["fabrics"].([]any)) != 0 || len(look["fit_points"].([]any)) != 0 || look["render_url"] != nil || look["choice"] != nil {
		t.Fatalf("bare look: %d %v", st, look)
	}
	if price := look["price"].(map[string]any); price["amount_minor"] != float64(14800000) || price["currency"] != "GHS" {
		t.Fatalf("price: %v", look["price"])
	}
	if d := look["designer"].(map[string]any); d["username"] != ada.Username {
		t.Fatalf("designer: %v", d)
	}

	garment := map[string]any{
		"title":      "Ankara Mermaid Dress",
		"fabrics":    []map[string]any{{"id": "ankara", "name": "Ankara"}, {"id": "lace", "name": "Lace"}},
		"colours":    []map[string]any{{"id": "indigo", "name": "Indigo Mist", "tone": "indigo"}},
		"fit_points": []map[string]any{{"region": "bust", "garment_max_cm": 94}, {"region": "hips", "garment_max_cm": 102}},
		"size_label": "Size 12", "size_note": "Made to measure adds room at the hips.",
	}
	if st, body := g.call(t, viewer, "PUT", "/posts/"+post+"/try-on", garment); st != 403 {
		t.Fatalf("a customer describes a garment: %d %v", st, body)
	}
	if st, body := g.call(t, bola, "PUT", "/posts/"+post+"/try-on", garment); st != 403 || glueErrCode(body) != "forbidden" {
		t.Fatalf("another designer describes the garment: %d %v", st, body)
	}
	bad := map[string]any{"colours": []map[string]any{{"id": "teal", "name": "Teal", "tone": "teal"}}}
	if st, body := g.call(t, ada, "PUT", "/posts/"+post+"/try-on", bad); st != 422 {
		t.Fatalf("a tone the app cannot draw: %d %v", st, body)
	}
	twice := map[string]any{"fit_points": []map[string]any{{"region": "waist", "garment_max_cm": 70}, {"region": "waist", "garment_max_cm": 72}}}
	if st, _ := g.call(t, ada, "PUT", "/posts/"+post+"/try-on", twice); st != 422 {
		t.Fatalf("one region twice: %d", st)
	}
	if st, body := g.call(t, ada, "PUT", "/posts/"+post+"/try-on", garment); st != 200 || body["title"] != "Ankara Mermaid Dress" {
		t.Fatalf("describe: %d %v", st, body)
	}

	_, look = g.call(t, viewer, "GET", "/posts/"+post+"/try-on", nil)
	fabrics, points := look["fabrics"].([]any), look["fit_points"].([]any)
	if len(fabrics) != 2 || fabrics[1].(map[string]any)["id"] != "lace" || len(points) != 2 ||
		points[1].(map[string]any)["garment_max_cm"] != float64(102) || look["size_label"] != "Size 12" {
		t.Fatalf("described look: %v", look)
	}
	if c := look["colours"].([]any)[0].(map[string]any); c["tone"] != "indigo" || c["name"] != "Indigo Mist" {
		t.Fatalf("colour: %v", c)
	}

	// The choice must be one the garment offers.
	if st, body := g.call(t, viewer, "PUT", "/posts/"+post+"/try-on/choice", map[string]any{"fabric_id": "silk"}); st != 422 {
		t.Fatalf("a fabric the look lacks: %d %v", st, body)
	}
	if st, body := g.call(t, viewer, "PUT", "/posts/"+post+"/try-on/choice", map[string]any{"colour_id": "rose"}); st != 422 {
		t.Fatalf("a colour the look lacks: %d %v", st, body)
	}
	st, choice := g.call(t, viewer, "PUT", "/posts/"+post+"/try-on/choice", map[string]any{"fabric_id": "lace", "colour_id": "indigo"})
	if st != 200 || choice["fabric_id"] != "lace" || choice["colour_id"] != "indigo" {
		t.Fatalf("save: %d %v", st, choice)
	}
	if n := g.count(t, `SELECT count(*) FROM try_on_choice WHERE account_id = $1 AND post_id = $2 AND fabric_id = 'lace' AND colour_id = 'indigo'`, viewer.AccountID, post); n != 1 {
		t.Fatalf("choice stored: %d", n)
	}
	g.call(t, viewer, "PUT", "/posts/"+post+"/try-on/choice", map[string]any{"fabric_id": "ankara", "colour_id": nil})
	_, look = g.call(t, viewer, "GET", "/posts/"+post+"/try-on", nil)
	if c, _ := look["choice"].(map[string]any); c == nil || c["fabric_id"] != "ankara" || c["colour_id"] != nil {
		t.Fatalf("saved choice reads back: %v", look["choice"])
	}
	// Each person reads only their own choice.
	if _, other := g.call(t, bola, "GET", "/posts/"+post+"/try-on", nil); other["choice"] != nil {
		t.Fatalf("another account's choice leaked: %v", other["choice"])
	}

	// A post the caller cannot see has no look.
	g.call(t, viewer, "POST", "/blocks/"+ada.Username, nil)
	if st, _ := g.call(t, viewer, "GET", "/posts/"+post+"/try-on", nil); st != 404 {
		t.Fatalf("blocked designer's look: %d", st)
	}
	if st, _ := g.call(t, viewer, "PUT", "/posts/"+post+"/try-on/choice", map[string]any{"fabric_id": "lace"}); st != 404 {
		t.Fatalf("save on a blocked designer's look: %d", st)
	}
	if st, _ := g.call(t, nil, "GET", "/posts/"+post+"/try-on", nil); st != 401 {
		t.Fatalf("signed out: %d", st)
	}
	if st, _ := g.call(t, bola, "GET", "/posts/00000000-0000-0000-0000-000000000000/try-on", nil); st != 404 {
		t.Fatalf("missing post: %d", st)
	}
}

func TestReferenceDataServesCountriesRatesAndTheProvidersBanks(t *testing.T) {
	g := glueSetup(t)
	viewer, ada := g.person(t, "viewer"), g.maker(t, "ada")

	st, page := g.call(t, viewer, "GET", "/countries", nil)
	countries := glueItems(t, page)
	if st != 200 || len(countries) < 190 {
		t.Fatalf("countries: %d %d", st, len(countries))
	}
	byCode := map[string]map[string]any{}
	for _, c := range countries {
		byCode[c["code"].(string)] = c
	}
	for code, want := range map[string][2]string{"NG": {"Nigeria", "NGN"}, "JP": {"Japan", "JPY"}, "DE": {"Germany", "EUR"}, "BR": {"Brazil", "BRL"}} {
		if c := byCode[code]; c == nil || c["name"] != want[0] || c["currency"] != want[1] {
			t.Fatalf("%s: %v", code, c)
		}
	}
	if byCode["ZZ"] != nil || byCode["EU"] != nil {
		t.Fatal("a region that is not a country is listed")
	}

	st, rates := g.call(t, viewer, "GET", "/fx-rates", nil)
	if st != 200 || rates["base"] != "NGN" {
		t.Fatalf("fx-rates: %d %v", st, rates)
	}
	per := map[string]float64{}
	for _, r := range rates["rates"].([]any) {
		m := r.(map[string]any)
		per[m["currency"].(string)] = m["per_unit"].(float64)
	}
	if per["NGN"] != 1 || per["USD"] != 1500 || per["GBP"] != 1650 || per["KES"] != 12 {
		t.Fatalf("rates: %v", per)
	}

	if st, _ := g.call(t, viewer, "GET", "/designer/banks?country=NG", nil); st != 403 {
		t.Fatalf("a customer reads payout banks: %d", st)
	}
	if st, _ := g.call(t, ada, "GET", "/designer/banks?country=XX", nil); st != 422 {
		t.Fatalf("an unknown country: %d", st)
	}
	st, page = g.call(t, ada, "GET", "/designer/banks?country=ng", nil)
	banks := glueItems(t, page)
	if st != 200 || len(banks) != 2 || banks[0]["code"] != "058" || banks[0]["name"] != "Guaranty Trust Bank" || banks[1]["code"] != "057" || banks[0]["country"] != "NG" {
		t.Fatalf("NG banks (both pages, no deleted or repeated bank): %d %v", st, banks)
	}
	if _, page = g.call(t, ada, "GET", "/designer/banks?country=JP", nil); len(glueItems(t, page)) != 0 {
		t.Fatalf("a country the provider does not pay out to: %v", page)
	}

	// The account is checked against the provider's list, and the stored name is the provider's.
	if st, body := g.call(t, ada, "POST", "/designer/payout-account", map[string]any{"bank_code": "011", "account_number": "0123456789"}); st != 422 {
		t.Fatalf("a bank the provider does not list: %d %v", st, body)
	}
	if st, body := g.call(t, ada, "POST", "/designer/payout-account", map[string]any{"country": "NG", "bank_code": "040100", "account_number": "0123456789"}); st != 422 {
		t.Fatalf("a Ghanaian bank named for Nigeria: %d %v", st, body)
	}
	if st, body := g.call(t, ada, "POST", "/designer/payout-account", map[string]any{"bank_code": "040100", "account_number": "0123456789"}); st != 202 {
		t.Fatalf("a bank found in any country the provider pays out to: %d %v", st, body)
	}
	if st, body := g.call(t, ada, "POST", "/designer/payout-account", map[string]any{"country": "NG", "bank_code": "058", "account_number": "0123456789"}); st != 202 || body["bank_name"] != "Guaranty Trust Bank" {
		t.Fatalf("submit: %d %v", st, body)
	}
	if n := g.count(t, `SELECT count(*) FROM designer_profile WHERE id = $1 AND bank_code = '058' AND bank_name = 'Guaranty Trust Bank'`, *ada.DesignerID); n != 1 {
		t.Fatalf("stored bank: %d", n)
	}
	if st, body := g.call(t, ada, "GET", "/designer/payout-account", nil); st != 200 || body["bank_code"] != "058" || body["bank_name"] != "Guaranty Trust Bank" {
		t.Fatalf("the account reads back the submitted bank: %d %v", st, body)
	}
}
