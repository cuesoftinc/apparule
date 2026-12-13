package auth

import (
	"testing"
	"time"

	"github.com/google/uuid"
)

func TestCopyLinkRoundTripsAndOpensNothingElse(t *testing.T) {
	id, expires := uuid.NewString(), time.Unix(1_900_000_000, 0).UTC()
	token, err := SignCopyLink("secret", id, expires)
	if err != nil {
		t.Fatal(err)
	}
	if got, at, err := OpenCopyLink("secret", token); err != nil || got != id || !at.Equal(expires) {
		t.Fatalf("open: %v %v %v", got, at, err)
	}
	if _, _, err := OpenCopyLink("other", token); err == nil {
		t.Error("a link opened under another secret")
	}
	if _, _, err := OpenConsentLink("secret", token); err == nil {
		t.Error("a client copy link opened as a parent consent link")
	}
	consent, _ := SignConsentLink("secret", id, expires)
	if _, _, err := OpenCopyLink("secret", consent); err == nil {
		t.Error("a parent consent link opened as a client copy link")
	}
}
