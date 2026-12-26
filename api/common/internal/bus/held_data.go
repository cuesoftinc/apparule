package bus

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"strings"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

// A held message keeps its data as long as the hold keeps the message (7
// days), while claim checks under compute/ last a day: when a message is held,
// its own claim check is copied to <prefix>/held/ (kept 7 days, nothing else
// is) and the held copy points at it. Data that is, or names, a shopper's
// photo or any other stored object is never copied: only the pointer is kept,
// and it must be handled the same day.
//
// HeldDataAttr says which, on the held copy and on its log lines.
const HeldDataAttr = "held_data"

const (
	// HeldCopied: the claim check was copied to held/ and the held copy points at it.
	HeldCopied = "copied"
	// HeldPointer: the data is or names a stored object (or is no claim check common
	// may copy): only the pointer is kept, readable for about a day.
	HeldPointer = "pointer"
	// HeldInline: the data is inside the message, kept as long as the message.
	HeldInline = "inline"
	// HeldMissing: the claim check was already gone when the message was held.
	HeldMissing = "missing"
	// HeldPending: not copied yet (a service other than common held it, or the copy
	// failed): the 15-minute hold sweep copies it, well within the day.
	HeldPending = "pending"
)

// maxHeldCopy bounds what is copied: claim checks are small JSON bodies.
const maxHeldCopy = 1 << 20

// namesObject are the events whose data is, or names, a stored object: a
// shopper's photo, a body scan or mesh, a garment picture, a video or a live
// stream. Their claim checks are never copied. Taken from the contract (every
// schema reaching defs object_ref, image_ref or video_ref, or a field named
// *key or images); TestEveryContractEventIsClassifiedForTheHold fails the build
// when a schema and this list disagree.
var namesObject = map[string]bool{
	kafka.EventBodyMeshRequested:       true,
	kafka.EventBodyMeshResult:          true,
	kafka.EventCaptureReady:            true,
	kafka.EventCaptureUploaded:         true,
	kafka.EventLiveState:               true,
	kafka.EventMediaTranscodeRequested: true,
	kafka.EventMediaTranscodeResult:    true,
	kafka.EventMediaUploaded:           true,
	kafka.EventModerationDecided:       true,
	kafka.EventSocialPostTagRequested:  true,
	kafka.EventTryOnGarmentRequested:   true,
	kafka.EventTryOnGarmentResult:      true,
	kafka.EventTryOnRenderRequested:    true,
	kafka.EventTryOnRenderResult:       true,
}

// NamesObject reports whether event's data is or names a stored object, so its
// held copy keeps only the pointer. An event the contract does not know counts
// as one: nothing unknown is copied.
func NamesObject(event string) bool {
	if _, known := kafka.TopicFor[event]; !known {
		return true
	}
	return namesObject[event]
}

// Blobs is what keeping a held message's data needs from storage.
type Blobs interface {
	Prefix() string
	Get(ctx context.Context, key string) ([]byte, error)
	Put(ctx context.Context, key string, data []byte, contentType string) error
	Copy(ctx context.Context, src, dst string) error
}

// Validate checks data against the contract for event (kafka.Contract.Validate).
type Validate func(event string, data []byte) error

// ownClaimCheck is where the producers write an envelope's claim check:
// <prefix>/compute/<envelope id>.json, or compute/live/ for live events ("" for
// an envelope whose id could not name one).
func ownClaimCheck(prefix string, h heldEnvelope) string {
	var id string
	_ = json.Unmarshal(h.fields["id"], &id)
	if id == "" || strings.ContainsAny(id, "/.\\") {
		return ""
	}
	if strings.HasPrefix(h.Type, "apparule.live.") {
		return prefix + "/compute/live/" + id + ".json"
	}
	return prefix + "/compute/" + id + ".json"
}

// heldEnvelope is the envelope a held message carries: the message itself, or
// the original inside a try-on worker's dead-letter record
// ({"original": <envelope>, "error_type": ...}).
type heldEnvelope struct {
	raw      []byte                     // the envelope's own bytes, unwrapped
	outer    map[string]json.RawMessage // the record, when wrapped
	fields   map[string]json.RawMessage
	Type     string
	Data     json.RawMessage
	DataRef  *kafka.ObjectRef
	wrapped  bool
	readable bool
}

func readHeld(raw []byte) heldEnvelope {
	var h heldEnvelope
	var top map[string]json.RawMessage
	if json.Unmarshal(raw, &top) != nil {
		return h
	}
	fields := top
	if orig, ok := top["original"]; ok {
		if _, typed := top["type"]; !typed {
			var inner map[string]json.RawMessage
			if json.Unmarshal(orig, &inner) != nil {
				return h
			}
			h.outer, h.wrapped, fields = top, true, inner
		}
	}
	h.fields, h.readable = fields, true
	h.raw = raw
	if h.wrapped {
		h.raw = top["original"]
	}
	_ = json.Unmarshal(fields["type"], &h.Type)
	if d, ok := fields["data"]; ok && len(d) > 0 && string(d) != "null" {
		h.Data = d
	}
	if r, ok := fields["data_ref"]; ok && string(r) != "null" {
		var ref kafka.ObjectRef
		if json.Unmarshal(r, &ref) == nil && ref.Key != "" {
			h.DataRef = &ref
		}
	}
	return h
}

// envelope returns the original envelope (unwrapped) with its data_ref moved to key.
func (h heldEnvelope) envelope(key string) ([]byte, error) {
	if key == "" {
		return h.raw, nil // unchanged: its own bytes
	}
	fields := make(map[string]json.RawMessage, len(h.fields))
	for k, v := range h.fields {
		fields[k] = v
	}
	{
		ref := *h.DataRef
		ref.Key = key
		b, err := json.Marshal(ref)
		if err != nil {
			return nil, err
		}
		fields["data_ref"] = b
	}
	return json.Marshal(fields)
}

// withRef returns the held bytes (record or envelope, as held) with the
// envelope's data_ref moved to key.
func (h heldEnvelope) withRef(key string) ([]byte, error) {
	env, err := h.envelope(key)
	if err != nil || !h.wrapped {
		return env, err
	}
	outer := make(map[string]json.RawMessage, len(h.outer))
	for k, v := range h.outer {
		outer[k] = v
	}
	outer["original"] = env
	return json.Marshal(outer)
}

// UnwrapHeld is the envelope held bytes carry: the bytes themselves, or the
// original inside a try-on worker's dead-letter record.
func UnwrapHeld(raw []byte) []byte {
	h := readHeld(raw)
	if !h.wrapped {
		return raw
	}
	if env, err := h.envelope(""); err == nil {
		return env
	}
	return raw
}

// HeldType is the type of the envelope a held message carries, unwrapping a
// try-on worker's dead-letter record ("" when unreadable).
func HeldType(raw []byte) string { return readHeld(raw).Type }

// heldKey is where a claim check under <prefix>/compute/ is kept for the hold
// ("" for a key that is not one).
func heldKey(prefix, key string) string {
	compute := prefix + "/compute/"
	if !strings.HasPrefix(key, compute) || strings.Contains(key, "..") {
		return ""
	}
	return prefix + "/held/" + strings.TrimPrefix(key, compute)
}

// computeKey is the claim-check key a key under <prefix>/held/ was copied
// from ("" for a key that is not one).
func computeKey(prefix, key string) string {
	held := prefix + "/held/"
	if !strings.HasPrefix(key, held) || strings.Contains(key, "..") {
		return ""
	}
	return prefix + "/compute/" + strings.TrimPrefix(key, held)
}

// KeepData readies a message for the hold: it copies the message's own claim
// check to held/ and returns the message pointing at the copy, with the
// held_data state (HeldCopied, HeldPointer, HeldInline or HeldMissing). An
// error means the copy could not be made now; the caller holds the message as
// it came, HeldPending, for the hold sweep to copy.
func KeepData(ctx context.Context, blobs Blobs, validate Validate, raw []byte) ([]byte, string, error) {
	h := readHeld(raw)
	switch {
	case !h.readable:
		return raw, HeldInline, nil // the bytes are the whole message
	case h.DataRef == nil:
		return raw, HeldInline, nil
	case NamesObject(h.Type):
		return raw, HeldPointer, nil
	}
	if strings.HasPrefix(h.DataRef.Key, blobs.Prefix()+"/held/") {
		// A held copy held again: still only if it is the copy of this envelope's own claim check.
		if computeKey(blobs.Prefix(), h.DataRef.Key) != ownClaimCheck(blobs.Prefix(), h) {
			return raw, HeldPointer, nil
		}
		return raw, HeldCopied, nil
	}
	// Only the envelope's own claim check, where every producer writes it (<prefix>/compute/<envelope id>.json),
	// is ever copied: never another object under compute/ (a body mesh, a try-on job) a forged pointer names.
	if own := ownClaimCheck(blobs.Prefix(), h); own == "" || h.DataRef.Key != own {
		return raw, HeldPointer, nil
	}
	dst := heldKey(blobs.Prefix(), h.DataRef.Key)
	data, err := blobs.Get(ctx, h.DataRef.Key)
	if errors.Is(err, storage.ErrMissing) {
		// Gone from compute/: a copy made earlier (a sweep that stopped before it republished) still serves.
		if _, gerr := blobs.Get(ctx, dst); gerr != nil {
			if errors.Is(gerr, storage.ErrMissing) {
				return raw, HeldMissing, nil
			}
			return raw, HeldPending, fmt.Errorf("read the held copy: %w", gerr)
		}
	} else if err != nil {
		return raw, HeldPending, fmt.Errorf("read the claim check: %w", err)
	} else {
		// What is kept is what the object really is, not what the pointer says: small, and valid data for
		// the envelope's own type (so never a photo, a mesh, or another event's body naming one).
		if len(data) > maxHeldCopy || validate == nil || validate(h.Type, data) != nil {
			return raw, HeldPointer, nil
		}
		if err := blobs.Put(ctx, dst, data, "application/json"); err != nil {
			return raw, HeldPending, fmt.Errorf("copy the claim check: %w", err)
		}
	}
	out, err := h.withRef(dst)
	if err != nil {
		return raw, HeldPending, err
	}
	return out, HeldCopied, nil
}

// ErrNoData is an envelope that carries neither data nor a claim check.
var ErrNoData = errors.New("the envelope carries neither data nor a claim check")

// HeldEnvelopeData is the data a held message carries: inline, or read from
// the claim check it points to (its held copy, or compute/ while that lasts).
// storage.ErrMissing means it is gone.
func HeldEnvelopeData(ctx context.Context, blobs Blobs, raw []byte) (event string, data []byte, err error) {
	h := readHeld(raw)
	if !h.readable {
		return "", nil, errors.New("unreadable envelope")
	}
	if h.Data != nil {
		return h.Type, h.Data, nil
	}
	if h.DataRef == nil {
		return h.Type, nil, ErrNoData
	}
	data, err = blobs.Get(ctx, h.DataRef.Key)
	return h.Type, data, err
}

// Rehold publishes data with attrs to the dead-letter topic (the hold) and
// returns the new held copy's ID once Pub/Sub has accepted it.
type Rehold func(ctx context.Context, data []byte, attrs map[string]string) (string, error)

// SecureHeld walks the hold and settles the data of every message held
// without it settled (by another service, held_data pending, or dead-lettered
// by Pub/Sub itself, with none): its claim check is copied (KeepData) and the
// message held again pointing at the copy; one that names a stored object is
// held again marked HeldPointer, to be handled the same day; one whose claim
// check is already gone is held again marked HeldMissing, for a person. Each
// is held again first and only then is the old copy removed, so it is never
// without one; the new copy names the old in held_from. Messages that need
// nothing are handed back untouched.
func SecureHeld(ctx context.Context, store HeldStore, rehold Rehold, blobs Blobs, validate Validate) (copied, pointer, missing int, err error) {
	var leased []string
	defer func() {
		if len(leased) == 0 {
			return
		}
		if rerr := store.Release(context.WithoutCancel(ctx), leased); rerr != nil {
			slog.WarnContext(ctx, "held messages not released; they return when their lease ends", "count", len(leased), "error", rerr)
		}
	}()
	for round := 0; round < pullRounds; round++ {
		batch, perr := store.Pull(ctx)
		if perr != nil {
			return copied, pointer, missing, fmt.Errorf("pull the hold: %w", perr)
		}
		if len(batch) == 0 {
			break
		}
		for _, m := range batch {
			if s := m.Attributes[HeldDataAttr]; s != "" && s != HeldPending {
				leased = append(leased, m.AckID)
				continue
			}
			data, state, kerr := KeepData(ctx, blobs, validate, m.Data)
			if kerr != nil {
				slog.WarnContext(ctx, "held message data not copied; the next sweep tries again", "held_id", m.ID, "type", HeldType(m.Data), "error", kerr)
				leased = append(leased, m.AckID)
				continue
			}
			if state == HeldInline {
				leased = append(leased, m.AckID) // kept inside the message: nothing to do
				continue
			}
			attrs := make(map[string]string, len(m.Attributes)+2)
			for k, v := range m.Attributes {
				attrs[k] = v
			}
			attrs[HeldDataAttr], attrs["held_from"] = state, m.ID
			id, perr := rehold(ctx, data, attrs)
			if perr != nil {
				slog.WarnContext(ctx, "held message data not kept; the next sweep tries again", "held_id", m.ID, "error", perr)
				leased = append(leased, m.AckID)
				continue
			}
			// The new copy is on the hold: only now does the old one go.
			if aerr := store.Ack(ctx, m.AckID); aerr != nil {
				slog.WarnContext(ctx, "held message kept twice; the older copy stays until it expires", "held_id", m.ID, "error", aerr)
			}
			ids := []any{"held_id", id, "held_from", m.ID, "type", HeldType(m.Data), "route", m.Attributes["refused_route"], HeldDataAttr, state}
			switch state {
			case HeldMissing:
				missing++
				slog.WarnContext(ctx, "held message data already gone; handle by hand", ids...)
			case HeldPointer:
				pointer++
				slog.WarnContext(ctx, "held message keeps only its pointer; handle it the same day", ids...)
			default:
				copied++
				slog.InfoContext(ctx, "held data copied", ids...)
			}
		}
	}
	return copied, pointer, missing, nil
}
