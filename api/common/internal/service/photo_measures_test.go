package service

import (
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
