package service_test

import (
	"context"
	"errors"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/alicebob/miniredis/v2"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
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

func TestACaptureReplayMeetsTheDailyQuota(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	p := measuringCustomer(t, e)
	started, err := e.s.CreateCapture(ctx, p, 168, nil, "key-quota")
	if err != nil {
		t.Fatal(err)
	}
	before := tickets(t, e, started.ID)
	e.s.Config.Limits.UploadBytesDay = 0
	_, err = e.s.CreateCapture(ctx, p, 168, nil, "key-quota")
	wantStatus(t, err, http.StatusTooManyRequests, "rate_limited")
	wantWaitNamed(t, err)
	if n := tickets(t, e, started.ID); n != before {
		t.Fatalf("a replay over the quota issued %d ticket(s)", n-before)
	}
}

func TestACaptureReplaySpendsTheRateLimit(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	mr := miniredis.RunT(t)
	e.s.Limiter = ratelimit.New(config.Redis{Host: mr.Host(), Port: mr.Port()})
	e.s.Config.Limits.CapturesPerMin = 2
	p := measuringCustomer(t, e)
	started, err := e.s.CreateCapture(ctx, p, 168, nil, "key-limit")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.CreateCapture(ctx, p, 168, nil, "key-limit"); err != nil {
		t.Fatalf("the first replay is within the limit: %v", err)
	}
	before := tickets(t, e, started.ID)
	_, err = e.s.CreateCapture(ctx, p, 168, nil, "key-limit")
	wantStatus(t, err, http.StatusTooManyRequests, "rate_limited")
	wantWaitNamed(t, err)
	if n := tickets(t, e, started.ID); n != before {
		t.Fatalf("a replay past the limit issued %d ticket(s)", n-before)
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
