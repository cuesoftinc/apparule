package service

import (
	"math"
	"slices"
	"strconv"
	"strings"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// lessCertain are the measures a photo reads less well, women and men apart (the error tables in docs/capture-qc.md, made-up bodies only). They
// are shown and sent like every other value, with a mark: the person and the tailor may want to confirm them. A typed value is never marked.
var lessCertain = map[string][]string{
	"women": {"shoulder", "under_bust", "shoulder_to_waist", "waist", "half_length", "waist_to_knee", "gown_length", "skirt_length", "trouser_length", "thigh", "sleeve_length", "sleeve_width"},
	"men":   {"shoulder", "thigh", "shin", "waist_to_knee", "trouser_length", "sleeve_length", "neck"},
}

// lessCertainConfidence is the most a marked value's confidence may say: apps that don't know the mark ask for a check under 0.7.
const lessCertainConfidence = 0.69

// firstMethod is the estimator whose formulas read some measures far too short or too narrow. Its sets keep what was stored; rereadFits puts
// those measures right when they are read.
const (
	firstMethod     = "mediapipe_2d_v2"
	correctedMethod = "mediapipe_2d_v3"
)

// rereadFits turn a stored reading of firstMethod into the measure, from that reading and the height: share, weight of the reading, weight of the
// height in metres, all of the height. Straight fits on our own made-up bodies (docs/capture-qc.md). A measure without a fit keeps its reading.
var rereadFits = map[string]map[string][3]float64{
	"women": {
		"trouser_length": {0.65113, -0.12858, 0.01644}, "skirt_length": {0.65113, -0.12858, 0.01644}, "gown_length": {0.75207, 0.01915, 0.04944},
		"waist_to_knee": {0.18948, 0.11921, 0.06429}, "thigh": {-0.08184, 1.14893, 0.06727}, "shoulder": {0.13968, 0.85732, -0.03541},
		"sleeve_length": {0.33441, -0.10258, 0.01665}, "half_length": {0.35334, 0.15186, -0.0391},
	},
	"men": {
		"trouser_length": {0.58862, 0.0098, 0.00731}, "neck": {0.38174, 0.22799, -0.12422}, "thigh": {-0.01147, 0.87921, 0.06154},
		"waist_to_knee": {0.06979, 0.59796, 0.04443}, "shoulder": {0.10177, 1.08512, -0.03187}, "sleeve_length": {0.01049, 1.09381, 0.0096},
		"shin": {0.31239, 0.14298, -0.05408},
	},
}

// photoValue is a photo's value of a measure as it is shown and sent.
type photoValue struct {
	cm                   float64
	toFloor, lessCertain bool
}

// listed says whether a list marks a photo reading of the measure; one that isn't known counts as both.
func listed(list *string, name string) bool {
	if list != nil {
		return slices.Contains(lessCertain[*list], name)
	}
	return slices.Contains(lessCertain["women"], name) || slices.Contains(lessCertain["men"], name)
}

// markPlaced marks the readings not known to be typed in the copy an order was placed with, also one from before the mark existed. The numbers stay as placed.
// The copy names no list: its measures, those it went without included, tell which one it was. It says whether the order was placed before the
// mark existed and holds such a reading: its tailor was never told.
func markPlaced(v *model.SnapshotValues) (unmarked bool) {
	recorded := slices.ContainsFunc(v.Measurements, func(m model.SnapshotValue) bool { return m.LessCertain })
	var lists []string
	for list, specs := range Templates {
		has := func(name string) bool {
			return slices.ContainsFunc(specs, func(s MeasureSpec) bool { return s.Name == name })
		}
		if !slices.ContainsFunc(v.Measurements, func(m model.SnapshotValue) bool { return !has(m.Name) }) &&
			!slices.ContainsFunc(v.Missing, func(name string) bool { return !has(name) }) {
			lists = append(lists, list)
		}
	}
	var list *string
	if len(lists) == 1 {
		list = &lists[0]
	}
	for i := range v.Measurements {
		m := &v.Measurements[i]
		// An earlier order doesn't say where a value came from, and one named typed could hold copied photo readings: all are marked. A mark too
		// many does no harm, a wrong cut does.
		if m.Source != "manual_correction" && listed(list, m.Name) {
			m.LessCertain = true
			unmarked = !recorded
		}
	}
	return unmarked
}

// beforeShipping are the states of an order whose cloth may not be cut yet.
var beforeShipping = []string{"requested", "quoted", "paid", "in_progress"}

// photoRead is what a stored photo reading says. scanned is the list the photo was read against,
// now the one its person fills: either marks it, and one that isn't known counts as both. The fit is the scanned list's own, so without that
// list, or without the height, the stored value of firstMethod stands.
func photoRead(method string, scanned, now *string, name string, heightCM *float64, value float64) photoValue {
	corrected := method == correctedMethod
	if method == firstMethod && scanned != nil && heightCM != nil {
		if fit, ok := rereadFits[*scanned][name]; ok {
			h := *heightCM
			value = math.Round((fit[0]*h+fit[1]*value+fit[2]*h*h/100)*10) / 10
			corrected = true
		}
	}
	return photoValue{cm: value, toFloor: corrected && slices.Contains(floorLengths, name), lessCertain: listed(scanned, name) || listed(now, name)}
}

// fileValues is what a set's PDF and CSV hold: each measure once, a correction in place of the reading it corrects, and in place of a less
// certain reading the newest value typed for that measure in any of the person's saved sets, as an order takes it. The file is handed to
// tailors, so it never holds a reading beside or instead of what the person typed.
func fileValues(row *repository.SessionRow, saved []*repository.SessionRow) []model.Measurement {
	typed := map[string]model.Measurement{}
	for _, s := range saved { // newest first
		if s.Status != "complete" {
			continue
		}
		for _, m := range effectiveMeasurements(readMeasurements(s)) {
			if _, newer := typed[m.Name]; !newer && !m.LessCertain && (s.Method == "manual" || m.Source == "manual_correction") {
				m.Source, m.Confidence = "manual_correction", nil
				typed[m.Name] = m
			}
		}
	}
	out := effectiveMeasurements(readMeasurements(row))
	for i, m := range out {
		if own, ok := typed[m.Name]; ok && m.LessCertain {
			out[i] = own
		}
	}
	return out
}

// photoOrigin takes copyOfSQL's "method/list/height" apart; an empty part is one the photo set doesn't have.
func photoOrigin(s string) (method string, list *string, heightCM *float64) {
	method, rest, _ := strings.Cut(s, "/")
	l, h, _ := strings.Cut(rest, "/")
	if l != "" {
		list = &l
	}
	if v, err := strconv.ParseFloat(h, 64); err == nil {
		heightCM = &v
	}
	return method, list, heightCM
}

// readMeasurements is a set's values as every reader gets them: each photo reading put right and marked where it is less certain, one copied into
// a typed set included.
func readMeasurements(row *repository.SessionRow) []model.Measurement {
	read := func(m *model.Measurement, v photoValue) {
		m.ValueCM, m.ToFloor, m.LessCertain = v.cm, m.ToFloor || v.toFloor, v.lessCertain
	}
	out := make([]model.Measurement, len(row.Measurements))
	for i, m := range row.Measurements {
		switch {
		case m.CopyOf != nil:
			method, list, height := photoOrigin(*m.CopyOf)
			read(&m, photoRead(method, list, row.ListNow, m.Name, height, m.ValueCM))
		case row.Method != "manual" && m.Source != "manual_correction":
			read(&m, photoRead(row.Method, row.Template, row.ListNow, m.Name, row.InputHeightCM, m.ValueCM))
		}
		if m.LessCertain && (m.Confidence == nil || *m.Confidence > lessCertainConfidence) {
			c := lessCertainConfidence
			m.Confidence = &c
		}
		m.CopyOf = nil
		out[i] = m
	}
	return out
}
