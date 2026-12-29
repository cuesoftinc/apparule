package service

import "slices"

// photoTooFarOut are the measures a photo reads too far out for a tailor, women and men apart: the middle or the average error is 5.0 cm or
// more (the error table of 29 December 2026, 307 made-up bodies against the tailor's definitions). They are never sent to a tailor from a
// photo: they count as not measured until they are typed. A measure leaves the list only when its corrected formula has passed the pass
// marks, for the sessions measured with that formula.
var photoTooFarOut = map[string][]string{
	"women": {"shoulder", "under_bust", "waist", "half_length", "waist_to_knee", "gown_length", "skirt_length", "trouser_length", "thigh", "sleeve_length", "sleeve_width"},
	"men":   {"shoulder", "thigh", "shin", "waist_to_knee", "trouser_length", "sleeve_length", "neck"},
}

// photoUnsafe says whether a photo's reading of a measure is too far out for a tailor. template is the list the session was measured against;
// a session that names none is held to both lists.
func photoUnsafe(template *string, name string) bool {
	if template != nil {
		return slices.Contains(photoTooFarOut[*template], name)
	}
	return slices.Contains(photoTooFarOut["women"], name) || slices.Contains(photoTooFarOut["men"], name)
}
