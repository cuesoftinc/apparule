package bus

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"sync"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
)

// testBlobs is the staging bucket the replay tests' real envelopes point into.
var testBlobs = newStagingBlobs()

// fakeHold is a hold subscription: a pull leases what is not leased, an ack
// removes, a release hands back.
type fakeHold struct {
	mu     sync.Mutex
	msgs   []Held
	leased map[string]bool
	acked  []string
	ackErr error
	limit  int // most messages one pull returns (0: all)
}

func (f *fakeHold) Pull(context.Context) ([]Held, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	var out []Held
	for _, m := range f.msgs {
		if f.limit > 0 && len(out) == f.limit {
			break
		}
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
	delete(f.leased, ackID)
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
		{AckID: "a1", ID: "h1", Data: realEnvelope(t, testBlobs, "payments.outcome"), Attributes: attrs("m1")},
		{AckID: "a2", ID: "h2", Data: realEnvelope(t, testBlobs, "capture.measured"), Attributes: map[string]string{"type": kafka.EventCaptureMeasured}},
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
	original := hold.msgs[1].Data
	var out []published
	logs := captureLogs(t)
	if _, err := Replay(context.Background(), hold, recordPublish(&out, &sync.Mutex{}, nil), noVouch, testBlobs, "h2"); err != nil {
		t.Fatal(err)
	}
	if len(out) != 1 || out[0].suffix != "results" || string(out[0].data) != string(original) {
		t.Fatalf("published %+v; want the original capture result once, to the results topic", out)
	}
	a := out[0].attrs
	if a["type"] != kafka.EventCaptureMeasured || a["replayed_from"] != "h2" || a["refused_route"] != "" {
		t.Fatalf("attributes %v; want the original ones without refused_*", a)
	}
	if len(hold.acked) != 1 || hold.acked[0] != "a2" || len(hold.msgs) != 2 {
		t.Fatalf("acked %v left %d; want only the replayed one removed", hold.acked, len(hold.msgs))
	}
	if hold.leased["a1"] || hold.leased["a3"] {
		t.Fatal("the other held messages were left leased")
	}
	if line := logLine(t, logs, "dead message replayed"); line["level"] != "INFO" || line["held_id"] != "h2" || line["topic"] != "results" {
		t.Fatalf("replayed line %v", line)
	}
}

// Only commerce may decide money: a held payment outcome (perhaps forged onto
// the dead-letter topic by another worker) is never published again.
func TestReplayNeverSendsAMoneyEvent(t *testing.T) {
	hold := newFakeHold(t)
	var out []published
	_, err := Replay(context.Background(), hold, recordPublish(&out, &sync.Mutex{}, nil), noVouch, testBlobs, "h1")
	if !errors.Is(err, ErrMoneyHeld) {
		t.Fatalf("err %v; want ErrMoneyHeld", err)
	}
	if len(out) != 0 || len(hold.acked) != 0 || len(hold.msgs) != 3 || hold.leased["a1"] {
		t.Fatalf("published %d acked %v held %d; want nothing sent and the money event still held, unleased", len(out), hold.acked, len(hold.msgs))
	}
}

func TestResolveRemovesAHeldMoneyEventOnlyOnceItsOutcomeIsApplied(t *testing.T) {
	hold := newFakeHold(t)
	logs := captureLogs(t)
	notYet := func(context.Context, Held) (bool, error) { return false, nil }
	if _, err := Resolve(context.Background(), hold, notYet, "h1"); !errors.Is(err, ErrNotApplied) {
		t.Fatalf("err %v; want ErrNotApplied", err)
	}
	if len(hold.msgs) != 3 || hold.leased["a1"] {
		t.Fatal("an unapplied money event left the hold, or stayed leased")
	}
	broken := func(context.Context, Held) (bool, error) { return false, errors.New("db away") }
	if _, err := Resolve(context.Background(), hold, broken, "h1"); err == nil || len(hold.msgs) != 3 {
		t.Fatalf("err %v held %d; want an error and still held", err, len(hold.msgs))
	}
	applied := func(_ context.Context, m Held) (bool, error) { return m.ID == "h1", nil }
	if _, err := Resolve(context.Background(), hold, applied, "h2"); err == nil || len(hold.msgs) != 3 {
		t.Fatalf("resolving a non-money message: err %v held %d; want refused (it is replayed instead)", err, len(hold.msgs))
	}
	if _, err := Resolve(context.Background(), hold, applied, "h1"); err != nil {
		t.Fatal(err)
	}
	if len(hold.acked) != 1 || hold.acked[0] != "a1" || len(hold.msgs) != 2 {
		t.Fatalf("acked %v held %d; want only the applied money event removed", hold.acked, len(hold.msgs))
	}
	if line := logLine(t, logs, "held money event resolved"); line["held_id"] != "h1" {
		t.Fatalf("resolved line %v", line)
	}
	if strings.Contains(logs.String(), "4500000") {
		t.Fatal("a log line carried the message body")
	}
}

// After an incident the hold can keep far more than one pull returns: the
// search must reach the message, not pull the same first batch again.
func TestReplayFindsAMessageFarBeyondTheFirstPull(t *testing.T) {
	hold := &fakeHold{leased: map[string]bool{}, limit: 100}
	for i := range 450 {
		hold.msgs = append(hold.msgs, Held{AckID: fmt.Sprintf("a%d", i), ID: fmt.Sprintf("h%d", i),
			Data: realEnvelope(t, testBlobs, "capture.measured"), Attributes: map[string]string{"type": kafka.EventCaptureMeasured}})
	}
	var out []published
	if _, err := Replay(context.Background(), hold, recordPublish(&out, &sync.Mutex{}, nil), noVouch, testBlobs, "h449"); err != nil {
		t.Fatal(err)
	}
	if len(out) != 1 || len(hold.msgs) != 449 {
		t.Fatalf("published %d held %d; want the last message replayed", len(out), len(hold.msgs))
	}
	if len(hold.leased) != 0 {
		t.Fatalf("%d messages left leased; want every other one handed back", len(hold.leased))
	}
}

func TestReplayLeavesTheMessageHeldWhenItCannotBeSent(t *testing.T) {
	hold := newFakeHold(t)
	if _, err := Replay(context.Background(), hold, recordPublish(new([]published), &sync.Mutex{}, errors.New("pubsub away")), noVouch, testBlobs, "h2"); err == nil {
		t.Fatal("want an error when the publish fails")
	}
	if len(hold.acked) != 0 || len(hold.msgs) != 3 || hold.leased["a2"] {
		t.Fatal("a message whose publish failed left the hold, or stayed leased")
	}
	if _, err := Replay(context.Background(), hold, recordPublish(new([]published), &sync.Mutex{}, nil), noVouch, testBlobs, "h3"); err == nil || len(hold.msgs) != 3 {
		t.Fatalf("a type no topic carries: err %v, %d held; want an error and still held", err, len(hold.msgs))
	}
}

func TestReplayOfAnIDNotHeldSaysSo(t *testing.T) {
	_, err := Replay(context.Background(), newFakeHold(t), recordPublish(new([]published), &sync.Mutex{}, nil), noVouch, testBlobs, "gone")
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
			_, err := Replay(context.Background(), hold, recordPublish(&out, &mu, nil), noVouch, testBlobs, "h2")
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
	_, err := Replay(context.Background(), hold, recordPublish(new([]published), &sync.Mutex{}, nil), noVouch, testBlobs, "h2")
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

func TestTheHoldSweepRemovesOnlyAppliedMoneyEventsAndNeverPublishes(t *testing.T) {
	hold := newFakeHold(t)
	hold.limit = 1 // the sweep must walk past the first pull
	hold.msgs = append(hold.msgs, Held{AckID: "a4", ID: "h4", Data: realEnvelope(t, testBlobs, "payments.outcome"), Attributes: map[string]string{}})
	applied := func(_ context.Context, m Held) (bool, error) {
		if m.ID == "h4" {
			return false, errors.New("db away")
		}
		return m.ID == "h1", nil
	}
	resolved, left, err := ResolveApplied(context.Background(), hold, applied)
	if err != nil {
		t.Fatal(err)
	}
	if resolved != 1 || left != 3 || len(hold.acked) != 1 || hold.acked[0] != "a1" {
		t.Fatalf("resolved %d left %d acked %v; want only the applied money event removed", resolved, left, hold.acked)
	}
	if len(hold.leased) != 0 {
		t.Fatalf("%d left leased; want everything else handed back", len(hold.leased))
	}
}

var noVouch Vouch = func(context.Context, Held) (bool, error) { return false, nil }

// The dead-letter topic is open to every worker: a held command bound for a
// topic only common may publish to is replayed only when common's own outbox
// vouches for it, and an uploads message never (only the uploads service sends those).
func TestReplaySendsACommandOnlyWhenItsOwnPublisherVouchesForIt(t *testing.T) {
	cmd := Held{AckID: "c1", ID: "hc", Data: realEnvelope(t, testBlobs, "payments.provider_event"), Attributes: map[string]string{}}
	upl := Held{AckID: "u1", ID: "hu", Data: realEnvelope(t, testBlobs, "media.uploaded"), Attributes: map[string]string{}}
	hold := &fakeHold{leased: map[string]bool{}, msgs: []Held{cmd, upl}}
	var out []published
	publish := recordPublish(&out, &sync.Mutex{}, nil)
	if _, err := Replay(context.Background(), hold, publish, noVouch, testBlobs, "hc"); !errors.Is(err, ErrUnvouched) {
		t.Fatalf("unvouched command: err %v; want ErrUnvouched", err)
	}
	broken := func(context.Context, Held) (bool, error) { return false, errors.New("db away") }
	if _, err := Replay(context.Background(), hold, publish, broken, testBlobs, "hc"); err == nil {
		t.Fatal("want an error when the outbox cannot be read")
	}
	yes := func(_ context.Context, m Held) (bool, error) { return true, nil }
	if _, err := Replay(context.Background(), hold, publish, yes, testBlobs, "hu"); !errors.Is(err, ErrUnvouched) {
		t.Fatalf("uploads message: err %v; want ErrUnvouched even when vouched", err)
	}
	if len(out) != 0 || len(hold.msgs) != 2 || len(hold.leased) != 0 {
		t.Fatalf("published %d held %d leased %d; want nothing sent, both held, none leased", len(out), len(hold.msgs), len(hold.leased))
	}
	if _, err := Replay(context.Background(), hold, publish, yes, testBlobs, "hc"); err != nil {
		t.Fatal(err)
	}
	if len(out) != 1 || out[0].suffix != "requests" || len(hold.msgs) != 1 {
		t.Fatalf("published %+v held %d; want the vouched command sent to requests and removed", out, len(hold.msgs))
	}
}

// Replay routes by the type inside the envelope it checked, never by the held copy's attributes.
func TestReplayTakesTheTypeFromTheEnvelopeNotTheHeldAttributes(t *testing.T) {
	m := Held{AckID: "x1", ID: "hx", Data: realEnvelope(t, testBlobs, "capture.measured"), Attributes: map[string]string{"type": kafka.EventPaymentsOutcome}}
	hold := &fakeHold{leased: map[string]bool{}, msgs: []Held{m}}
	var out []published
	if _, err := Replay(context.Background(), hold, recordPublish(&out, &sync.Mutex{}, nil), noVouch, testBlobs, "hx"); err != nil {
		t.Fatal(err)
	}
	if len(out) != 1 || out[0].attrs["type"] != kafka.EventCaptureMeasured {
		t.Fatalf("published %+v; want the envelope's type on the attributes", out)
	}
}
