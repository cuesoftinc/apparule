package service

import "testing"

func TestQCCopyNamesTheRefusalOfAnUnreadableCapture(t *testing.T) {
	const want = "We couldn't read your measurements — retake in fitted clothes, arms slightly away, plain background"
	for _, pose := range []string{"front", "side"} {
		if got := qcCopy("not_measurable", pose); got != want {
			t.Fatalf("qcCopy(not_measurable, %s) = %q", pose, got)
		}
	}
	if qcCopy("no_body", "front") != "Make sure your whole body is visible" {
		t.Fatal("no_body copy changed")
	}
}
