package auth

import (
	"testing"
	"time"

	"github.com/google/uuid"
)

func TestClientConsentLinkRoundTripsAndOpensNothingElse(t *testing.T) {
	id, expires := uuid.NewString(), time.Unix(1_900_000_000, 0).UTC()
	token, err := SignClientConsentLink("secret", id, expires)
	if err != nil {
		t.Fatal(err)
	}
	if got, at, err := OpenClientConsentLink("secret", token); err != nil || got != id || !at.Equal(expires) {
		t.Fatalf("open: %v %v %v", got, at, err)
	}
	if _, _, err := OpenClientConsentLink("other", token); err == nil {
		t.Error("a link opened under another secret")
	}
	if _, _, err := OpenConsentLink("secret", token); err == nil {
		t.Error("a client consent link opened as a parent consent link")
	}
	if _, _, err := OpenCopyLink("secret", token); err == nil {
		t.Error("a client consent link opened as a client copy link")
	}
	parent, _ := SignConsentLink("secret", id, expires)
	copyLink, _ := SignCopyLink("secret", id, expires)
	for name, other := range map[string]string{"a parent link": parent, "a copy link": copyLink, "nothing": ""} {
		if _, _, err := OpenClientConsentLink("secret", other); err == nil {
			t.Errorf("%s opened as a client consent link", name)
		}
	}
}
