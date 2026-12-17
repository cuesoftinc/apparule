package service_test

import (
	"context"
	"testing"
)

// segmentation's capture.measured carries the tone it read from the front photo in meta.skin_tone; the session keeps it
// and the body's look reads it as the default tone.
func TestTheSkinToneInACaptureResultBecomesTheBodysDefaultTone(t *testing.T) {
	e := setup(t)
	p := e.signIn(t, "uid-skin", "skin@example.com")
	pendingSaveMeta(t, e, p, map[string]any{"height_suspect": false, "ms": 1800, "skin_tone": "very_deep"})
	body, err := e.s.BodyModel(context.Background(), p)
	if err != nil {
		t.Fatal(err)
	}
	if body.Look.SkinTone != "very_deep" || body.Look.SkinToneSource != "photo" || body.Look.SkinToneChosen {
		t.Fatalf("look %+v", body.Look)
	}
}
