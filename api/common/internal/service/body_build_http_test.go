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
	scratch := e.store.Prefix() + "/compute/body-1.glb"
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
