package service

import "testing"

func TestSquareWithinAcceptsAPercentOfRounding(t *testing.T) {
	for _, c := range []struct {
		w, h int
		want bool
	}{
		{1024, 1024, true}, {1024, 1023, true}, {1023, 1024, true}, {1000, 990, true}, {1000, 989, false},
		{1536, 2048, false}, {2048, 1536, false}, {100, 100, true}, {1, 1, true}, {0, 0, false}, {0, 500, false}, {500, 0, false},
	} {
		if got := squareWithin(c.w, c.h); got != c.want {
			t.Errorf("squareWithin(%d, %d) = %v, want %v", c.w, c.h, got, c.want)
		}
	}
}

func TestSameKey(t *testing.T) {
	a, b, a2 := "x", "y", "x"
	for _, c := range []struct {
		x, y *string
		want bool
	}{{nil, nil, true}, {&a, nil, false}, {nil, &a, false}, {&a, &b, false}, {&a, &a2, true}} {
		if sameKey(c.x, c.y) != c.want {
			t.Errorf("sameKey(%v, %v) != %v", c.x, c.y, c.want)
		}
	}
}
