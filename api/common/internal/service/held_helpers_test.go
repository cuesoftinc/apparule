package service_test

import (
	"context"
	"encoding/json"
	"testing"

	"github.com/google/uuid"

	"github.com/cuesoftinc/apparule/api/common/internal/bus"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

// sentEnvelope is a message exactly as its producer sends it: built by common's
// own producer (kafka.Builder.Message), so the data is a claim check under
// compute/ and the envelope carries only the pointer, as every real event does.
func sentEnvelope(t *testing.T, store storage.Store, event, requestID string, data any) []byte {
	t.Helper()
	raw, err := json.Marshal(data)
	if err != nil {
		t.Fatal(err)
	}
	c, err := kafka.LoadContract()
	if err != nil {
		t.Fatal(err)
	}
	m, err := kafka.NewBuilder(c, store).Message(context.Background(), event, "k", requestID, raw)
	if err != nil {
		t.Fatal(err)
	}
	return m.Value
}

// forgedEnvelope is shaped as a real one (claim check under compute/) but
// built without the contract check, as a worker forging one on the
// dead-letter topic would.
func forgedEnvelope(t *testing.T, store storage.Store, event, requestID string, data any) []byte {
	t.Helper()
	raw, err := json.Marshal(data)
	if err != nil {
		t.Fatal(err)
	}
	id := uuid.NewString()
	key := store.Prefix() + "/compute/" + id + ".json"
	if err := store.Put(context.Background(), key, raw, "application/json"); err != nil {
		t.Fatal(err)
	}
	env, err := json.Marshal(kafka.Envelope{Type: event, Version: "1.0", ID: id, ProducedAt: "2026-12-26T00:00:00Z", RequestID: requestID,
		DataRef: &kafka.ObjectRef{Bucket: store.Bucket(), Key: key, Size: int64(len(raw)), ContentType: "application/json"}})
	if err != nil {
		t.Fatal(err)
	}
	return env
}

// heldCopy is what the hold keeps of a sent message (bus.KeepData), with its
// claim check under compute/ then gone, as it is a day later.
func heldCopy(t *testing.T, store storage.Store, env []byte) []byte {
	t.Helper()
	kept, state, err := bus.KeepData(context.Background(), store, validateContract(t), env)
	if err != nil || state != bus.HeldCopied {
		t.Fatalf("held_data %q, err %v; want copied", state, err)
	}
	var e kafka.Envelope
	if err := json.Unmarshal(env, &e); err != nil || e.DataRef == nil {
		t.Fatalf("not a claim-check envelope: %s", env)
	}
	if err := store.Delete(context.Background(), e.DataRef.Key); err != nil {
		t.Fatal(err)
	}
	return kept
}

// expireClaimCheck deletes a sent message's compute/ object, as the lifecycle rule does after a day.
func expireClaimCheck(t *testing.T, store storage.Store, env []byte) {
	t.Helper()
	var e kafka.Envelope
	if err := json.Unmarshal(env, &e); err != nil || e.DataRef == nil {
		t.Fatalf("not a claim-check envelope: %s", env)
	}
	if err := store.Delete(context.Background(), e.DataRef.Key); err != nil {
		t.Fatal(err)
	}
}

// validateContract is the contract check common holds with.
func validateContract(t *testing.T) bus.Validate {
	t.Helper()
	c, err := kafka.LoadContract()
	if err != nil {
		t.Fatal(err)
	}
	return c.Validate
}
