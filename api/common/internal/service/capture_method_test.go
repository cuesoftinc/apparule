package service_test

import (
	"context"
	"encoding/json"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/contract"
)

// A session records the estimator that measured it, and every method the contract lets a result name can be stored: a name the database
// refuses would send each of those results back until its retries ran out.
func TestEveryMethodTheContractNamesIsStoredWithItsResult(t *testing.T) {
	e := srSetup(t)
	ada := e.cbDesigner(t, "ada")
	id := e.consentClient(t, ada, "zed@client.example.com")
	e.answer(t, e.askConsent(t, ada, id), "agree")
	raw, err := contract.Schemas.ReadFile("defs.schema.json")
	if err != nil {
		t.Fatal(err)
	}
	var defs struct {
		Defs struct {
			Method struct {
				Enum []string `json:"enum"`
			} `json:"method"`
		} `json:"$defs"`
	}
	if err := json.Unmarshal(raw, &defs); err != nil || len(defs.Defs.Method.Enum) < 5 {
		t.Fatalf("methods in the contract: %v, %v", defs.Defs.Method.Enum, err)
	}
	for _, method := range defs.Defs.Method.Enum {
		var session, stored string
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			return tx.QueryRow(ctx, `INSERT INTO measurement_session (workspace_id, customer_id, method, status, template, attempt)
				SELECT workspace_id, id, 'mediapipe_2d_v2', 'processing', 'women', 1 FROM customer WHERE id = $1 RETURNING id`, id).Scan(&session)
		})
		result, _ := json.Marshal(map[string]any{"session_id": session, "attempt": 1, "status": "measured", "method": method,
			"thresholds_version": "qc-test", "poses": map[string]string{"front": "accepted", "side": "accepted"},
			"measurements": []map[string]any{{"name": "bust", "value_cm": 91.2, "confidence": 0.74}}, "meta": map[string]any{}})
		if err := e.s.OnCaptureMeasured(context.Background(), result); err != nil {
			t.Fatalf("a result measured by %s was refused: %v", method, err)
		}
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			return tx.QueryRow(ctx, `SELECT method FROM measurement_session WHERE id = $1 AND status = 'pending_save'`, session).Scan(&stored)
		})
		if stored != method {
			t.Fatalf("measured by %s, stored as %s", method, stored)
		}
	}
}
