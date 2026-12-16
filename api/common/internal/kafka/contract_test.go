package kafka

import (
	"encoding/json"
	"io/fs"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/contract"
	"github.com/cuesoftinc/apparule/api/common/internal/currency"
)

func TestExamplesMatchSchemas(t *testing.T) {
	c, err := LoadContract()
	if err != nil {
		t.Fatal(err)
	}
	names, _ := fs.Glob(contract.Schemas, "examples/*.json")
	if len(names) < len(TopicFor) {
		t.Fatalf("expected an example per event, found %d", len(names))
	}
	seen := map[string]bool{}
	for _, name := range names {
		raw, _ := contract.Schemas.ReadFile(name)
		if err := c.Validate("envelope", raw); err != nil {
			t.Errorf("%s envelope: %v", name, err)
		}
		var env Envelope
		if err := json.Unmarshal(raw, &env); err != nil {
			t.Fatal(err)
		}
		if err := c.Validate(env.Type, env.Data); err != nil {
			t.Errorf("%s data: %v", name, err)
		}
		seen[env.Type] = true
	}
	for event := range TopicFor {
		if !seen[event] {
			t.Errorf("no example for %s", event)
		}
	}
}

func TestRejectsUnknownFieldsAndBadEnums(t *testing.T) {
	c, err := LoadContract()
	if err != nil {
		t.Fatal(err)
	}
	base := `"session_id":"5c2a9d1e-3b4f-4a6c-8d7e-9f0a1b2c3d4e","attempt":1,"method":"mediapipe_2d_v2","thresholds_version":"v","poses":{}`
	cases := map[string]string{
		"unknown field":         `{` + base + `,"status":"failed","error_code":"image_missing","extra":1}`,
		"bad status":            `{` + base + `,"status":"done"}`,
		"failed_qc without qc":  `{` + base + `,"status":"failed_qc"}`,
		"measured without data": `{` + base + `,"status":"measured"}`,
	}
	for name, body := range cases {
		if err := c.Validate(EventCaptureMeasured, []byte(body)); err == nil {
			t.Errorf("%s: expected a validation error", name)
		}
	}
}

func TestEnvelopeVersionIsMajorDotMinor(t *testing.T) {
	c, err := LoadContract()
	if err != nil {
		t.Fatal(err)
	}
	head := `{"type":"apparule.capture.ready","id":"00000000-0000-4000-8000-000000005cce","produced_at":"2026-10-19T10:00:00Z","data":{},`
	for version, ok := range map[string]bool{`"1.0"`: true, `"2.13"`: true, `1`: false, `"1"`: false, `"v1.0"`: false} {
		err := c.Validate("envelope", []byte(head+`"version":`+version+`}`))
		if (err == nil) != ok {
			t.Errorf("version %s: valid=%v, want %v (%v)", version, err == nil, ok, err)
		}
	}
	if err := c.Validate("envelope", []byte(head+`"version":"1.0","request_id":""}`)); err == nil {
		t.Error("an empty request_id must be rejected")
	}
}

func TestEveryEventRidesASharedLane(t *testing.T) {
	lanes := map[string]bool{TopicUploads: true, TopicRequests: true, TopicResults: true}
	for event, topic := range TopicFor {
		if !lanes[topic] || event[:len(Product)] != Product {
			t.Errorf("%s on %s", event, topic)
		}
	}
}

// A delivered order names who is paid: a Paystack recipient or a Stripe
// Connect account, never both and never neither.
func TestPayoutRecipientNamesOneRoute(t *testing.T) {
	c, err := LoadContract()
	if err != nil {
		t.Fatal(err)
	}
	base := func(recipient string) []byte {
		return []byte(`{"request_id":"7a8b9c0d-1e2f-4a3b-8c4d-5e6f7a8b9c0d","transition_id":"3c4d5e6f-7081-4a92-8b3c-4d5e6f708192","from":"shipped","to":"delivered","actor":"customer","occurred_at":"2026-10-19T12:00:00Z","payout_recipient":` + recipient + `}`)
	}
	for recipient, ok := range map[string]bool{
		`{"recipient_code":"RCP_1"}`:                                           true,
		`{"provider":"stripe","account_id":"acct_1Abc"}`:                       true,
		`{"provider":"stripe"}`:                                                false,
		`{"account_id":"acct_1Abc"}`:                                           false,
		`{"recipient_code":"RCP_1","provider":"stripe","account_id":"acct_1"}`: false,
		`{"provider":"paypal","account_id":"acct_1"}`:                          false,
		`{"provider":"stripe","account_id":"bank_1"}`:                          false,
		`{}`: false,
	} {
		if err := c.Validate(EventOrdersTransition, base(recipient)); (err == nil) != ok {
			t.Errorf("%s: accepted=%v, want %v (%v)", recipient, err == nil, ok, err)
		}
	}
}

// A schema must never be narrower than checkout: every currency an order can
// carry (currency.Codes, which Pay requires, through Paystack or Stripe) has
// to pass each event that carries an order amount. A USD order paid through
// Stripe was once rejected here ("value must be 'NGN'") and never settled.
func TestEveryCheckoutCurrencyPassesTheOrderMoneyEvents(t *testing.T) {
	c, err := LoadContract()
	if err != nil {
		t.Fatal(err)
	}
	for _, example := range []string{"orders.transition", "payments.provider_event", "payments.outcome", "ledger.reconcile_requested"} {
		raw, err := contract.Schemas.ReadFile("examples/" + example + ".json")
		if err != nil {
			t.Fatal(err)
		}
		var env struct {
			Type string `json:"type"`
			Data any    `json:"data"`
		}
		if err := json.Unmarshal(raw, &env); err != nil {
			t.Fatal(err)
		}
		for _, code := range currency.Codes() {
			if n := withCurrency(env.Data, code); n == 0 {
				t.Fatalf("%s: example has no money to re-currency", example)
			}
			if _, err := c.ValidateValue(env.Type, env.Data); err != nil {
				t.Errorf("%s in %s: %v", env.Type, code, err)
			}
		}
	}
}

// withCurrency sets the currency of every {amount, currency} object in v and
// returns how many it set.
func withCurrency(v any, code string) int {
	n := 0
	switch x := v.(type) {
	case map[string]any:
		if _, ok := x["amount"]; ok {
			if _, ok := x["currency"]; ok {
				x["currency"] = code
				n++
			}
		}
		for _, e := range x {
			n += withCurrency(e, code)
		}
	case []any:
		for _, e := range x {
			n += withCurrency(e, code)
		}
	}
	return n
}
