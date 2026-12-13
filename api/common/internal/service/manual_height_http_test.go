package service_test

import (
	"testing"
)

func tapeBody(extra map[string]any) map[string]any {
	body := map[string]any{"method": "manual", "measurements": []any{
		map[string]any{"name": "bust", "value_cm": 90.0},
		map[string]any{"name": "waist", "value_cm": 70.0},
		map[string]any{"name": "hip", "value_cm": 96.0},
	}}
	for k, v := range extra {
		body[k] = v
	}
	return body
}

// R130: hand-entered measurements carry a height and an optional weight.
func TestAManualSessionStoresItsHeightAndWeight(t *testing.T) {
	e := srSetup(t)
	cara := e.cbPerson(t, "cara")
	r := e.call(t, cara, "POST", "/api/v1/me/sessions", tapeBody(map[string]any{"input_height_cm": 168.04, "input_weight_kg": 62.46}))
	if r.Status != 201 {
		t.Fatalf("create: %d %s", r.Status, r.Raw)
	}
	got := r.json(t)
	if got["input_height_cm"] != 168.0 || got["input_weight_kg"] != 62.5 || got["method"] != "manual" || got["weight_missing"] != false {
		t.Fatalf("session %v", got)
	}
	if n := e.scalar(t, `SELECT count(*) FROM measurement_session WHERE id = $1 AND input_height_cm = 168.0 AND input_weight_kg = 62.5`, got["id"]); n != 1 {
		t.Fatalf("stored rows %d", n)
	}
}

// An old app build sends no height: the session stays valid and carries none.
func TestAManualSessionWithoutAHeightStillWorks(t *testing.T) {
	e := srSetup(t)
	cara := e.cbPerson(t, "cara")
	r := e.call(t, cara, "POST", "/api/v1/me/sessions", tapeBody(nil))
	if r.Status != 201 {
		t.Fatalf("create: %d %s", r.Status, r.Raw)
	}
	got := r.json(t)
	if got["input_height_cm"] != nil || got["input_weight_kg"] != nil {
		t.Fatalf("session %v", got)
	}
}

func TestAManualSessionHeightAndWeightUseTheCaptureRanges(t *testing.T) {
	e := srSetup(t)
	cara := e.cbPerson(t, "cara")
	for _, extra := range []map[string]any{
		{"input_height_cm": 99.9}, {"input_height_cm": 230.1}, {"input_height_cm": 0},
		{"input_height_cm": 168, "input_weight_kg": 24.9}, {"input_height_cm": 168, "input_weight_kg": 300.1},
	} {
		if r := e.call(t, cara, "POST", "/api/v1/me/sessions", tapeBody(extra)); r.Status != 422 {
			t.Errorf("%v: %d %s", extra, r.Status, r.Raw)
		}
	}
	for _, extra := range []map[string]any{{"input_height_cm": 100, "input_weight_kg": 25}, {"input_height_cm": 230, "input_weight_kg": 300}} {
		if r := e.call(t, cara, "POST", "/api/v1/me/sessions", tapeBody(extra)); r.Status != 201 {
			t.Errorf("%v: %d %s", extra, r.Status, r.Raw)
		}
	}
	if n := e.scalar(t, `SELECT count(*) FROM measurement_session WHERE customer_id = $1`, cara.SelfCustomerID); n != 2 {
		t.Errorf("sessions stored %d, want 2", n)
	}
}

func TestADesignersClientManualSessionStoresItsHeight(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	id := e.newClient(t, ada, "Zainab Bello")
	r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/sessions", tapeBody(map[string]any{"input_height_cm": 172, "input_weight_kg": 70}))
	if r.Status != 201 {
		t.Fatalf("create: %d %s", r.Status, r.Raw)
	}
	if got := r.json(t); got["input_height_cm"] != 172.0 || got["input_weight_kg"] != 70.0 {
		t.Fatalf("session %v", got)
	}
	if r := e.call(t, ada, "POST", "/api/v1/designer/clients/"+id+"/sessions", tapeBody(map[string]any{"input_height_cm": 90})); r.Status != 422 {
		t.Fatalf("short height: %d %s", r.Status, r.Raw)
	}
}
