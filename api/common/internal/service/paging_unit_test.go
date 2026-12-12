package service

import (
	"testing"
	"time"
)

func TestClampLimitDefaultsAndCaps(t *testing.T) {
	for raw, want := range map[string]int{"": 20, "0": 20, "-3": 20, "abc": 20, "1": 1, "50": 50, "51": 50, "999": 50} {
		if got := ClampLimit(raw); got != want {
			t.Errorf("ClampLimit(%q) = %d, want %d", raw, got, want)
		}
	}
}

func TestCursorRoundTripAndMalformedStartsOver(t *testing.T) {
	at := time.UnixMicro(1_700_000_000_123_456)
	off, anchor := DecodeCursor(encodeCursor(40, at))
	if off != 40 || !anchor.Equal(at) {
		t.Fatalf("round trip: %d %v", off, anchor)
	}
	if off, anchor := DecodeCursor(encodeCursor(40, time.Time{})); off != 40 || !anchor.IsZero() {
		t.Fatalf("no anchor: %d %v", off, anchor)
	}
	for _, bad := range []string{"", "!!", encodeOffset(-1)} {
		if off, anchor := DecodeCursor(bad); off != 0 || !anchor.IsZero() {
			t.Errorf("DecodeCursor(%q) = %d %v", bad, off, anchor)
		}
	}
}

func TestPageWalkHasNoDuplicatesOrGaps(t *testing.T) {
	items := make([]int, 137)
	for i := range items {
		items[i] = i
	}
	var got []int
	pg := Paging{Limit: 20}
	for range 20 {
		window := items[min(pg.Offset, len(items)):min(len(items), pg.Offset+pg.Limit+1)]
		out := page(window, pg)
		got = append(got, out.Items...)
		if out.NextCursor == nil {
			break
		}
		pg.Offset = DecodeOffset(*out.NextCursor)
	}
	if len(got) != len(items) {
		t.Fatalf("walked %d of %d", len(got), len(items))
	}
	for i, v := range got {
		if v != i {
			t.Fatalf("position %d holds %d", i, v)
		}
	}
	if out := page([]int(nil), pg); out.Items == nil || out.NextCursor != nil {
		t.Fatalf("an empty page is [] with no cursor: %+v", out)
	}
}
