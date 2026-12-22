package outbox

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"reflect"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

type batch struct {
	n   int
	per map[string]int
	err error
}

func batches(bs ...batch) batchFunc {
	return func(context.Context) (int, map[string]int, error) {
		if len(bs) == 0 {
			return 0, nil, nil
		}
		b := bs[0]
		bs = bs[1:]
		return b.n, b.per, b.err
	}
}

func TestFlushPublishesUntilTheOutboxIsEmptyThenWakesOnce(t *testing.T) {
	var woken [][]string
	n, err := flush(context.Background(), batches(
		batch{n: batchSize, per: map[string]int{"apparule.capture.ready": batchSize}},
		batch{n: 3, per: map[string]int{"apparule.capture.ready": 1, "apparule.orders.transition": 2}},
	), func(_ context.Context, events []string) { woken = append(woken, events) })
	if err != nil || n != batchSize+3 {
		t.Fatalf("flush = %d, %v; want %d rows", n, err, batchSize+3)
	}
	want := [][]string{{"apparule.capture.ready", "apparule.orders.transition"}}
	if !reflect.DeepEqual(woken, want) {
		t.Fatalf("woken = %v; want one wake naming each event once: %v", woken, want)
	}
}

func TestFlushWakesNobodyWhenNothingWasSent(t *testing.T) {
	woke := false
	n, err := flush(context.Background(), batches(), func(context.Context, []string) { woke = true })
	if err != nil || n != 0 || woke {
		t.Fatalf("flush = %d, %v, woke %v; want an idle flush to wake nobody", n, err, woke)
	}
}

func TestFlushStillWakesForWhatWasSentBeforeAFailure(t *testing.T) {
	var woken []string
	boom := errors.New("kafka away")
	n, err := flush(context.Background(), batches(
		batch{n: batchSize, per: map[string]int{"apparule.capture.ready": batchSize}},
		batch{err: boom},
	), func(_ context.Context, events []string) { woken = events })
	if !errors.Is(err, boom) || n != batchSize {
		t.Fatalf("flush = %d, %v; want the first batch counted and the error returned", n, err)
	}
	if !reflect.DeepEqual(woken, []string{"apparule.capture.ready"}) {
		t.Fatalf("woken = %v; want the consumers of the first batch settled", woken)
	}
}

type fakeSender struct {
	contract map[string]bool
	write    error
}

func (f fakeSender) Message(_ context.Context, event, key, _ string, _ json.RawMessage) (kafka.Message, error) {
	if f.contract[key] {
		return kafka.Message{}, fmt.Errorf("%w: %s", kafka.ErrContract, event)
	}
	return kafka.Message{Key: key}, nil
}

func (f fakeSender) Write(context.Context, ...kafka.Message) error { return f.write }

var (
	errTooLarge = errors.New("message too large")
	errAway     = errors.New("broker away")
)

func TestSendParksWhatCanNeverBeSentAndRetriesWhatCan(t *testing.T) {
	rows := []repository.OutboxRow{{ID: 1, Key: "bad"}, {ID: 2, Key: "ok"}, {ID: 3, Key: "big"}, {ID: 4, Key: "later"}}
	p := &Publisher{Producer: fakeSender{contract: map[string]bool{"bad": true},
		write: kafka.WriteErrors{nil, kafka.MarkPermanent(errTooLarge), errAway}}}
	out, err := p.send(context.Background(), rows)
	if !errors.Is(err, errAway) {
		t.Fatalf("err = %v, want the broker error that waits for the next pass", err)
	}
	if !reflect.DeepEqual(out.sent, []int64{2}) || len(out.parked) != 2 || out.parked[0].id != 1 || out.parked[1].id != 3 {
		t.Fatalf("sent %v parked %+v, want 2 sent and 1 and 3 parked", out.sent, out.parked)
	}
	if retry := out.retry(rows); len(retry) != 1 || retry[0].ID != 4 {
		t.Fatalf("retry = %+v, want only row 4", retry)
	}
}
