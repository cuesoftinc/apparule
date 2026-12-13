package localseed

import (
	"bytes"
	"image"
	"image/jpeg"
	"math"
	"testing"
)

func TestCropCoverKeepsTheAspect(t *testing.T) {
	var buf bytes.Buffer
	if err := jpeg.Encode(&buf, image.NewRGBA(image.Rect(0, 0, 1350, 1688)), nil); err != nil {
		t.Fatal(err)
	}
	for _, aspect := range []float64{weekAspect, eventAspect, liveAspect} {
		_, w, h, err := cropCover(buf.Bytes(), aspect, 0.3)
		if err != nil || math.Abs(float64(w)/float64(h)-aspect) > 0.01 {
			t.Fatalf("aspect %.3f cut to %dx%d (%v)", aspect, w, h, err)
		}
	}
}
