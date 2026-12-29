package service

import (
	"slices"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// photoTooFarOut are the measures a photo reads too far out for a tailor, women and men apart: the middle or the average error is 5.0 cm or
// more on made-up bodies against the tailor's definitions (29 December 2026; women's shoulder to waist on the second source of bodies only).
// They are never sent to a tailor from a photo: they count as not measured until they are typed. A measure leaves the list only when its
// corrected formula has passed the pass marks, for the sessions measured with that formula.
var photoTooFarOut = map[string][]string{
	"women": {"shoulder", "under_bust", "shoulder_to_waist", "waist", "half_length", "waist_to_knee", "gown_length", "skirt_length", "trouser_length", "thigh", "sleeve_length", "sleeve_width"},
	"men":   {"shoulder", "thigh", "shin", "waist_to_knee", "trouser_length", "sleeve_length", "neck"},
}

// photoUnsafe says whether a photo's reading of a measure is too far out for a tailor: on the list it was scanned against, or on the list its
// person fills now. Either list refuses it; one that isn't known counts as both.
func photoUnsafe(scanned, now *string, name string) bool {
	refuses := func(list *string) bool {
		if list != nil {
			return slices.Contains(photoTooFarOut[*list], name)
		}
		return slices.Contains(photoTooFarOut["women"], name) || slices.Contains(photoTooFarOut["men"], name)
	}
	return refuses(scanned) || refuses(now)
}

// tailorMarked is a set's values with every photo reading too far out for a tailor marked, one copied into a typed set included.
func tailorMarked(row *repository.SessionRow) []model.Measurement {
	out := make([]model.Measurement, len(row.Measurements))
	for i, m := range row.Measurements {
		switch {
		case m.CopyOf != nil:
			template := m.CopyOf
			if *template == "" {
				template = nil
			}
			m.NotForTailor = photoUnsafe(template, row.ListNow, m.Name)
		case row.Method != "manual" && m.Source != "manual_correction":
			m.NotForTailor = photoUnsafe(row.Template, row.ListNow, m.Name)
		}
		m.CopyOf = nil
		out[i] = m
	}
	return out
}

// forTailor is a set's values without the marked ones: what a client book, a client's copy and an export hold.
func forTailor(row *repository.SessionRow) []model.Measurement {
	return slices.DeleteFunc(tailorMarked(row), func(m model.Measurement) bool { return m.NotForTailor })
}
