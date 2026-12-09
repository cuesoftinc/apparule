package service

import (
	"encoding/json"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

func f64(v float64) *float64 { return &v }

func TestValidWeight(t *testing.T) {
	for _, ok := range []*float64{nil, f64(25), f64(68.5), f64(300)} {
		if err := validWeight(ok); err != nil {
			t.Errorf("validWeight(%v) = %v, want nil", ok, err)
		}
	}
	for _, bad := range []float64{24.9, 300.1, 0, -5} {
		if err := validWeight(&bad); err == nil {
			t.Errorf("validWeight(%v) accepted", bad)
		}
	}
}

func sessionRow(method string, weight *float64, meta string) *repository.SessionRow {
	row := &repository.SessionRow{}
	row.ID, row.Method, row.InputWeightKG = "s1", method, weight
	row.InputHeightCM = f64(168)
	if meta != "" {
		row.PipelineMeta = json.RawMessage(meta)
	}
	return row
}

func TestCaptureReadyPayloadWeight(t *testing.T) {
	with := captureReadyPayload(sessionRow("mediapipe_2d_v2", f64(68.5), ""), 1, "women", nil)
	if with["weight_kg"] != 68.5 {
		t.Errorf("with weight: weight_kg = %v, want 68.5", with["weight_kg"])
	}
	if with["height_cm"] != 168.0 {
		t.Errorf("height_cm = %v", with["height_cm"])
	}
	without := captureReadyPayload(sessionRow("mediapipe_2d_v2", nil, ""), 1, "women", nil)
	if _, has := without["weight_kg"]; has {
		t.Errorf("without weight: weight_kg must be absent, got %v", without["weight_kg"])
	}
}

func TestWeightMissing(t *testing.T) {
	cases := []struct {
		name string
		row  *repository.SessionRow
		want bool
	}{
		{"scan without weight", sessionRow("mediapipe_2d_v2", nil, ""), true},
		{"scan with weight", sessionRow("mediapipe_2d_v2", f64(70), ""), false},
		{"tape entry never asks", sessionRow("manual", nil, ""), false},
		{"result flag true wins", sessionRow("anny_fit_v1", f64(70), `{"weight_missing":true}`), true},
		{"result flag false wins", sessionRow("anny_fit_v1", nil, `{"weight_missing":false}`), false},
	}
	for _, c := range cases {
		if got := weightMissing(c.row); got != c.want {
			t.Errorf("%s: weightMissing = %v, want %v", c.name, got, c.want)
		}
		if got := view(c.row).WeightMissing; got != c.want {
			t.Errorf("%s: view().WeightMissing = %v, want %v", c.name, got, c.want)
		}
	}
}

func TestViewCarriesWeight(t *testing.T) {
	out := view(sessionRow("mediapipe_2d_v2", f64(68.5), ""))
	b, _ := json.Marshal(out)
	var got map[string]any
	_ = json.Unmarshal(b, &got)
	if got["input_weight_kg"] != 68.5 || got["weight_missing"] != false {
		t.Errorf("wire = %v", got)
	}
}
