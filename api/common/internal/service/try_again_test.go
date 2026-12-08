package service

import (
	"testing"
	"time"
)

func TestTryAgainInNamesTheWait(t *testing.T) {
	for _, c := range []struct {
		wait time.Duration
		want string
	}{
		{0, "Try again in 1 minute."},
		{30 * time.Second, "Try again in 1 minute."},
		{61 * time.Second, "Try again in 2 minutes."},
		{119 * time.Minute, "Try again in 119 minutes."},
		{2 * time.Hour, "Try again in 2 hours."},
		{5*time.Hour + time.Minute, "Try again in 6 hours."},
	} {
		if got := tryAgainIn(c.wait); got != c.want {
			t.Errorf("tryAgainIn(%v) = %q, want %q", c.wait, got, c.want)
		}
	}
}
