package service_test

import (
	"context"
	"fmt"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/sweep"
)

// A capture result that lands long after common stopped waiting for segmentation (segmentation settles common after it publishes,
// so common's settle drains it) still reaches the session the phone reads, through every captures pass before ProcessingFail; a
// fit that kept failing ends the session failed with pipeline_error, which the phone reads as a capture it can send again. Past
// ProcessingFail the pass fails the session with pipeline_busy, and a result that lands after that still reaches it: the phone, which
// keeps a session it stopped waiting for, reads it when the person continues.
func TestALateCaptureResultReachesTheSessionThePhoneReads(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	pass := &sweep.Sweeper{DB: e.db, Store: e.store, Services: e.s, Now: time.Now, Limits: e.s.Config.Limits, Settle: func(context.Context) {}}

	processing := func(n int) (*service.Principal, string) {
		p := e.signIn(t, fmt.Sprintf("uid-late-%d", n), fmt.Sprintf("late-%d@example.com", n))
		ready(e, t, p)
		started, err := e.s.CreateCapture(ctx, p, 168, nil, "")
		if err != nil {
			t.Fatal(err)
		}
		dir := fmt.Sprintf("apparule/test/tmp/late/%d/", n)
		e.deliver(t, kafka.EventCaptureUploaded, map[string]any{"ticket_id": claimsOf(t, started.Upload.Ticket).JTI, "account_id": p.AccountID,
			"session_id": started.ID, "poses": map[string]any{"front": image(dir + "front.jpg"), "side": image(dir + "side.jpg")}}, e.s.OnCaptureUploaded)
		if n := len(e.outbox(t, kafka.EventCaptureReady)); n != 1 {
			t.Fatalf("want one capture.ready, got %d", n)
		}
		return p, started.ID
	}
	// How long ago segmentation was asked: past common's 25 s wait and segmentation's 20 s settle budget.
	age := func(id string, d time.Duration) {
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			_, err := tx.Exec(ctx, `UPDATE measurement_session SET processing_since = now() - make_interval(secs => $2) WHERE id = $1`, id, d.Seconds())
			return err
		})
	}
	result := func(id, status string) map[string]any {
		r := map[string]any{"session_id": id, "attempt": 1, "status": status, "method": "anny_fit_v1", "thresholds_version": "qc-test"}
		if status == "failed" {
			r["poses"], r["error_code"] = map[string]string{}, "pipeline_error"
		} else {
			r["poses"] = map[string]string{"front": "accepted", "side": "accepted"}
			r["measurements"] = []map[string]any{{"name": "bust", "value_cm": 91.24, "confidence": 0.8}, {"name": "waist", "value_cm": 74.8, "confidence": 0.6}}
			r["meta"] = map[string]any{"height_suspect": false, "ms": 5400}
		}
		return r
	}
	read := func(p *service.Principal, id string) *model.Session {
		s, err := e.s.Session(ctx, p, id)
		if err != nil {
			t.Fatal(err)
		}
		return s
	}

	measuredP, measured := processing(1)
	failedP, failed := processing(2)
	lateP, late := processing(3)
	age(measured, 170*time.Second)
	age(failed, 170*time.Second)
	age(late, 190*time.Second)
	if err := pass.Captures(ctx); err != nil {
		t.Fatal(err)
	}
	if s := read(measuredP, measured); s.Status != "processing" {
		t.Fatalf("a capture asked 170 s ago is still waited for: %s", s.Status)
	}
	if s := read(lateP, late); s.Status != "failed" || s.ErrorCode == nil || *s.ErrorCode != "pipeline_busy" {
		t.Fatalf("past ProcessingFail the pass fails the session with pipeline_busy: %+v", s)
	}

	e.deliverAs(t, kafka.EventCaptureMeasured, measured+":1", result(measured, "measured"), e.s.OnCaptureMeasured)
	e.deliverAs(t, kafka.EventCaptureMeasured, failed+":1", result(failed, "failed"), e.s.OnCaptureMeasured)
	e.deliverAs(t, kafka.EventCaptureMeasured, late+":1", result(late, "measured"), e.s.OnCaptureMeasured)

	if s := read(measuredP, measured); s.Status != "pending_save" || s.Method != "anny_fit_v1" || len(s.Measurements) != 2 || s.Measurements[0].ValueCM != 91.2 {
		t.Fatalf("the late result must reach the session the phone polls: %+v", s)
	}
	if s := read(failedP, failed); s.Status != "failed" || s.ErrorCode == nil || *s.ErrorCode != "pipeline_error" || len(s.Measurements) != 0 {
		t.Fatalf("a fit that kept failing must end the session failed with pipeline_error: %+v", s)
	}
	if s := read(lateP, late); s.Status != "pending_save" || s.ErrorCode != nil || s.Method != "anny_fit_v1" || len(s.Measurements) != 2 {
		t.Fatalf("a result that lands after the pass failed the session with pipeline_busy must still reach it: %+v", s)
	}
}
