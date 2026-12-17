package service_test

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"reflect"
	"sort"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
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

// capture-qc.md §4: a measured session keeps the confidence the pipeline reported for each value; a typed or corrected
// value has none (human truth is not scored), and the API says null, not zero.
func TestConfidenceIsStoredForMeasuredRowsAndNullForManualOnes(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	p := e.signIn(t, "uid-confidence", "confidence@example.com")
	ready(e, t, p)

	started, err := e.s.CreateCapture(ctx, p, 168, nil, "confidence-1")
	if err != nil {
		t.Fatal(err)
	}
	dir := "apparule/test/tmp/confidence/"
	e.deliver(t, kafka.EventCaptureUploaded, map[string]any{"ticket_id": claimsOf(t, started.Upload.Ticket).JTI, "account_id": p.AccountID,
		"session_id": started.ID, "poses": map[string]any{"front": image(dir + "front.jpg"), "side": image(dir + "side.jpg")}}, e.s.OnCaptureUploaded)
	e.deliver(t, kafka.EventCaptureMeasured, map[string]any{"session_id": started.ID, "attempt": 1, "status": "measured", "method": "mediapipe_2d_v2",
		"thresholds_version": "qc-test", "poses": map[string]string{"front": "accepted", "side": "accepted"},
		"measurements": []map[string]any{{"name": "bust", "value_cm": 91.2, "confidence": 0.74}, {"name": "waist", "value_cm": 74.8, "confidence": 0.62}},
		"meta":         map[string]any{"height_suspect": false}}, e.s.OnCaptureMeasured)
	if _, err := e.s.AppendCorrections(ctx, p, started.ID, []service.ManualInput{{Name: "hip", ValueCM: 99}}); err != nil {
		t.Fatal(err)
	}
	manual, err := e.s.CreateManualSession(ctx, p, []service.ManualInput{{Name: "bust", ValueCM: 90}}, nil, nil, "confidence-manual")
	if err != nil {
		t.Fatal(err)
	}

	conf := func(id string) map[string]*float64 {
		s, err := e.s.Session(ctx, p, id)
		if err != nil {
			t.Fatal(err)
		}
		out := map[string]*float64{}
		for _, m := range s.Measurements {
			out[m.Name+"/"+m.Source] = m.Confidence
		}
		return out
	}
	measured := conf(started.ID)
	if c := measured["bust/pipeline"]; c == nil || *c != 0.74 {
		t.Fatalf("the measured bust's confidence: %v", measured)
	}
	if c := measured["waist/pipeline"]; c == nil || *c != 0.62 {
		t.Fatalf("the measured waist's confidence: %v", measured)
	}
	if c, ok := measured["hip/manual_correction"]; !ok || c != nil {
		t.Fatalf("a correction carries no confidence: %v", measured)
	}
	// A typed session's rows are stored with source "pipeline" (the schema has no other value) and method "manual".
	if c, ok := conf(manual.ID)["bust/pipeline"]; !ok || c != nil || manual.Method != "manual" {
		t.Fatalf("a typed session carries no confidence: %v", conf(manual.ID))
	}
}

// capture-qc.md §5: each session keeps the thresholds version its own result carried, so a later capture under retuned thresholds
// leaves an earlier session as it was.
func TestASessionKeepsTheThresholdsVersionItWasMeasuredUnder(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	p := e.signIn(t, "uid-thresholds", "thresholds@example.com")
	ready(e, t, p)

	measure := func(n int, version string) string {
		started, err := e.s.CreateCapture(ctx, p, 168, nil, fmt.Sprintf("thresholds-%d", n))
		if err != nil {
			t.Fatal(err)
		}
		dir := fmt.Sprintf("apparule/test/tmp/thresholds/%d/", n)
		e.deliver(t, kafka.EventCaptureUploaded, map[string]any{"ticket_id": claimsOf(t, started.Upload.Ticket).JTI, "account_id": p.AccountID,
			"session_id": started.ID, "poses": map[string]any{"front": image(dir + "front.jpg"), "side": image(dir + "side.jpg")}}, e.s.OnCaptureUploaded)
		e.deliver(t, kafka.EventCaptureMeasured, map[string]any{"session_id": started.ID, "attempt": 1, "status": "measured", "method": "mediapipe_2d_v2",
			"thresholds_version": version, "poses": map[string]string{"front": "accepted", "side": "accepted"},
			"measurements": []map[string]any{{"name": "bust", "value_cm": 91.2, "confidence": 0.8}},
			"meta":         map[string]any{"height_suspect": false}}, e.s.OnCaptureMeasured)
		return started.ID
	}
	versionOf := func(id string) string {
		s, err := e.s.Session(ctx, p, id)
		if err != nil {
			t.Fatal(err)
		}
		var meta struct {
			QC struct {
				ThresholdsVersion string `json:"thresholds_version"`
			} `json:"qc"`
		}
		if err := json.Unmarshal(s.PipelineMeta, &meta); err != nil {
			t.Fatal(err)
		}
		return meta.QC.ThresholdsVersion
	}
	old := measure(1, "qc-old")
	fresh := measure(2, "qc-new")
	if got := versionOf(old); got != "qc-old" {
		t.Fatalf("the earlier session's thresholds version: %q", got)
	}
	if got := versionOf(fresh); got != "qc-new" {
		t.Fatalf("the later session's thresholds version: %q", got)
	}
}
