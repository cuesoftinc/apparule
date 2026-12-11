package service_test

import (
	"context"
	"encoding/json"
	"fmt"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func (e *srEnv) bodyMeshResult(t *testing.T, customerID, key, status, glbKey, reason string) {
	t.Helper()
	msg := map[string]any{"customer_id": customerID, "key": key, "status": status}
	if glbKey != "" {
		msg["glb_key"] = glbKey
	}
	if reason != "" {
		msg["reason"] = reason
	}
	raw, _ := json.Marshal(msg)
	if err := e.s.OnBodyMeshResult(context.Background(), raw); err != nil {
		t.Fatal(err)
	}
}

const scratchID = "0b1c2d3e-4f50-4617-8a9b-0c1d2e3f4a5b"

func scratchKey(e *srEnv) string { return e.store.Prefix() + "/compute/body-" + scratchID + ".glb" }

func (e *srEnv) getBody(t *testing.T, who *service.Principal) map[string]any {
	t.Helper()
	r := e.call(t, who, "GET", "/api/v1/me/body", nil)
	if r.Status != 200 {
		t.Fatalf("body: %d %s", r.Status, r.Raw)
	}
	return r.json(t)
}

func TestTheBodyAnswersBuildingAtOnceAndQueuesOneBuild(t *testing.T) {
	e := srSetup(t)
	ada := e.user(t, "building")
	e.vaultSession(t, ada, "")
	for range 2 {
		got := e.call(t, ada, "GET", "/api/v1/me/body", nil)
		if got.Status != 200 || got.json(t)["status"] != "building" || got.json(t)["model_url"] != nil {
			t.Fatalf("body: %d %s", got.Status, got.Raw)
		}
	}
	if n := e.scalar(t, `SELECT count(*) FROM outbox WHERE event = 'apparule.body.mesh_requested'`); n != 1 {
		t.Fatalf("queued %d builds, want 1", n)
	}
	var payload string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT payload::text FROM outbox WHERE event = 'apparule.body.mesh_requested'`).Scan(&payload)
	})
	var sent struct {
		CustomerID string             `json:"customer_id"`
		Height     float64            `json:"height_cm"`
		Girths     map[string]float64 `json:"measurements"`
		Sex        string             `json:"sex"`
	}
	if err := json.Unmarshal([]byte(payload), &sent); err != nil || sent.CustomerID != ada.SelfCustomerID || sent.Height != 168 || sent.Girths["waist"] != 74 || sent.Sex != "women" {
		t.Fatalf("request %s %v", payload, err)
	}
}

func TestAFinishedBuildIsServedAndItsRowGoes(t *testing.T) {
	e := srSetup(t)
	ada := e.user(t, "finished")
	e.vaultSession(t, ada, "")
	key := e.getBody(t, ada)["key"].(string)
	scratch := scratchKey(e)
	e.store.objects[scratch] = []byte("glb")
	e.bodyMeshResult(t, ada.SelfCustomerID, key, "ready", scratch, "")
	got := e.getBody(t, ada)
	if got["status"] != "ready" || got["model_url"] == "" || got["model_url"] == nil {
		t.Fatalf("body %v", got)
	}
	if _, ok := e.store.objects[scratch]; ok {
		t.Fatal("the scratch copy stayed")
	}
	if n := e.scalar(t, `SELECT count(*) FROM body_build WHERE customer_id = $1`, ada.SelfCustomerID); n != 0 {
		t.Fatalf("build rows %d", n)
	}
	if n := e.scalar(t, `SELECT count(*) FROM outbox WHERE event = 'apparule.body.mesh_requested'`); n != 1 {
		t.Fatalf("queued %d builds, want 1", n)
	}
}

func TestAFailedBuildSurfacesItsReason(t *testing.T) {
	e := srSetup(t)
	ada := e.user(t, "failed")
	e.vaultSession(t, ada, "")
	key := e.getBody(t, ada)["key"].(string)
	e.bodyMeshResult(t, ada.SelfCustomerID, key, "failed", "", "unavailable")
	got := e.getBody(t, ada)
	if got["status"] != "failed" || got["reason"] != "unavailable" {
		t.Fatalf("body %v", got)
	}
	if n := e.scalar(t, `SELECT count(*) FROM outbox WHERE event = 'apparule.body.mesh_requested'`); n != 1 {
		t.Fatalf("a failure shown is not asked for again: %s", fmt.Sprint(n))
	}
}

func TestAResultForNoBuildingRowChangesNothing(t *testing.T) {
	e := srSetup(t)
	ada, bea := e.user(t, "waiting"), e.user(t, "stranger")
	e.vaultSession(t, ada, "")
	key := e.getBody(t, ada)["key"].(string)
	victim := e.store.Prefix() + "/bodies/" + bea.SelfCustomerID + "/" + key + ".glb"
	e.store.objects[victim] = []byte("bea's body")
	e.store.objects[scratchKey(e)] = []byte("forged")
	// Bea has no build running; Ada's is for another customer's object path.
	e.bodyMeshResult(t, bea.SelfCustomerID, key, "ready", scratchKey(e), "")
	if string(e.store.objects[victim]) != "bea's body" || string(e.store.objects[scratchKey(e)]) != "forged" {
		t.Fatalf("a result nobody asked for touched the store: %v", e.store.objects)
	}
	if n := e.scalar(t, `SELECT count(*) FROM body_build WHERE status = 'building'`); n != 1 {
		t.Fatalf("building rows %d, want Ada's alone", n)
	}
}

func TestAReplayedResultIsANoOp(t *testing.T) {
	e := srSetup(t)
	ada := e.user(t, "replayed")
	e.vaultSession(t, ada, "")
	key := e.getBody(t, ada)["key"].(string)
	e.store.objects[scratchKey(e)] = []byte("first")
	e.bodyMeshResult(t, ada.SelfCustomerID, key, "ready", scratchKey(e), "")
	object := e.store.Prefix() + "/bodies/" + ada.SelfCustomerID + "/" + key + ".glb"
	e.store.objects[scratchKey(e)] = []byte("replayed")
	e.bodyMeshResult(t, ada.SelfCustomerID, key, "ready", scratchKey(e), "")
	if string(e.store.objects[object]) != "first" || string(e.store.objects[scratchKey(e)]) != "replayed" {
		t.Fatalf("the replay changed the store: %v", e.store.objects)
	}
}

func TestAResultNamingAFileOutsideTheScratchFilesOrAMalformedKeyIsRefused(t *testing.T) {
	e := srSetup(t)
	ada := e.user(t, "refused")
	e.vaultSession(t, ada, "")
	key := e.getBody(t, ada)["key"].(string)
	other := e.store.Prefix() + "/bodies/someone-else/their.glb"
	e.store.objects[other] = []byte("theirs")
	for _, bad := range []string{other, e.store.Prefix() + "/compute/body-" + scratchID + ".glb/../../bodies/x.glb", e.store.Prefix() + "/compute/../bodies/x.glb", e.store.Prefix() + "/compute/body-notauuid.glb"} {
		e.bodyMeshResult(t, ada.SelfCustomerID, key, "ready", bad, "")
		if got := e.getBody(t, ada); got["status"] != "failed" || got["reason"] != "result_rejected" {
			t.Fatalf("%s: body %v", bad, got)
		}
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			_, err := tx.Exec(ctx, `UPDATE body_build SET status = 'building'`)
			return err
		})
	}
	if string(e.store.objects[other]) != "theirs" || len(e.store.objects) != 1 {
		t.Fatalf("the store changed: %v", e.store.objects)
	}
	e.store.objects[scratchKey(e)] = []byte("x")
	for _, badKey := range []string{"a/b", "../" + key, key + "/x", ""} {
		e.bodyMeshResult(t, ada.SelfCustomerID, badKey, "ready", scratchKey(e), "")
	}
	if len(e.store.objects) != 2 || e.scalar(t, `SELECT count(*) FROM body_build WHERE status = 'building'`) != 1 {
		t.Fatalf("a malformed key changed something: %v", e.store.objects)
	}
}
