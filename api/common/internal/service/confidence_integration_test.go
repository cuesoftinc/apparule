package service_test

import (
	"context"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// capture-qc.md §4: a typed measurement has no confidence, because a person's
// own number is not scored.
func TestManualMeasurementsCarryNoConfidence(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	kiki := e.signIn(t, "uid-conf", "conf@example.com")
	ready(e, t, kiki)
	made, err := e.s.CreateManualSession(ctx, kiki, []service.ManualInput{{Name: "bust", ValueCM: 92}, {Name: "waist", ValueCM: 70}}, nil, nil, "")
	if err != nil {
		t.Fatal(err)
	}
	got, err := e.s.Session(ctx, kiki, made.ID)
	if err != nil || len(got.Measurements) != 2 {
		t.Fatalf("read back: %v %+v", err, got)
	}
	for _, m := range got.Measurements {
		if m.Confidence != nil {
			t.Fatalf("%s: a manual row has confidence %v", m.Name, *m.Confidence)
		}
	}
}
