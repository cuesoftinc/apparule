package realtime

import (
	"context"
	"encoding/json"
	"testing"
	"time"

	"github.com/alicebob/miniredis/v2"
	"github.com/redis/go-redis/v9"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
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

func TestRecheckReachesEveryAccountAndCarriesNoRoom(t *testing.T) {
	mr := miniredis.RunT(t)
	r := New(config.Redis{Host: mr.Host(), Port: mr.Port()})
	sub := redis.NewClient(&redis.Options{Addr: mr.Addr()}).Subscribe(context.Background(), Channel("", "a1"), Channel("", "a2"))
	defer sub.Close()
	if _, err := sub.Receive(context.Background()); err != nil {
		t.Fatal(err)
	}
	r.Recheck(context.Background(), []string{"a1", "a2"})
	got := map[string]string{}
	ch := sub.Channel()
	for i := 0; i < 2; i++ {
		select {
		case m := <-ch:
			got[m.Channel] = m.Payload
		case <-time.After(2 * time.Second):
			t.Fatalf("only %d frames: %v", i, got)
		}
	}
	for _, c := range []string{Channel("", "a1"), Channel("", "a2")} {
		if got[c] != `{"t":"rooms.recheck"}` {
			t.Fatalf("%s got %q", c, got[c])
		}
	}
	var none *Redis
	none.Recheck(context.Background(), []string{"a1"})
}

func TestRecheckNeverHoldsTheCaller(t *testing.T) {
	// Nothing listens here: a publish can only fail or wait for its deadline.
	r := New(config.Redis{Host: "127.0.0.1", Port: "1"})
	start := time.Now()
	r.Recheck(context.Background(), []string{"a1", "a2", "a3"})
	if d := time.Since(start); d > 100*time.Millisecond {
		t.Fatalf("Recheck held the caller for %v", d)
	}
}
