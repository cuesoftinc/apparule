package bus

import (
	"context"
	"encoding/json"
	"errors"
	"io/fs"
	"net/http"
	"regexp"
	"sort"
	"strings"
	"sync"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/contract"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

// stagingBlobs is the staging bucket in memory, named as staging names it: real
// envelopes point at gs://sandbox-e306a.firebasestorage.app/apparule/stg/compute/<id>.json.
type stagingBlobs struct {
	mu      sync.Mutex
	objects map[string][]byte
	copyErr error
}

func newStagingBlobs() *stagingBlobs { return &stagingBlobs{objects: map[string][]byte{}} }

func (b *stagingBlobs) Bucket() string { return "sandbox-e306a.firebasestorage.app" }
func (b *stagingBlobs) Prefix() string { return "apparule/stg" }
func (b *stagingBlobs) Put(_ context.Context, key string, data []byte, _ string) error {
	b.mu.Lock()
	defer b.mu.Unlock()
	b.objects[key] = append([]byte(nil), data...)
	return nil
}
func (b *stagingBlobs) Get(_ context.Context, key string) ([]byte, error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	d, ok := b.objects[key]
	if !ok {
		return nil, storage.ErrMissing
	}
	return d, nil
}
func (b *stagingBlobs) Copy(_ context.Context, src, dst string) error {
	b.mu.Lock()
	defer b.mu.Unlock()
	if b.copyErr != nil {
		return b.copyErr
	}
	d, ok := b.objects[src]
	if !ok {
		return storage.ErrMissing
	}
	b.objects[dst] = d
	return nil
}

// expire is the compute/ lifecycle rule after a day.
func (b *stagingBlobs) expire() {
	b.mu.Lock()
	defer b.mu.Unlock()
	for k := range b.objects {
		if strings.HasPrefix(k, "apparule/stg/compute/") {
			delete(b.objects, k)
		}
	}
}

// realEnvelope is the envelope a real producer sends for the contract example
// name: built by common's own producer (kafka.Builder.Message), so its data is
// a claim check under compute/ and the message carries only the pointer, as
// every event on Apparule's buses does.
func realEnvelope(t *testing.T, blobs *stagingBlobs, name string) []byte {
	t.Helper()
	var ex struct {
		Type      string          `json:"type"`
		RequestID string          `json:"request_id"`
		Data      json.RawMessage `json:"data"`
	}
	if err := json.Unmarshal(example(t, name), &ex); err != nil {
		t.Fatal(err)
	}
	c, err := kafka.LoadContract()
	if err != nil {
		t.Fatal(err)
	}
	m, err := kafka.NewBuilder(c, blobs).Message(context.Background(), ex.Type, "k", ex.RequestID, ex.Data)
	if err != nil {
		t.Fatal(err)
	}
	return m.Value
}

func refOf(t *testing.T, raw []byte) kafka.ObjectRef {
	t.Helper()
	h := readHeld(raw)
	if h.DataRef == nil || h.Data != nil {
		t.Fatalf("not a claim-check envelope: %s", raw)
	}
	return *h.DataRef
}

func TestRealEnvelopesCarryOnlyAPointerUnderCompute(t *testing.T) {
	blobs := newStagingBlobs()
	ref := refOf(t, realEnvelope(t, blobs, "payments.outcome"))
	if !regexp.MustCompile(`^apparule/stg/compute/[0-9a-f-]{36}\.json$`).MatchString(ref.Key) || ref.Bucket != "sandbox-e306a.firebasestorage.app" {
		t.Fatalf("claim check %+v is not shaped as staging's", ref)
	}
}

func TestKeepDataCopiesAMoneyClaimCheckAndPointsTheHeldCopyAtIt(t *testing.T) {
	blobs := newStagingBlobs()
	raw := realEnvelope(t, blobs, "payments.outcome")
	src := refOf(t, raw).Key
	kept, state, err := KeepData(context.Background(), blobs, raw)
	if err != nil || state != HeldCopied {
		t.Fatalf("state %q, err %v; want copied", state, err)
	}
	dst := refOf(t, kept).Key
	if dst != strings.Replace(src, "/compute/", "/held/", 1) {
		t.Fatalf("held copy points at %s; want the held/ copy of %s", dst, src)
	}
	blobs.expire() // a day later
	if _, data, err := HeldEnvelopeData(context.Background(), blobs, kept); err != nil || !json.Valid(data) {
		t.Fatalf("held data after a day: %v", err)
	}
	if HeldType(kept) != kafka.EventPaymentsOutcome {
		t.Fatalf("type %q", HeldType(kept))
	}
}

func TestKeepDataNeverCopiesAPhotoOrAnythingItCannotName(t *testing.T) {
	for _, name := range []string{"media.uploaded", "capture.uploaded", "tryon.render_requested", "body.mesh_requested"} {
		blobs := newStagingBlobs()
		raw := realEnvelope(t, blobs, name)
		before := len(blobs.objects)
		kept, state, err := KeepData(context.Background(), blobs, raw)
		if err != nil || state != HeldPointer || string(kept) != string(raw) || len(blobs.objects) != before {
			t.Fatalf("%s: state %q, err %v, objects %d->%d; want the pointer only and nothing copied", name, state, err, before, len(blobs.objects))
		}
	}
	blobs := newStagingBlobs()
	unknown := []byte(`{"type":"expendit.import.ready","version":"1.0","id":"x","produced_at":"2026-12-26T00:00:00Z",` +
		`"data_ref":{"bucket":"b","key":"apparule/stg/compute/x.json"}}`)
	blobs.objects["apparule/stg/compute/x.json"] = []byte(`{}`)
	if _, state, _ := KeepData(context.Background(), blobs, unknown); state != HeldPointer {
		t.Fatalf("an event the contract does not know: %q; want pointer", state)
	}
	outside := []byte(`{"type":"apparule.payments.outcome","version":"1.0","id":"x","produced_at":"2026-12-26T00:00:00Z",` +
		`"data_ref":{"bucket":"b","key":"apparule/stg/media/x.json"}}`)
	if _, state, _ := KeepData(context.Background(), blobs, outside); state != HeldPointer {
		t.Fatalf("a claim check outside compute/: %q; want pointer", state)
	}
}

func TestKeepDataSaysWhenTheDataIsAlreadyGoneOrCannotBeCopiedNow(t *testing.T) {
	blobs := newStagingBlobs()
	raw := realEnvelope(t, blobs, "orders.transition")
	blobs.expire()
	if _, state, err := KeepData(context.Background(), blobs, raw); err != nil || state != HeldMissing {
		t.Fatalf("state %q, err %v; want missing", state, err)
	}
	blobs = newStagingBlobs()
	raw = realEnvelope(t, blobs, "orders.transition")
	blobs.copyErr = errors.New("storage away")
	if kept, state, err := KeepData(context.Background(), blobs, raw); err == nil || state != HeldPending || string(kept) != string(raw) {
		t.Fatalf("state %q, err %v; want pending with the message as it came", state, err)
	}
}

func TestPushHoldsARefusedPaymentPointingAtItsHeldCopy(t *testing.T) {
	blobs := newStagingBlobs()
	raw := realEnvelope(t, blobs, "payments.outcome")
	push, handled := typedRig(t)
	push.Only = []string{kafka.EventCaptureMeasured}
	var held []heldMsg
	push.Hold = holdInto(&held, nil)
	push.Keep = func(ctx context.Context, raw []byte) ([]byte, string, error) { return KeepData(ctx, blobs, raw) }
	logs := captureLogs(t)
	if code := servePush(push, "/internal/pubsub/uploads", pushOf(raw)); code != http.StatusNoContent || len(handled) != 0 {
		t.Fatalf("status %d, handled %v; want 204, held, never handled", code, handled)
	}
	if len(held) != 1 || held[0].attrs[HeldDataAttr] != HeldCopied || !strings.Contains(refOf(t, held[0].data).Key, "/held/") {
		t.Fatalf("held %+v; want one copy pointing at held/, marked copied", held)
	}
	if kept := logLine(t, logs, "refused message kept for replay"); kept[HeldDataAttr] != HeldCopied {
		t.Fatalf("kept line %v; want held_data=copied", kept)
	}
}

func TestPushMarksAPhotoAndGoneDataForAPerson(t *testing.T) {
	blobs := newStagingBlobs()
	photo := realEnvelope(t, blobs, "media.uploaded")
	gone := realEnvelope(t, blobs, "orders.transition")
	delete(blobs.objects, refOf(t, gone).Key)
	for _, tc := range []struct {
		raw   []byte
		state string
	}{{photo, HeldPointer}, {gone, HeldMissing}} {
		push, _ := typedRig(t)
		push.Only = []string{kafka.EventCaptureMeasured}
		var held []heldMsg
		push.Hold = holdInto(&held, nil)
		push.Keep = func(ctx context.Context, raw []byte) ([]byte, string, error) { return KeepData(ctx, blobs, raw) }
		logs := captureLogs(t)
		servePush(push, "/internal/pubsub/payments", pushOf(tc.raw))
		if len(held) != 1 || held[0].attrs[HeldDataAttr] != tc.state || string(held[0].data) != string(tc.raw) {
			t.Fatalf("held %+v; want the message as it came, held_data=%s", held, tc.state)
		}
		gotGone := strings.Contains(logs.String(), "held message data already gone; handle by hand")
		if gotGone != (tc.state == HeldMissing) {
			t.Fatalf("%s: gone line logged %v", tc.state, gotGone)
		}
	}
}

func TestTheSweepKeepsTheDataOfAMessageHeldByAnotherServiceOrByPubSub(t *testing.T) {
	blobs := newStagingBlobs()
	pending := realEnvelope(t, blobs, "payments.outcome") // held by a Python service
	agent := realEnvelope(t, blobs, "orders.transition")  // dead-lettered by Pub/Sub: no held_data at all
	photo := realEnvelope(t, blobs, "media.uploaded")
	gone := realEnvelope(t, blobs, "ads.campaign_state")
	delete(blobs.objects, refOf(t, gone).Key)
	hold := &fakeHold{leased: map[string]bool{}, msgs: []Held{
		{AckID: "a1", ID: "h1", Data: pending, Attributes: map[string]string{HeldDataAttr: HeldPending, "refused_route": "/internal/pubsub/uploads"}},
		{AckID: "a2", ID: "h2", Data: agent, Attributes: map[string]string{}},
		{AckID: "a3", ID: "h3", Data: photo, Attributes: map[string]string{HeldDataAttr: HeldPending}},
		{AckID: "a4", ID: "h4", Data: gone, Attributes: map[string]string{}},
	}}
	var out []published
	logs := captureLogs(t)
	copied, missing, err := SecureHeld(context.Background(), hold, recordPublish(&out, &sync.Mutex{}, nil), blobs)
	if err != nil || copied != 2 || missing != 1 {
		t.Fatalf("copied %d, missing %d, err %v; want 2 and 1", copied, missing, err)
	}
	if len(out) != 3 {
		t.Fatalf("published %d; want the two copies and the gone one, re-held", len(out))
	}
	for _, p := range out {
		if p.suffix != "dead-letter" || p.attrs["held_from"] == "" {
			t.Fatalf("published %+v; want it back on the hold, naming the copy it replaces", p)
		}
		if p.attrs[HeldDataAttr] == HeldCopied && !strings.Contains(refOf(t, p.data).Key, "/held/") {
			t.Fatalf("a copied message points at %s", refOf(t, p.data).Key)
		}
	}
	if len(hold.msgs) != 1 || hold.msgs[0].ID != "h3" {
		t.Fatalf("left on the old hold %+v; want only the photo (its replacements are published first)", hold.msgs)
	}
	if !strings.Contains(logs.String(), "held message data already gone; handle by hand") {
		t.Fatal("no gone line")
	}
	// The next sweep finds nothing more to do with what it published.
	hold.msgs = append(hold.msgs, Held{AckID: "a5", ID: "h5", Data: out[0].data, Attributes: out[0].attrs})
	out = nil
	if copied, missing, _ := SecureHeld(context.Background(), hold, recordPublish(&out, &sync.Mutex{}, nil), blobs); copied+missing != 0 || len(out) != 0 {
		t.Fatalf("a second sweep republished %d", len(out))
	}
}

func TestTheSweepResolvesAHeldPaymentFromItsCopyAfterTheClaimCheckExpired(t *testing.T) {
	blobs := newStagingBlobs()
	raw := realEnvelope(t, blobs, "payments.outcome")
	kept, _, err := KeepData(context.Background(), blobs, raw)
	if err != nil {
		t.Fatal(err)
	}
	blobs.expire()
	hold := &fakeHold{leased: map[string]bool{}, msgs: []Held{{AckID: "a1", ID: "h1", Data: kept, Attributes: map[string]string{HeldDataAttr: HeldCopied}}}}
	var sawOutcome string
	applied := func(ctx context.Context, m Held) (bool, error) {
		_, data, err := HeldEnvelopeData(ctx, blobs, m.Data)
		if err != nil {
			return false, err
		}
		var o struct {
			OutcomeID string `json:"outcome_id"`
		}
		_ = json.Unmarshal(data, &o)
		sawOutcome = o.OutcomeID
		return o.OutcomeID != "", nil
	}
	if resolved, left, err := ResolveApplied(context.Background(), hold, applied); err != nil || resolved != 1 || left != 0 || sawOutcome == "" {
		t.Fatalf("resolved %d left %d err %v outcome %q; want it resolved from the held copy", resolved, left, err, sawOutcome)
	}
}

func TestReplayRestoresAHeldCopyAndRefusesWhenTheDataIsGone(t *testing.T) {
	blobs := newStagingBlobs()
	raw := realEnvelope(t, blobs, "capture.measured")
	src := refOf(t, raw).Key
	kept, state, err := KeepData(context.Background(), blobs, raw)
	if err != nil || state != HeldCopied {
		t.Fatalf("keep: %q %v", state, err)
	}
	blobs.expire()
	hold := &fakeHold{leased: map[string]bool{}, msgs: []Held{
		{AckID: "a1", ID: "h1", Data: kept, Attributes: map[string]string{"type": kafka.EventCaptureMeasured, HeldDataAttr: HeldCopied, "held_from": "h0"}},
		{AckID: "a2", ID: "h2", Data: realEnvelope(t, blobs, "capture.measured"), Attributes: map[string]string{HeldDataAttr: HeldPointer}},
	}}
	delete(blobs.objects, refOf(t, hold.msgs[1].Data).Key)
	var out []published
	if _, err := Replay(context.Background(), hold, recordPublish(&out, &sync.Mutex{}, nil), noVouch, blobs, "h1"); err != nil {
		t.Fatal(err)
	}
	if len(out) != 1 || refOf(t, out[0].data).Key != src || out[0].attrs[HeldDataAttr] != "" || out[0].attrs["held_from"] != "" {
		t.Fatalf("published %+v; want the claim check restored at %s for its receivers", out, src)
	}
	if _, err := blobs.Get(context.Background(), src); err != nil {
		t.Fatalf("the restored claim check is missing: %v", err)
	}
	if _, err := Replay(context.Background(), hold, recordPublish(&out, &sync.Mutex{}, nil), noVouch, blobs, "h2"); !errors.Is(err, ErrDataGone) {
		t.Fatalf("replay of a message whose data is gone: %v; want ErrDataGone", err)
	}
	if len(hold.msgs) != 1 || hold.msgs[0].ID != "h2" {
		t.Fatal("a message whose data is gone left the hold")
	}
}

func TestATryOnDeadLetterRecordIsReadAndReplayedAsItsOriginal(t *testing.T) {
	blobs := newStagingBlobs()
	orig := realEnvelope(t, blobs, "capture.measured")
	record, _ := json.Marshal(map[string]any{"original": json.RawMessage(orig), "error_type": "timeout", "detail": "d", "attempts": 3, "at": "2026-12-26T00:00:00Z"})
	if HeldType(record) != kafka.EventCaptureMeasured {
		t.Fatalf("type of a try-on record %q", HeldType(record))
	}
	if kept, state, err := KeepData(context.Background(), blobs, record); err != nil || state != HeldCopied || HeldType(kept) != kafka.EventCaptureMeasured {
		t.Fatalf("keep a try-on record: %q %v", state, err)
	} else {
		record = kept
	}
	hold := &fakeHold{leased: map[string]bool{}, msgs: []Held{{AckID: "a1", ID: "h1", Data: record, Attributes: map[string]string{"reason": "timeout"}}}}
	var out []published
	if _, err := Replay(context.Background(), hold, recordPublish(&out, &sync.Mutex{}, nil), noVouch, blobs, "h1"); err != nil {
		t.Fatal(err)
	}
	var sent map[string]json.RawMessage
	if len(out) != 1 || json.Unmarshal(out[0].data, &sent) != nil || sent["original"] != nil || HeldType(out[0].data) != kafka.EventCaptureMeasured {
		t.Fatalf("replayed %s; want the original envelope, not the record", out[0].data)
	}
}

// Fix the class: every event the contract defines is classified for the hold
// by its schema, so an event whose data names a stored object can never have
// its claim check copied by mistake, and a new one fails here until listed.
func TestEveryContractEventIsClassifiedForTheHold(t *testing.T) {
	objField := regexp.MustCompile(`(^|_)key$|^images$`)
	objDefs := map[string]bool{"object_ref": true, "image_ref": true, "video_ref": true}
	defsRaw, err := contract.Schemas.ReadFile("defs.schema.json")
	if err != nil {
		t.Fatal(err)
	}
	var defsDoc map[string]any
	if err := json.Unmarshal(defsRaw, &defsDoc); err != nil {
		t.Fatal(err)
	}
	defs, _ := defsDoc["$defs"].(map[string]any)
	if defs == nil {
		defs, _ = defsDoc["definitions"].(map[string]any)
	}
	var names func(n any, seen map[string]bool) bool
	names = func(n any, seen map[string]bool) bool {
		switch v := n.(type) {
		case map[string]any:
			if ref, ok := v["$ref"].(string); ok && strings.Contains(ref, "defs") {
				name := ref[strings.LastIndex(ref, "/")+1:]
				if objDefs[name] {
					return true
				}
				if d, ok := defs[name]; ok && !seen[name] {
					next := map[string]bool{name: true}
					for k := range seen {
						next[k] = true
					}
					if names(d, next) {
						return true
					}
				}
			}
			if props, ok := v["properties"].(map[string]any); ok {
				for k := range props {
					if objField.MatchString(k) {
						return true
					}
				}
			}
			for _, child := range v {
				if names(child, seen) {
					return true
				}
			}
		case []any:
			for _, child := range v {
				if names(child, seen) {
					return true
				}
			}
		}
		return false
	}
	files, err := fs.Glob(contract.Schemas, "*.schema.json")
	if err != nil {
		t.Fatal(err)
	}
	var want, got []string
	for _, f := range files {
		name := strings.TrimSuffix(f, ".schema.json")
		if name == "defs" || name == "envelope" {
			continue
		}
		event := "apparule." + name
		if _, known := kafka.TopicFor[event]; !known {
			continue // not a bus event (moderation.verdict is the gate's synchronous answer); NamesObject treats it as one anyway
		}
		raw, _ := contract.Schemas.ReadFile(f)
		var doc any
		if err := json.Unmarshal(raw, &doc); err != nil {
			t.Fatal(err)
		}
		if names(doc, map[string]bool{}) {
			want = append(want, event)
		}
		if NamesObject(event) {
			got = append(got, event)
		}
	}
	sort.Strings(want)
	sort.Strings(got)
	if strings.Join(want, ",") != strings.Join(got, ",") {
		t.Fatalf("events whose data names a stored object, by the contract:\n%v\nby namesObject:\n%v", want, got)
	}
}
