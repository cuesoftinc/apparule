package service

import (
	"context"
	"testing"
)

// The local seed keeps public avatar URLs where a key goes; signing one as a
// key made the URL load nothing.
func TestMediaURLLeavesAnAbsoluteURLAlone(t *testing.T) {
	s := &Services{}
	for _, u := range []string{"http://192.168.0.2:8333/bucket/media/seed/avatars/a.jpg", "https://cdn.example.com/a.jpg"} {
		if got := s.mediaURL(context.Background())(u); got != u {
			t.Fatalf("%s became %s", u, got)
		}
		if got := s.thumb(context.Background(), &u); got == nil || *got != u {
			t.Fatalf("thumb of %s: %v", u, got)
		}
	}
}
