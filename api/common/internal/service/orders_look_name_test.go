package service

import "testing"

func TestLookNameKeepsNotificationsShort(t *testing.T) {
	cases := map[string]string{
		"Ankara wrap dress — made to measure":                         "Ankara wrap dress",
		"Refuter look: emerald satin evening gown, hand-beaded":       "Refuter look: emerald satin evening gown",
		"Line one\nline two":                                          "Line one",
		"Emerald satin evening gown with beaded neckline and a train": "Emerald satin evening gown with beaded neckline…",
		"  Plain look  ": "Plain look",
	}
	for in, want := range cases {
		if got := lookName(in); got != want {
			t.Errorf("lookName(%q) = %q, want %q", in, got, want)
		}
	}
}
