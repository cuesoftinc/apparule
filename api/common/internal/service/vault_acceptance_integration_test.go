package service_test

import (
	"context"
	"encoding/json"
	"net/http"
	"reflect"
	"sort"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// flows/vault.md §5: a changed height never touches an older session, and
// centimetres are the only unit the API stores or serves.

func TestAChangedHeightLeavesEarlierSessionsAsTheyWere(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	kiki := e.signIn(t, "uid-height", "height@example.com")
	ready(e, t, kiki)

	first, err := e.s.CreateCapture(ctx, kiki, 168, nil, "height-1")
	if err != nil {
		t.Fatal(err)
	}
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `UPDATE measurement_session SET status = 'complete' WHERE id = $1`, first.ID); err != nil {
			return err
		}
		for i, m := range []struct {
			name string
			cm   float64
		}{{"bust", 92}, {"waist", 74}, {"hip", 100}} {
			if _, err := tx.Exec(ctx, `INSERT INTO measurement (session_id, workspace_id, position, name, value_cm, source) VALUES ($1, $2, $3, $4, $5, 'pipeline')`,
				first.ID, kiki.WorkspaceID, i, m.name, m.cm); err != nil {
				return err
			}
		}
		return nil
	})
	before, err := e.s.Session(ctx, kiki, first.ID)
	if err != nil || before.InputHeightCM == nil || *before.InputHeightCM != 168 || len(before.Measurements) != 3 {
		t.Fatalf("the first session: %+v %v", before, err)
	}

	// A later capture at another height, and a correction on it, leave the first as it was.
	second, err := e.s.CreateCapture(ctx, kiki, 181, nil, "height-2")
	if err != nil {
		t.Fatal(err)
	}
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE measurement_session SET status = 'pending_save' WHERE id = $1`, second.ID)
		return err
	})
	if _, err := e.s.AppendCorrections(ctx, kiki, second.ID, []service.ManualInput{{Name: "waist", ValueCM: 80}}); err != nil {
		t.Fatal(err)
	}

	// Retrying the first create with a new height replays the first session; it is not re-scaled and no third session appears.
	replay, err := e.s.CreateCapture(ctx, kiki, 190, nil, "height-1")
	if err != nil || replay.ID != first.ID {
		t.Fatalf("a retried create: %+v %v", replay, err)
	}
	if n := scalar[int](t, e, `SELECT count(*) FROM measurement_session WHERE customer_id = $1`, kiki.SelfCustomerID); n != 2 {
		t.Fatalf("sessions after the retry: %d, want 2", n)
	}

	after, err := e.s.Session(ctx, kiki, first.ID)
	if err != nil {
		t.Fatal(err)
	}
	if after.InputHeightCM == nil || *after.InputHeightCM != 168 || !reflect.DeepEqual(before.Measurements, after.Measurements) {
		t.Fatalf("the first session changed: before %+v after %+v", before, after)
	}
	if h := scalar[float64](t, e, `SELECT input_height_cm::float8 FROM measurement_session WHERE id = $1`, second.ID); h != 181 {
		t.Fatalf("the second session's height: %v", h)
	}
}

func TestMeasurementsAreStoredAndServedInCentimetresOnly(t *testing.T) {
	e := srSetup(t)
	ada := e.user(t, "centimetres")
	ready(e.env, t, ada)

	// 36 in typed on a client reaches the API as 91.44 cm and is kept to a tenth.
	created := e.call(t, ada, "POST", "/api/v1/me/sessions", map[string]any{"method": "manual", "measurements": []map[string]any{
		{"name": "bust", "value_cm": 91.44}, {"name": "waist", "value_cm": 71.12}}})
	if created.Status != http.StatusCreated {
		t.Fatalf("create: %d %s", created.Status, created.Raw)
	}
	id := created.json(t)["id"].(string)

	keys := func(m map[string]any) []string {
		var out []string
		for k := range m {
			out = append(out, k)
		}
		sort.Strings(out)
		return out
	}
	read := func() map[string]any {
		r := e.call(t, ada, "GET", "/api/v1/sessions/"+id, nil)
		if r.Status != http.StatusOK {
			t.Fatalf("read: %d %s", r.Status, r.Raw)
		}
		return r.json(t)
	}
	first := read()
	for _, k := range keys(first) {
		switch k {
		case "unit", "units", "display_unit":
			t.Fatalf("the session carries a unit: %v", keys(first))
		}
	}
	got := map[string]float64{}
	for _, raw := range first["measurements"].([]any) {
		m := raw.(map[string]any)
		if want := []string{"confidence", "id", "name", "session_id", "source", "value_cm"}; !reflect.DeepEqual(keys(m), want) {
			t.Fatalf("a measurement's fields are %v, want %v", keys(m), want)
		}
		got[m["name"].(string)] = m["value_cm"].(float64)
	}
	if got["bust"] != 91.4 || got["waist"] != 71.1 {
		t.Fatalf("stored values: %v", got)
	}

	// Reading is a pure view: nothing about it changes the stored values, however often it is read.
	a, _ := json.Marshal(first)
	b, _ := json.Marshal(read())
	if string(a) != string(b) {
		t.Fatalf("a second read differs:\n%s\n%s", a, b)
	}
	if list := e.call(t, ada, "GET", "/api/v1/me/sessions", nil); list.Status != http.StatusOK {
		t.Fatalf("list: %d %s", list.Status, list.Raw)
	}
}
