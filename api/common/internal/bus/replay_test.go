package bus

import (
	"context"
	"errors"
	"strings"
	"sync"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
)

// fakeHold is a hold subscription: a pull leases what is not leased, an ack
// removes, a release hands back.
type fakeHold struct {
	mu     sync.Mutex
	msgs   []Held
	leased map[string]bool
	acked  []string
	ackErr error
}

func (f *fakeHold) Pull(context.Context) ([]Held, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	var out []Held
	for _, m := range f.msgs {
		if !f.leased[m.AckID] {
			f.leased[m.AckID] = true
			out = append(out, m)
		}
	}
	return out, nil
}

func (f *fakeHold) Ack(_ context.Context, ackID string) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.ackErr != nil {
		return f.ackErr
	}
	f.acked = append(f.acked, ackID)
	kept := f.msgs[:0]
	for _, m := range f.msgs {
		if m.AckID != ackID {
			kept = append(kept, m)
		}
	}
	f.msgs = kept
	return nil
}

func (f *fakeHold) Release(_ context.Context, ackIDs []string) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	for _, id := range ackIDs {
		delete(f.leased, id)
	}
	return nil
}

func newFakeHold(t *testing.T) *fakeHold {
	attrs := func(id string) map[string]string {
		return map[string]string{"type": kafka.EventPaymentsOutcome, "request_id": "r1", "refused_reason": ReasonRoute,
			"refused_route": "/internal/pubsub/results", "refused_message_id": id}
	}
	return &fakeHold{leased: map[string]bool{}, msgs: []Held{
		{AckID: "a1", ID: "h1", Data: example(t, "payments.outcome"), Attributes: attrs("m1")},
		{AckID: "a2", ID: "h2", Data: example(t, "capture.measured"), Attributes: map[string]string{"type": kafka.EventCaptureMeasured}},
		{AckID: "a3", ID: "h3", Data: []byte(`{"type":"expendit.import.ready"}`), Attributes: map[string]string{}},
	}}
}

type published struct {
	suffix string
	data   []byte
	attrs  map[string]string
}

func recordPublish(out *[]published, mu *sync.Mutex, err error) Republish {
	return func(_ context.Context, suffix string, data []byte, attrs map[string]string) error {
		if err != nil {
			return err
		}
		mu.Lock()
		defer mu.Unlock()
		*out = append(*out, published{suffix, data, attrs})
		return nil
	}
}

func TestReplaySendsTheHeldMessageToItsOwnTopicThenRemovesIt(t *testing.T) {
	hold := newFakeHold(t)
	var out []published
	logs := captureLogs(t)
	if _, err := Replay(context.Background(), hold, recordPublish(&out, &sync.Mutex{}, nil), "h1"); err != nil {
		t.Fatal(err)
	}
	if len(out) != 1 || out[0].suffix != "payments" || string(out[0].data) != string(example(t, "payments.outcome")) {
		t.Fatalf("published %+v; want the original payment outcome once, to the payments topic", out)
	}
	a := out[0].attrs
	if a["type"] != kafka.EventPaymentsOutcome || a["request_id"] != "r1" || a["replayed_from"] != "h1" || a["refused_route"] != "" {
		t.Fatalf("attributes %v; want the original ones without refused_*", a)
	}
	if len(hold.acked) != 1 || hold.acked[0] != "a1" || len(hold.msgs) != 2 {
		t.Fatalf("acked %v left %d; want only the replayed one removed", hold.acked, len(hold.msgs))
	}
	if len(hold.leased) != 0 && (hold.leased["a2"] || hold.leased["a3"]) {
		t.Fatal("the other held messages were left leased")
	}
	if line := logLine(t, logs, "dead message replayed"); line["level"] != "INFO" || line["held_id"] != "h1" || line["topic"] != "payments" {
		t.Fatalf("replayed line %v", line)
	}
	if strings.Contains(logs.String(), "4500000") {
		t.Fatal("a log line carried the message body")
	}
}

func TestReplayLeavesTheMessageHeldWhenItCannotBeSent(t *testing.T) {
	hold := newFakeHold(t)
	if _, err := Replay(context.Background(), hold, recordPublish(new([]published), &sync.Mutex{}, errors.New("pubsub away")), "h1"); err == nil {
		t.Fatal("want an error when the publish fails")
	}
	if len(hold.acked) != 0 || len(hold.msgs) != 3 || hold.leased["a1"] {
		t.Fatal("a message whose publish failed left the hold, or stayed leased")
	}
	if _, err := Replay(context.Background(), hold, recordPublish(new([]published), &sync.Mutex{}, nil), "h3"); err == nil || len(hold.msgs) != 3 {
		t.Fatalf("a type no topic carries: err %v, %d held; want an error and still held", err, len(hold.msgs))
	}
}

func TestReplayOfAnIDNotHeldSaysSo(t *testing.T) {
	_, err := Replay(context.Background(), newFakeHold(t), recordPublish(new([]published), &sync.Mutex{}, nil), "gone")
	if !errors.Is(err, ErrNotHeld) {
		t.Fatalf("err %v; want ErrNotHeld", err)
	}
}

func TestTwoReplaysOfOneIDAtOnceSendItOnce(t *testing.T) {
	hold := newFakeHold(t)
	var out []published
	var mu sync.Mutex
	errs := make(chan error, 2)
	var wg sync.WaitGroup
	for range 2 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			_, err := Replay(context.Background(), hold, recordPublish(&out, &mu, nil), "h1")
			errs <- err
		}()
	}
	wg.Wait()
	close(errs)
	var ok, notHeld int
	for err := range errs {
		switch {
		case err == nil:
			ok++
		case errors.Is(err, ErrNotHeld):
			notHeld++
		default:
			t.Fatal(err)
		}
	}
	if ok != 1 || notHeld != 1 || len(out) != 1 {
		t.Fatalf("ok %d not held %d published %d; want one replay, the other told it is not held", ok, notHeld, len(out))
	}
}

func TestReplayThatCannotRemoveItSaysReplayingAgainIsSafe(t *testing.T) {
	hold := newFakeHold(t)
	hold.ackErr = errors.New("ack failed")
	_, err := Replay(context.Background(), hold, recordPublish(new([]published), &sync.Mutex{}, nil), "h1")
	if err == nil || !strings.Contains(err.Error(), "replaying it again is safe") {
		t.Fatalf("err %v", err)
	}
}

func TestEveryEventHasATopicToReplayTo(t *testing.T) {
	for event := range kafka.TopicFor {
		if TopicSuffix(event) == "" {
			t.Errorf("%s has no Pub/Sub topic, so a held one could never be replayed", event)
		}
	}
	if TopicSuffix(kafka.EventPaymentsOutcome) != "payments" || TopicSuffix(kafka.EventCaptureMeasured) != "results" {
		t.Fatal("money events go to payments, the rest to their lane")
	}
}
