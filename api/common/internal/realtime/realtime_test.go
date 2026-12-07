package realtime

import (
	"encoding/json"
	"testing"
)

func TestFrameIsAPointerAndNothingElse(t *testing.T) {
	var got map[string]string
	if err := json.Unmarshal(Frame("conv-1", "msg-1"), &got); err != nil {
		t.Fatal(err)
	}
	if len(got) != 3 || got["t"] != "inbox.updated" || got["conversation_id"] != "conv-1" || got["message_id"] != "msg-1" {
		t.Fatalf("frame: %v", got)
	}
}

func TestChannelCarriesThePrefix(t *testing.T) {
	if got := Channel("", "a1"); got != "rt:acct:a1" {
		t.Fatalf("channel %q", got)
	}
	if got := Channel("apparule", "a1"); got != "apparule:rt:acct:a1" {
		t.Fatalf("channel %q", got)
	}
	var none *Redis
	none.Ping(nil, []string{"a1"}, "c", "m") //nolint:staticcheck // a nil publisher drops pings
}
