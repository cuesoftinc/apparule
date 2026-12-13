package service_test

import (
	"context"
	"errors"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// A retried create (the same Idempotency-Key) is a ticket like a new one:
// it meets the pause, the daily quota and the rate limit, and only a session
// still awaiting its photos gets one.

func wantStatus(t *testing.T, err error, status int, code string) {
	t.Helper()
	var apiErr *service.Error
	if !errors.As(err, &apiErr) || apiErr.Status != status || apiErr.Code != code {
		t.Fatalf("got %v, want %d %s", err, status, code)
	}
}

// wantWaitNamed checks a 429's sentence says when to try again: the clients
// show it as given, so a refusal never reads as a dead end.
func wantWaitNamed(t *testing.T, err error) {
	t.Helper()
	var apiErr *service.Error
	if !errors.As(err, &apiErr) || apiErr.RetryAfter <= 0 || !strings.Contains(apiErr.Message, "Try again in ") {
		t.Fatalf("got %v, want a sentence that names the wait and a Retry-After", err)
	}
}

func tickets(t *testing.T, e *env, sessionID string) int {
	t.Helper()
	return int(scalar[int64](t, e, `SELECT count(*) FROM upload_ticket WHERE target_id = $1`, sessionID))
}

func TestACaptureReplayMeetsTheUploadPause(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	base := time.Now()
	e.s.Now = func() time.Time { return base }
	p := measuringCustomer(t, e)
	started, err := e.s.CreateCapture(ctx, p, 168, nil, "key-paused")
	if err != nil {
		t.Fatal(err)
	}
	jti := claimsOf(t, started.Upload.Ticket).JTI
	for i := 0; i < 5; i++ {
		e.deliver(t, kafka.EventModerationDecided,
			captureDecision(p, jti, started.ID, "refused_unsafe", uuid.NewString(), base.Add(-time.Duration(30-i)*time.Minute)), e.s.OnModerationDecided)
	}
	before := tickets(t, e, started.ID)
	_, err = e.s.CreateCapture(ctx, p, 168, nil, "key-paused")
	wantStatus(t, err, http.StatusTooManyRequests, "uploads_paused")
	wantWaitNamed(t, err)
	if n := tickets(t, e, started.ID); n != before {
		t.Fatalf("a paused replay issued %d ticket(s)", n-before)
	}
}

func TestACaptureReplayPastAwaitingUploadGetsNoTicket(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	p := measuringCustomer(t, e)
	started, err := e.s.CreateCapture(ctx, p, 168, nil, "key-moved-on")
	if err != nil {
		t.Fatal(err)
	}
	for _, status := range []string{"processing", "pending_save", "failed_qc", "failed", "complete"} {
		if err := e.db.AsSystem(ctx, func(tx pgx.Tx) error {
			_, err := tx.Exec(ctx, `UPDATE measurement_session SET status = $2 WHERE id = $1`, started.ID, status)
			return err
		}); err != nil {
			t.Fatal(err)
		}
		before := tickets(t, e, started.ID)
		again, err := e.s.CreateCapture(ctx, p, 168, nil, "key-moved-on")
		if err != nil {
			t.Fatalf("%s: replay = %v", status, err)
		}
		if again.ID != started.ID || again.Status != status || again.Upload != nil {
			t.Fatalf("%s: replay = %+v, want the session as it stands and no ticket", status, again)
		}
		if n := tickets(t, e, started.ID); n != before {
			t.Fatalf("%s: the replay issued %d ticket(s)", status, n-before)
		}
	}
	// While it still waits for its photos, the replay is a fresh ticket.
	if err := e.db.AsSystem(ctx, func(tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE measurement_session SET status = 'awaiting_upload' WHERE id = $1`, started.ID)
		return err
	}); err != nil {
		t.Fatal(err)
	}
	again, err := e.s.CreateCapture(ctx, p, 168, nil, "key-moved-on")
	if err != nil || again.Upload == nil || claimsOf(t, again.Upload.Ticket).Target.ID != started.ID {
		t.Fatalf("awaiting_upload replay = %v %+v, want a fresh ticket", err, again)
	}
}

func TestARetakeTicketMeetsTheUploadPause(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	base := time.Now()
	e.s.Now = func() time.Time { return base }
	p := measuringCustomer(t, e)
	started, err := e.s.CreateCapture(ctx, p, 168, nil, "")
	if err != nil {
		t.Fatal(err)
	}
	if err := e.db.AsSystem(ctx, func(tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE measurement_session SET status = 'failed_qc' WHERE id = $1`, started.ID)
		return err
	}); err != nil {
		t.Fatal(err)
	}
	jti := claimsOf(t, started.Upload.Ticket).JTI
	for i := 0; i < 5; i++ {
		e.deliver(t, kafka.EventModerationDecided,
			captureDecision(p, jti, started.ID, "refused_unsafe", uuid.NewString(), base.Add(-time.Duration(30-i)*time.Minute)), e.s.OnModerationDecided)
	}
	before := tickets(t, e, started.ID)
	_, err = e.s.RetakeTicket(ctx, p, started.ID, "side")
	wantStatus(t, err, http.StatusTooManyRequests, "uploads_paused")
	wantWaitNamed(t, err)
	if n := tickets(t, e, started.ID); n != before {
		t.Fatalf("a paused retake issued %d ticket(s)", n-before)
	}
	e.s.Now = func() time.Time { return base.Add(2 * time.Hour) }
	if _, err := e.s.RetakeTicket(ctx, p, started.ID, "side"); err != nil {
		t.Fatalf("RetakeTicket after the pause = %v", err)
	}
}
