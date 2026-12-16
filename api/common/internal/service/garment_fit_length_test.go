package service

import (
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// A redraw after the seller's length changed is a new job, and the worker names its glb by job id; the cached fit is keyed by that glb key,
// so a fit drawn at the old length is never shown for the new garment.
func TestAFitDrawnAtTheOldLengthIsNotReusedForTheRedrawnGarment(t *testing.T) {
	measures := map[string]float64{"height": 170, "waist": 70}
	look := model.BodyLook{}
	old := measuresHash(measures, "apparule/media/garment3d/p1/job-old.glb", "female", look)
	redrawn := measuresHash(measures, "apparule/media/garment3d/p1/job-new.glb", "female", look)
	if old == redrawn {
		t.Fatal("a redrawn garment must not share a cached fit with the garment it replaced")
	}
}
