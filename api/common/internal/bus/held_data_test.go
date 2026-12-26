package bus

import (
	"context"
	"encoding/base64"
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

// validate is the contract check common holds with (kafka.Contract.Validate).
func validate(t *testing.T) Validate {
	t.Helper()
	c, err := kafka.LoadContract()
	if err != nil {
		t.Fatal(err)
	}
	return c.Validate
}

// recordRehold records what the sweep holds again and names each new held copy n1, n2, ...
func recordRehold(out *[]published) Rehold {
	return func(_ context.Context, data []byte, attrs map[string]string) (string, error) {
		*out = append(*out, published{"dead-letter", data, attrs})
		return "n" + string(rune('0'+len(*out))), nil
	}
}

func newStagingBlobs() *stagingBlobs { return &stagingBlobs{objects: map[string][]byte{}} }

func (b *stagingBlobs) Bucket() string { return "sandbox-e306a.firebasestorage.app" }
func (b *stagingBlobs) Prefix() string { return "apparule/stg" }
func (b *stagingBlobs) Put(_ context.Context, key string, data []byte, _ string) error {
	b.mu.Lock()
	defer b.mu.Unlock()
	if b.copyErr != nil {
		return b.copyErr
	}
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
	kept, state, err := KeepData(context.Background(), blobs, validate(t), raw)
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
		kept, state, err := KeepData(context.Background(), blobs, validate(t), raw)
		if err != nil || state != HeldPointer || string(kept) != string(raw) || len(blobs.objects) != before {
			t.Fatalf("%s: state %q, err %v, objects %d->%d; want the pointer only and nothing copied", name, state, err, before, len(blobs.objects))
		}
	}
	blobs := newStagingBlobs()
	unknown := []byte(`{"type":"expendit.import.ready","version":"1.0","id":"x","produced_at":"2026-12-26T00:00:00Z",` +
		`"data_ref":{"bucket":"b","key":"apparule/stg/compute/x.json"}}`)
	blobs.objects["apparule/stg/compute/x.json"] = []byte(`{}`)
	if _, state, _ := KeepData(context.Background(), blobs, validate(t), unknown); state != HeldPointer {
		t.Fatalf("an event the contract does not know: %q; want pointer", state)
	}
	outside := []byte(`{"type":"apparule.payments.outcome","version":"1.0","id":"x","produced_at":"2026-12-26T00:00:00Z",` +
		`"data_ref":{"bucket":"b","key":"apparule/stg/media/x.json"}}`)
	if _, state, _ := KeepData(context.Background(), blobs, validate(t), outside); state != HeldPointer {
		t.Fatalf("a claim check outside compute/: %q; want pointer", state)
	}
}

func TestKeepDataSaysWhenTheDataIsAlreadyGoneOrCannotBeCopiedNow(t *testing.T) {
	blobs := newStagingBlobs()
	raw := realEnvelope(t, blobs, "orders.transition")
	blobs.expire()
	if _, state, err := KeepData(context.Background(), blobs, validate(t), raw); err != nil || state != HeldMissing {
		t.Fatalf("state %q, err %v; want missing", state, err)
	}
	blobs = newStagingBlobs()
	raw = realEnvelope(t, blobs, "orders.transition")
	blobs.copyErr = errors.New("storage away")
	if kept, state, err := KeepData(context.Background(), blobs, validate(t), raw); err == nil || state != HeldPending || string(kept) != string(raw) {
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
	push.Keep = func(ctx context.Context, raw []byte) ([]byte, string, error) {
		return KeepData(ctx, blobs, validate(t), raw)
	}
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
		push.Keep = func(ctx context.Context, raw []byte) ([]byte, string, error) {
			return KeepData(ctx, blobs, validate(t), raw)
		}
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
	copied, pointer, missing, err := SecureHeld(context.Background(), hold, recordRehold(&out), blobs, validate(t))
	if err != nil || copied != 2 || pointer != 1 || missing != 1 {
		t.Fatalf("copied %d, pointer %d, missing %d, err %v; want 2, 1, 1", copied, pointer, missing, err)
	}
	if len(out) != 4 {
		t.Fatalf("held again %d; want all four, each marked", len(out))
	}
	states := map[string]string{}
	for _, p := range out {
		states[p.attrs["held_from"]] = p.attrs[HeldDataAttr]
		if p.attrs[HeldDataAttr] == HeldCopied && !strings.Contains(refOf(t, p.data).Key, "/held/") {
			t.Fatalf("a copied message points at %s", refOf(t, p.data).Key)
		}
	}
	if states["h1"] != HeldCopied || states["h2"] != HeldCopied || states["h3"] != HeldPointer || states["h4"] != HeldMissing {
		t.Fatalf("states by old id %v", states)
	}
	if len(hold.msgs) != 0 {
		t.Fatalf("left on the hold %+v; want every old copy gone once its replacement was held", hold.msgs)
	}
	// Each line names the new held copy (held_id) and the one it replaced (held_from).
	if l := logLine(t, logs, "held message keeps only its pointer; handle it the same day"); l["held_id"] == "" || l["held_from"] != "h3" {
		t.Fatalf("pointer line %v", l)
	}
	if l := logLine(t, logs, "held message data already gone; handle by hand"); l["held_id"] == "" || l["held_from"] != "h4" {
		t.Fatalf("gone line %v", l)
	}
	// The next sweep finds nothing more to do with what it held again.
	for i, p := range out {
		hold.msgs = append(hold.msgs, Held{AckID: "b" + string(rune('0'+i)), ID: "n" + string(rune('1'+i)), Data: p.data, Attributes: p.attrs})
	}
	again := []published{}
	if c, pt, m, _ := SecureHeld(context.Background(), hold, recordRehold(&again), blobs, validate(t)); c+pt+m != 0 || len(again) != 0 {
		t.Fatalf("a second sweep held again %d", len(again))
	}
}

func TestKeepDataCopiesOnlyTheEnvelopesOwnValidClaimCheck(t *testing.T) {
	blobs := newStagingBlobs()
	mesh := "apparule/stg/compute/body-0f1e2d3c-4b5a-4968-8776-655443322110.glb"
	blobs.objects[mesh] = []byte("glTF\x02\x00\x00\x00 a shopper's body")
	real := realEnvelope(t, blobs, "payments.outcome")
	var e map[string]any
	_ = json.Unmarshal(real, &e)
	id := e["id"].(string)
	forge := func(key string) []byte {
		e["data_ref"] = map[string]any{"bucket": blobs.Bucket(), "key": key}
		b, _ := json.Marshal(e)
		return b
	}
	before := len(blobs.objects)
	// A forged pointer at another object under compute/ (a body mesh): never copied.
	if _, state, err := KeepData(context.Background(), blobs, validate(t), forge(mesh)); err != nil || state != HeldPointer {
		t.Fatalf("mesh: %q %v; want pointer", state, err)
	}
	// The envelope's own key, but holding no valid data for its type (a mesh put there): never copied.
	blobs.objects["apparule/stg/compute/"+id+".json"] = blobs.objects[mesh]
	if _, state, err := KeepData(context.Background(), blobs, validate(t), forge("apparule/stg/compute/"+id+".json")); err != nil || state != HeldPointer {
		t.Fatalf("invalid body: %q %v; want pointer", state, err)
	}
	// Another envelope's held/ copy: not this one's.
	if _, state, _ := KeepData(context.Background(), blobs, validate(t), forge("apparule/stg/held/other.json")); state != HeldPointer {
		t.Fatalf("someone else's held copy: %q; want pointer", state)
	}
	if len(blobs.objects) != before { // the own key was overwritten in place, nothing added
		t.Fatalf("objects %d -> %d; nothing may be copied", before, len(blobs.objects))
	}
	// Replay never restores a held/ key that is not the envelope's own copy.
	if _, err := replayable(context.Background(), blobs, forge("apparule/stg/held/body-0f1e2d3c-4b5a-4968-8776-655443322110.glb")); err == nil {
		t.Fatal("replay restored a held object that is not the envelope's own copy")
	}
}

func TestTheSweepResolvesAHeldPaymentFromItsCopyAfterTheClaimCheckExpired(t *testing.T) {
	blobs := newStagingBlobs()
	raw := realEnvelope(t, blobs, "payments.outcome")
	kept, _, err := KeepData(context.Background(), blobs, validate(t), raw)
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
	kept, state, err := KeepData(context.Background(), blobs, validate(t), raw)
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
	if kept, state, err := KeepData(context.Background(), blobs, validate(t), record); err != nil || state != HeldCopied || HeldType(kept) != kafka.EventCaptureMeasured {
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

func TestDiscardRemovesOnlyAHandledMessageThatIsNotMoney(t *testing.T) {
	blobs := newStagingBlobs()
	money := realEnvelope(t, blobs, "payments.outcome")
	other := realEnvelope(t, blobs, "orders.transition")
	hold := &fakeHold{leased: map[string]bool{}, msgs: []Held{
		{AckID: "a1", ID: "h1", Data: money, Attributes: map[string]string{}},
		{AckID: "a2", ID: "n2", Data: other, Attributes: map[string]string{"held_from": "h2", "refused_reason": "invalid"}},
	}}
	if _, err := Discard(context.Background(), hold, "h1", "handled"); err == nil {
		t.Fatal("a money event was discarded by hand")
	}
	if _, err := Discard(context.Background(), hold, "n2", " "); err == nil {
		t.Fatal("discarded with no reason")
	}
	logs := captureLogs(t)
	// Found by the ID it had before the sweep held it again.
	if _, err := Discard(context.Background(), hold, "h2", "staging alert proof"); err != nil {
		t.Fatal(err)
	}
	if len(hold.msgs) != 1 || hold.msgs[0].ID != "h1" {
		t.Fatalf("left %+v; want only the money event", hold.msgs)
	}
	if l := logLine(t, logs, "held message discarded by hand"); l["held_id"] != "n2" || l["held_from"] != "h2" || l["reason"] != "staging alert proof" {
		t.Fatalf("discard line %v", l)
	}
}

func TestFindPrefersTheExactIDAndRefusesAnAmbiguousEarlierOne(t *testing.T) {
	blobs := newStagingBlobs()
	a := realEnvelope(t, blobs, "orders.transition")
	b := realEnvelope(t, blobs, "capture.measured")
	hold := &fakeHold{leased: map[string]bool{}, msgs: []Held{
		{AckID: "a1", ID: "f1", Data: b, Attributes: map[string]string{"held_from": "v1"}}, // forged, pulled first
		{AckID: "a2", ID: "v1", Data: a, Attributes: map[string]string{}},
		{AckID: "a3", ID: "q1", Data: a, Attributes: map[string]string{"held_from": "x1"}},
		{AckID: "a4", ID: "q2", Data: a, Attributes: map[string]string{"held_from": "x1"}}, // a failed ack left two
		{AckID: "a5", ID: "r1", Data: a, Attributes: map[string]string{"refused_message_id": "m-9"}},
	}}
	if m, err := find(context.Background(), hold, "v1"); err != nil || m.ID != "v1" {
		t.Fatalf("v1 found %s, %v; want the exact match over a held_from one", m.ID, err)
	}
	hold.leased = map[string]bool{}
	if _, err := find(context.Background(), hold, "x1"); !errors.Is(err, ErrAmbiguous) {
		t.Fatalf("x1: %v; want ambiguous", err)
	}
	hold.leased = map[string]bool{}
	if m, err := find(context.Background(), hold, "m-9"); err != nil || m.ID != "r1" {
		t.Fatalf("by the refused message's id: %s %v", m.ID, err)
	}
}

func TestPushLogsAPointerOnlyHoldForTheSameDayAndDropsASendersHoldMarks(t *testing.T) {
	blobs := newStagingBlobs()
	photo := realEnvelope(t, blobs, "media.uploaded")
	push, _ := typedRig(t)
	push.Only = []string{kafka.EventCaptureMeasured}
	var held []heldMsg
	push.Hold = holdInto(&held, nil)
	push.Keep = func(ctx context.Context, raw []byte) ([]byte, string, error) {
		return KeepData(ctx, blobs, validate(t), raw)
	}
	logs := captureLogs(t)
	body := `{"message":{"data":"` + base64.StdEncoding.EncodeToString(photo) +
		`","attributes":{"type":"apparule.media.uploaded","held_from":"victim","held_data":"copied"},"messageId":"m1"},"subscription":"projects/p/subscriptions/s","deliveryAttempt":1}`
	servePush(push, "/internal/pubsub/uploads", body)
	if len(held) != 1 || held[0].attrs["held_from"] != "" || held[0].attrs[HeldDataAttr] != HeldPointer {
		t.Fatalf("held attrs %v; want the sender's marks dropped and held_data=pointer", held[0].attrs)
	}
	if l := logLine(t, logs, "held message keeps only its pointer; handle it the same day"); l["held_id"] == "" {
		t.Fatalf("pointer line %v", l)
	}
}
