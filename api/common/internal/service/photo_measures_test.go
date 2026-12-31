package service

import (
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// Every photo reading is shown: put right where the first formulas read it far out, marked where a photo reads the measure less well, and never
// when a person typed it. A corrected leg length says it runs to the floor.
func TestEveryPhotoReadingIsShownAndTheLessCertainOnesAreMarked(t *testing.T) {
	women, men, height := "women", "men", 170.0
	copyOf := func(s string) *string { return &s }
	for _, c := range []struct {
		name, method, measure string
		value                 float64
		height                *float64
		now, copyOf           *string
		want                  float64
		marked, floor         bool
	}{
		{"corrected formula", correctedMethod, "trouser_length", 103, &height, &women, nil, 103, true, true},
		{"corrected formula, certain", correctedMethod, "hip", 100, &height, &women, nil, 100, false, false},
		{"first formula, put right", firstMethod, "trouser_length", 80, &height, &women, nil, 105.2, true, true},
		{"first formula, put right, on the men's list now", firstMethod, "shoulder", 36, &height, &men, nil, 44.4, true, false},
		{"first formula, no better fit", firstMethod, "waist", 78, &height, &women, nil, 78, true, false},
		{"first formula, height unknown", firstMethod, "trouser_length", 80, nil, &women, nil, 80, true, false},
		{"copied into a typed set", "manual", "trouser_length", 80.1, nil, &women, copyOf(firstMethod + "/women/170.0"), 105.1, true, true},
		{"copied from a set without list or height", "manual", "trouser_length", 80, nil, &women, copyOf(firstMethod + "//"), 80, true, false},
		{"typed", "manual", "shoulder", 41, &height, &women, nil, 41, false, false},
	} {
		sure := 0.9
		row := &repository.SessionRow{Session: model.Session{Method: c.method, InputHeightCM: c.height, Measurements: []model.Measurement{
			{Name: c.measure, ValueCM: c.value, Source: "pipeline", CopyOf: c.copyOf, Confidence: &sure}}}, Template: &women, ListNow: c.now}
		got := readMeasurements(row)[0]
		if got.ValueCM != c.want || got.LessCertain != c.marked || got.ToFloor != c.floor || got.CopyOf != nil {
			t.Errorf("%s: %v cm, marked %v, to the floor %v; want %v, %v, %v", c.name, got.ValueCM, got.LessCertain, got.ToFloor, c.want, c.marked, c.floor)
		}
		// Apps that don't know the mark ask for a check under 0.7.
		if (*got.Confidence < 0.7) != c.marked {
			t.Errorf("%s: confidence %v", c.name, *got.Confidence)
		}
		if row.Measurements[0].ValueCM != c.value || sure != 0.9 {
			t.Errorf("%s: the stored row changed", c.name)
		}
	}
}

// A less certain reading never covers a value the client typed before it.
func TestALessCertainReadingLeavesAnOlderTypedValueOnShow(t *testing.T) {
	got := latestOf([]model.ClientSession{
		{Measurements: []model.Measurement{{Name: "shoulder", ValueCM: 44, LessCertain: true}, {Name: "thigh", ValueCM: 60, LessCertain: true}, {Name: "hip", ValueCM: 99}}},
		{Measurements: []model.Measurement{{Name: "shoulder", ValueCM: 41}, {Name: "hip", ValueCM: 95}}},
	})
	if len(got) != 3 || got[0].ValueCM != 41 || got[1].ValueCM != 60 || got[2].ValueCM != 99 {
		t.Errorf("latest = %+v", got)
	}
}

// An order placed before the mark existed shows it too, by the list its own measures belong to, and keeps every number.
func TestAnOrderAlreadyPlacedIsMarkedWhenShown(t *testing.T) {
	copyOf := func(method string, missing []string, source string, names ...string) *model.SnapshotValues {
		v := &model.SnapshotValues{Method: method, Missing: missing}
		for _, n := range names {
			v.Measurements = append(v.Measurements, model.SnapshotValue{Name: n, ValueCM: 80, Source: source})
		}
		return v
	}
	for _, c := range []struct {
		name string
		v    *model.SnapshotValues
		want string
	}{
		{"women's list", copyOf(firstMethod, nil, "pipeline", "bust", "waist", "hip"), "waist"},
		{"men's list", copyOf(firstMethod, nil, "pipeline", "chest", "waist", "neck"), "neck"},
		{"men's list, by what it went without", copyOf(firstMethod, []string{"neck"}, "pipeline", "waist", "hip"), ""},
		{"either list", copyOf(firstMethod, nil, "pipeline", "waist", "hip"), "waist"},
		{"from before each value named its source", copyOf(firstMethod, nil, "", "bust", "thigh"), "thigh"},
		{"named typed, from before then", copyOf("manual", nil, "", "bust", "thigh"), "thigh"},
		{"typed", copyOf(firstMethod, nil, "manual_correction", "bust", "thigh"), ""},
		{"erased", &model.SnapshotValues{}, ""},
	} {
		unmarked := markPlaced(c.v)
		if unmarked != (c.want != "") {
			t.Errorf("%s: placed before the mark = %v", c.name, unmarked)
		}
		got := ""
		for _, m := range c.v.Measurements {
			if m.LessCertain {
				got += m.Name
			}
			if m.ValueCM != 80 {
				t.Errorf("%s: the order's %s changed to %v", c.name, m.Name, m.ValueCM)
			}
		}
		if got != c.want {
			t.Errorf("%s: marked %q, want %q", c.name, got, c.want)
		}
	}
}

func TestAnOrderPlacedWithItsMarksIsNotToldAgain(t *testing.T) {
	v := &model.SnapshotValues{Method: correctedMethod, Measurements: []model.SnapshotValue{
		{Name: "shin", Source: "pipeline", LessCertain: true}, {Name: "waist", Source: "pipeline"},
	}}
	if markPlaced(v) {
		t.Error("an order that recorded its marks counts as placed before them")
	}
}

func TestTheFirstMessageNamesTheLessCertainMeasures(t *testing.T) {
	shoulder := model.SnapshotValue{Name: "shoulder", ValueCM: 43.1, LessCertain: true}
	thigh := model.SnapshotValue{Name: "thigh", ValueCM: 58.2, LessCertain: true}
	trousers := model.SnapshotValue{Name: "trouser_length", ValueCM: 101.6, LessCertain: true, ToFloor: true}
	hip := model.SnapshotValue{Name: "hip", ValueCM: 98.4}
	for _, c := range []struct {
		name string
		ms   []model.SnapshotValue
		want string
	}{
		{"none", []model.SnapshotValue{hip}, ""},
		{"one", []model.SnapshotValue{shoulder, hip}, " My shoulder was read from photos and is less certain. You may want to confirm it with me."},
		{"several", []model.SnapshotValue{shoulder, hip, thigh}, " My shoulder and thigh were read from photos and are less certain. You may want to confirm them with me."},
		{"marked and to the floor", []model.SnapshotValue{shoulder, trousers}, " My trouser length is measured to the floor, barefoot. It is not the finished length." +
			" My shoulder and trouser length were read from photos and are less certain. You may want to confirm them with me."},
	} {
		got := openingMessage(&repository.OrderRow{}, model.SnapshotValues{Measurements: c.ms})
		if _, said, _ := strings.Cut(got, "are attached."); said != c.want {
			t.Errorf("%s: the message says %q, want %q", c.name, said, c.want)
		}
		if strings.Contains(got, "43.1") || strings.Contains(got, "101.6") {
			t.Errorf("%s: the message gives a value: %q", c.name, got)
		}
	}
}
