package service_test

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// held is one upload the gate was unsure about, with the person's token.
type held struct {
	designer *service.Principal
	batch    *model.MediaBatch
	decision string
	review   string
	jti      string
	token    string
}

func sha(s string) string {
	sum := sha256.Sum256([]byte(s))
	return hex.EncodeToString(sum[:])
}

// decidedEvent is moderation.decided as the gateway publishes it.
func decidedEvent(accountID, jti, targetID, outcome, decision string, appeal map[string]any) map[string]any {
	reason := map[string]any{"allowed": nil, "refused_not_fashion": "not_fashion", "refused_unsure": "unsure", "refused_unsafe": "nudity_sexual"}[outcome]
	var message any
	if outcome != "allowed" {
		message = "A plain sentence for " + outcome
	}
	var index any
	if outcome != "allowed" {
		index = 0
	}
	ev := map[string]any{
		"decision_id": decision, "ticket_id": jti, "account_id": accountID,
		"target":    map[string]string{"kind": "post_media", "id": targetID},
		"gate_kind": "post", "outcome": outcome, "reason": reason, "message": message,
		"checks": []string{"fashion", "safety"}, "model_version": "fake-1", "policy_version": "gate-test", "index": index,
		"items": []any{map[string]any{"index": 0, "media": "image", "frames": 1, "outcome": outcome, "fashion_score": 0.5,
			"unsafe_scores": map[string]any{"nudity_sexual": 0.01, "gore_violence": 0, "hate_symbols": 0}}},
		"decided_at": time.Now().UTC().Format(time.RFC3339Nano),
	}
	if appeal != nil {
		ev["appeal"] = appeal
	}
	return ev
}

func appealOf(review, token string, expires time.Time) map[string]any {
	img := image(review)
	img["object"].(map[string]any)["content_type"] = "image/jpeg"
	return map[string]any{"token_sha256": sha(token), "images": []any{img}, "expires_at": expires.UTC().Format(time.RFC3339)}
}

// holdUpload starts a post-media batch for a new designer and records an
// unsure decision for it, with its copy in review/.
func holdUpload(t *testing.T, e *env, expires time.Time) held {
	t.Helper()
	ctx := context.Background()
	designer := e.signIn(t, "uid-"+uuid.NewString(), "d"+uuid.NewString()[:8]+"@example.com")
	if _, err := enableAdultDesigner(e.s, ctx, designer, "Ada Designs", "Bespoke · Lagos"); err != nil {
		t.Fatal(err)
	}
	designer = e.refresh(t, designer)
	batch, err := e.s.StartPostMedia(ctx, designer, 1)
	if err != nil {
		t.Fatal(err)
	}
	h := held{designer: designer, batch: batch, decision: uuid.NewString(), jti: claimsOf(t, batch.Upload.Ticket).JTI, token: uuid.NewString()}
	h.review = "apparule/test/review/post_media/" + batch.ID + "/" + h.decision + "/0.jpg"
	e.store.objects[h.review] = []byte("held-image")
	e.deliver(t, kafka.EventModerationDecided,
		decidedEvent(designer.AccountID, h.jti, batch.ID, "refused_unsure", h.decision, appealOf(h.review, h.token, expires)), e.s.OnModerationDecided)
	return h
}

func staffOf(t *testing.T, e *env) *service.Principal {
	t.Helper()
	p := e.signIn(t, "uid-staff-"+uuid.NewString(), "s"+uuid.NewString()[:8]+"@example.com")
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET is_staff = true WHERE id = $1`, p.AccountID)
		return err
	})
	return e.refresh(t, p)
}

func scalar[T any](t *testing.T, e *env, sql string, args ...any) T {
	t.Helper()
	var v T
	e.system(t, func(ctx context.Context, tx pgx.Tx) error { return tx.QueryRow(ctx, sql, args...).Scan(&v) })
	return v
}

func TestGateDecisionsAreRecordedOnceAndOnlyForRealTickets(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	designer := e.signIn(t, "uid-ada", "ada@example.com")
	if _, err := enableAdultDesigner(e.s, ctx, designer, "Ada Designs", "Bespoke · Lagos"); err != nil {
		t.Fatal(err)
	}
	designer = e.refresh(t, designer)
	batch, err := e.s.StartPostMedia(ctx, designer, 1)
	if err != nil {
		t.Fatal(err)
	}
	jti := claimsOf(t, batch.Upload.Ticket).JTI
	for _, outcome := range []string{"allowed", "refused_not_fashion", "refused_unsafe"} {
		id := uuid.NewString()
		ev := decidedEvent(designer.AccountID, jti, batch.ID, outcome, id, nil)
		e.deliver(t, kafka.EventModerationDecided, ev, e.s.OnModerationDecided)
		e.deliver(t, kafka.EventModerationDecided, ev, e.s.OnModerationDecided) // a replay changes nothing
		got := scalar[string](t, e, `SELECT outcome || '/' || coalesce(reason, '-') || '/' || model_version || '/' || policy_version
			FROM upload_moderation WHERE decision_id = $1`, id)
		want := map[string]string{"allowed": "allowed/-", "refused_not_fashion": "refused_not_fashion/not_fashion", "refused_unsafe": "refused_unsafe/nudity_sexual"}[outcome]
		if got != want+"/fake-1/gate-test" {
			t.Errorf("%s: stored %q", outcome, got)
		}
	}
	if n := scalar[int](t, e, `SELECT count(*) FROM upload_moderation WHERE account_id = $1`, designer.AccountID); n != 3 {
		t.Errorf("decisions = %d, want 3", n)
	}
	// Only unsure decisions carry an appeal.
	if n := scalar[int](t, e, `SELECT count(*) FROM upload_moderation WHERE appeal_status IS NOT NULL`); n != 0 {
		t.Errorf("appeals on refusals that can't be appealed = %d", n)
	}
	// An allowed decision leaves the batch's own answer alone; a refusal shows its message.
	got, err := e.s.MediaBatch(ctx, designer, batch.ID)
	if err != nil || got.Status != "awaiting_upload" || got.Moderation == nil || got.Moderation.CanAppeal {
		t.Fatalf("batch after refusals: %v %+v %+v", err, got, got.Moderation)
	}

	// A decision for a ticket nobody issued, or issued to someone else, is dropped.
	e.deliver(t, kafka.EventModerationDecided, decidedEvent(designer.AccountID, "no-such-ticket", batch.ID, "refused_not_fashion", uuid.NewString(), nil), e.s.OnModerationDecided)
	e.deliver(t, kafka.EventModerationDecided, decidedEvent(uuid.NewString(), jti, batch.ID, "refused_not_fashion", uuid.NewString(), nil), e.s.OnModerationDecided)
	if n := scalar[int](t, e, `SELECT count(*) FROM upload_moderation`); n != 3 {
		t.Errorf("decisions after bad ones = %d, want 3", n)
	}

	// Held copies outside review/ (or in another bucket) are not trusted.
	foreign := appealOf("apparule/test/media/someone-elses-post/0.jpg", "foreign-token", time.Now().Add(time.Hour))
	e.deliver(t, kafka.EventModerationDecided, decidedEvent(designer.AccountID, jti, batch.ID, "refused_unsure", uuid.NewString(), foreign), e.s.OnModerationDecided)
	if n := scalar[int](t, e, `SELECT count(*) FROM upload_moderation WHERE outcome = 'refused_unsure'`); n != 0 {
		t.Errorf("unsure decision with a foreign key was stored")
	}
}

func TestAskForReviewThenApprove(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	h := holdUpload(t, e, time.Now().Add(7*24*time.Hour))
	staff := staffOf(t, e)

	got, err := e.s.MediaBatch(ctx, h.designer, h.batch.ID)
	if err != nil || got.Moderation == nil || got.Moderation.Outcome != "refused_unsure" || !got.Moderation.CanAppeal ||
		got.Moderation.Appeal == nil || *got.Moderation.Appeal != "available" {
		t.Fatalf("batch before the appeal: %v %+v", err, got.Moderation)
	}

	// Someone else's token, a made-up one and an empty one all fail.
	other := e.signIn(t, "uid-other", "other@example.com")
	if _, err := e.s.AskForReview(ctx, other, h.token); code(err) != "appeal_not_found" {
		t.Errorf("another account's appeal: %v", err)
	}
	if _, err := e.s.AskForReview(ctx, h.designer, "made-up"); code(err) != "appeal_not_found" {
		t.Errorf("unknown token: %v", err)
	}
	if _, err := e.s.AskForReview(ctx, h.designer, " "); code(err) != "validation_failed" {
		t.Errorf("empty token: %v", err)
	}

	res, err := e.s.AskForReview(ctx, h.designer, h.token)
	if err != nil || res.Status != "in_review" || res.BatchID != h.batch.ID {
		t.Fatalf("ask for review: %v %+v", err, res)
	}
	if again, err := e.s.AskForReview(ctx, h.designer, h.token); err != nil || again.Status != "in_review" {
		t.Errorf("asking twice: %v %+v", err, again)
	}
	if n := scalar[int](t, e, `SELECT count(*) FROM report WHERE subject_kind = 'upload'`); n != 1 {
		t.Errorf("reports filed = %d, want 1", n)
	}

	// The batch waits in review; the spent ticket takes no more uploads.
	got, _ = e.s.MediaBatch(ctx, h.designer, h.batch.ID)
	if got.Status != "in_review" || got.Moderation.CanAppeal || *got.Moderation.Appeal != "in_review" {
		t.Fatalf("batch in review: %+v %+v", got, got.Moderation)
	}
	late := "apparule/test/tmp/post_media/" + h.batch.ID + "/late.jpg"
	e.store.objects[late] = []byte("late")
	e.deliver(t, kafka.EventMediaUploaded, map[string]any{"ticket_id": h.jti, "account_id": h.designer.AccountID,
		"target": map[string]string{"kind": "post_media", "id": h.batch.ID}, "images": []any{image(late)}}, e.s.OnMediaUploaded)
	if got, _ = e.s.MediaBatch(ctx, h.designer, h.batch.ID); got.Status != "in_review" || len(got.Items) != 0 {
		t.Errorf("an upload on the spent ticket changed the batch: %+v", got)
	}

	// The report is in the staff queue with a thumbnail of the held photo.
	q, err := e.s.ModerationQueue(ctx, staff, service.Paging{Limit: 20})
	if err != nil {
		t.Fatal(err)
	}
	raw, _ := json.Marshal(q)
	if !strings.Contains(string(raw), `"subject_kind":"upload"`) || !strings.Contains(string(raw), "https://signed.test/"+h.review) {
		t.Fatalf("queue lacks the appeal: %s", raw)
	}
	reportID := scalar[string](t, e, `SELECT id::text FROM report WHERE subject_kind = 'upload'`)

	if _, err := e.s.ActOnReport(ctx, h.designer, reportID, "approve_upload"); code(err) != "forbidden" {
		t.Errorf("non-staff approving: %v", err)
	}
	if _, err := e.s.ActOnReport(ctx, staff, reportID, "hide_post"); code(err) != "validation_failed" {
		t.Errorf("hide_post on an upload: %v", err)
	}
	rep, err := e.s.ActOnReport(ctx, staff, reportID, "approve_upload")
	if err != nil || rep.Status != "actioned" || rep.SubjectPreview.ThumbURL != nil {
		t.Fatalf("approve: %v %+v", err, rep)
	}
	got, _ = e.s.MediaBatch(ctx, h.designer, h.batch.ID)
	if got.Status != "ready" || len(got.Items) != 1 || *got.Moderation.Appeal != "approved" {
		t.Fatalf("batch after approval: %+v %+v", got, got.Moderation)
	}
	tmp := "apparule/test/tmp/post_media/" + h.batch.ID + "/" + h.jti + "/0.jpg"
	if string(e.store.objects[tmp]) != "held-image" {
		t.Errorf("approved photo not in tmp/")
	}
	if _, ok := e.store.objects[h.review]; ok {
		t.Errorf("held copy kept after the answer")
	}
	if n := scalar[int](t, e, `SELECT count(*) FROM upload_moderation WHERE appeal_images IS NOT NULL`); n != 0 {
		t.Errorf("held image list kept")
	}
	if _, err := e.s.ActOnReport(ctx, staff, reportID, "dismiss"); code(err) != "already_actioned" {
		t.Errorf("answering twice: %v", err)
	}
	// The approved photo goes on to publish like any other.
	var in service.PostInput
	body := `{"caption":"Ankara wrap gown","style_tags":["Ankara"],"price":{"amount_minor":4500000,"currency":"NGN"},"media":[{"media_id":"` + got.Items[0].ID + `"}]}`
	if err := json.Unmarshal([]byte(body), &in); err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.CreatePost(ctx, h.designer, in); err != nil {
		t.Errorf("publishing the approved photo: %v", err)
	}
}

func TestAskForReviewThenDismiss(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	staff := staffOf(t, e)

	for _, action := range []string{"dismiss", "suspend_account"} {
		h := holdUpload(t, e, time.Now().Add(time.Hour))
		if _, err := e.s.AskForReview(ctx, h.designer, h.token); err != nil {
			t.Fatal(err)
		}
		reportID := scalar[string](t, e, `SELECT appeal_report_id::text FROM upload_moderation WHERE decision_id = $1`, h.decision)
		rep, err := e.s.ActOnReport(ctx, staff, reportID, action)
		if err != nil {
			t.Fatalf("%s: %v", action, err)
		}
		want := map[string]string{"dismiss": "dismissed", "suspend_account": "actioned"}[action]
		if rep.Status != want {
			t.Errorf("%s: report %s, want %s", action, rep.Status, want)
		}
		got, _ := e.s.MediaBatch(ctx, h.designer, h.batch.ID)
		if got.Status != "refused" || len(got.Items) != 0 || *got.Moderation.Appeal != "dismissed" {
			t.Errorf("%s: batch %+v %+v", action, got, got.Moderation)
		}
		if _, ok := e.store.objects[h.review]; ok {
			t.Errorf("%s: held copy kept", action)
		}
		suspended := scalar[bool](t, e, `SELECT suspended_at IS NOT NULL FROM account WHERE id = $1`, h.designer.AccountID)
		if suspended != (action == "suspend_account") {
			t.Errorf("%s: suspended = %v", action, suspended)
		}
		// A ticket whose appeal was answered cannot ask again.
		_, err = e.s.AskForReview(ctx, h.designer, h.token)
		var apiErr *service.Error
		if !errors.As(err, &apiErr) || apiErr.Status != http.StatusConflict || apiErr.Code != "appeal_closed" {
			t.Errorf("%s: asking again after the answer: %v", action, err)
		}
	}
}

func TestAppealGuards(t *testing.T) {
	e := setup(t)
	ctx := context.Background()

	// The window has passed.
	late := holdUpload(t, e, time.Now().Add(-time.Minute))
	if _, err := e.s.AskForReview(ctx, late.designer, late.token); code(err) != "appeal_expired" {
		t.Errorf("expired window: %v", err)
	}

	// Another upload filled the batch first: there is nothing to appeal.
	replaced := holdUpload(t, e, time.Now().Add(time.Hour))
	key := "apparule/test/tmp/post_media/" + replaced.batch.ID + "/ok.jpg"
	e.store.objects[key] = []byte("ok")
	e.deliver(t, kafka.EventMediaUploaded, map[string]any{"ticket_id": replaced.jti, "account_id": replaced.designer.AccountID,
		"target": map[string]string{"kind": "post_media", "id": replaced.batch.ID}, "images": []any{image(key)}}, e.s.OnMediaUploaded)
	if _, err := e.s.AskForReview(ctx, replaced.designer, replaced.token); code(err) != "appeal_unavailable" {
		t.Errorf("replaced upload: %v", err)
	}

	// approve_upload means nothing for an ordinary report.
	staff := staffOf(t, e)
	post := e.signIn(t, "uid-reporter", "reporter@example.com")
	rep, err := e.s.FileReport(ctx, post, "account", staff.Username, "spam", nil)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.ActOnReport(ctx, staff, rep.ID, "approve_upload"); code(err) != "validation_failed" {
		t.Errorf("approve_upload on an account report: %v", err)
	}

	// Staff can't approve once the held copy is gone.
	gone := holdUpload(t, e, time.Now().Add(time.Hour))
	if _, err := e.s.AskForReview(ctx, gone.designer, gone.token); err != nil {
		t.Fatal(err)
	}
	delete(e.store.objects, gone.review)
	reportID := scalar[string](t, e, `SELECT appeal_report_id::text FROM upload_moderation WHERE decision_id = $1`, gone.decision)
	if _, err := e.s.ActOnReport(ctx, staff, reportID, "approve_upload"); code(err) != "appeal_expired" {
		t.Errorf("approving a vanished copy: %v", err)
	}
	if got, _ := e.s.MediaBatch(ctx, gone.designer, gone.batch.ID); got.Status != "in_review" {
		t.Errorf("a failed approval changed the batch: %+v", got)
	}
}

func TestExpiredAppealsAreClosedAndTheirCopiesReleased(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	open := holdUpload(t, e, time.Now().Add(time.Hour))
	review := holdUpload(t, e, time.Now().Add(time.Hour))
	if _, err := e.s.AskForReview(ctx, review.designer, review.token); err != nil {
		t.Fatal(err)
	}
	orphan := holdUpload(t, e, time.Now().Add(time.Hour))
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		// The orphan's batch aged out; the in-review appeal's window ran out.
		if _, err := tx.Exec(ctx, `DELETE FROM media_batch WHERE id = $1`, orphan.batch.ID); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, `UPDATE upload_moderation SET appeal_expires_at = now() - interval '1 minute' WHERE decision_id = $1`, review.decision)
		return err
	})
	// The in-review batch survives the unused-upload sweep.
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE media_batch SET created_at = now() - interval '3 days'`)
		if err != nil {
			return err
		}
		stale, err := repository.StaleMedia(ctx, tx, 24*time.Hour)
		if err != nil {
			return err
		}
		for _, id := range stale {
			if id == review.batch.ID {
				t.Errorf("an in-review batch was swept as unused")
			}
		}
		return nil
	})

	var keys []string
	e.system(t, func(ctx context.Context, tx pgx.Tx) (err error) {
		keys, err = repository.ExpireAppeals(ctx, tx)
		return err
	})
	if len(keys) != 2 {
		t.Fatalf("released copies = %v, want the orphan's and the expired review's", keys)
	}
	status := func(id string) string {
		return scalar[string](t, e, `SELECT appeal_status FROM upload_moderation WHERE decision_id = $1`, id)
	}
	if status(orphan.decision) != "expired" || status(review.decision) != "expired" || status(open.decision) != "available" {
		t.Errorf("statuses: orphan %s, review %s, open %s", status(orphan.decision), status(review.decision), status(open.decision))
	}
	if got := scalar[string](t, e, `SELECT status FROM media_batch WHERE id = $1`, review.batch.ID); got != "refused" {
		t.Errorf("expired in-review batch = %s, want refused", got)
	}
	if got := scalar[string](t, e, `SELECT status || '/' || coalesce(action, '-') FROM report WHERE subject_kind = 'upload'`); got != "dismissed/dismiss" {
		t.Errorf("report of an expired appeal = %s", got)
	}
	if n := scalar[int](t, e, `SELECT count(*) FROM upload_moderation WHERE appeal_images IS NOT NULL`); n != 1 {
		t.Errorf("held image lists left = %d, want only the open appeal's", n)
	}
}

// refuseAt delivers a refusal for the designer's batch that the gate decided at `at`.
func refuseAt(t *testing.T, e *env, p *service.Principal, batch *model.MediaBatch, outcome string, at time.Time) string {
	t.Helper()
	id := uuid.NewString()
	ev := decidedEvent(p.AccountID, claimsOf(t, batch.Upload.Ticket).JTI, batch.ID, outcome, id, nil)
	ev["decided_at"] = at.UTC().Format(time.RFC3339Nano)
	e.deliver(t, kafka.EventModerationDecided, ev, e.s.OnModerationDecided)
	return id
}

func newDesigner(t *testing.T, e *env) (*service.Principal, *model.MediaBatch) {
	t.Helper()
	ctx := context.Background()
	designer := e.signIn(t, "uid-"+uuid.NewString(), "d"+uuid.NewString()[:8]+"@example.com")
	if _, err := enableAdultDesigner(e.s, ctx, designer, "Ada Designs", "Bespoke · Lagos"); err != nil {
		t.Fatal(err)
	}
	designer = e.refresh(t, designer)
	batch, err := e.s.StartPostMedia(ctx, designer, 1)
	if err != nil {
		t.Fatal(err)
	}
	return designer, batch
}

func wantPaused(t *testing.T, e *env, p *service.Principal, wantMinutes string) {
	t.Helper()
	_, err := e.s.StartPostMedia(context.Background(), p, 1)
	var apiErr *service.Error
	if !errors.As(err, &apiErr) || apiErr.Status != http.StatusTooManyRequests || apiErr.Code != "uploads_paused" {
		t.Fatalf("StartPostMedia = %v, want 429 uploads_paused", err)
	}
	if apiErr.RetryAfter <= 0 || apiErr.RetryAfter > time.Hour {
		t.Errorf("RetryAfter = %v, want within the hour", apiErr.RetryAfter)
	}
	if !strings.Contains(apiErr.Message, "paused") || !strings.Contains(apiErr.Message, wantMinutes) {
		t.Errorf("message %q, want a plain sentence naming %s", apiErr.Message, wantMinutes)
	}
}

func wantAllowed(t *testing.T, e *env, p *service.Principal) {
	t.Helper()
	if _, err := e.s.StartPostMedia(context.Background(), p, 1); err != nil {
		t.Fatalf("StartPostMedia = %v, want a ticket", err)
	}
}

func TestFiveRefusalsInAnHourPauseUploadsForAnHour(t *testing.T) {
	e := setup(t)
	base := time.Now()
	e.s.Now = func() time.Time { return base }

	// Four refusals are not enough; the fifth pauses uploads for an hour from it.
	designer, batch := newDesigner(t, e)
	for i := 0; i < 4; i++ {
		refuseAt(t, e, designer, batch, "refused_not_fashion", base.Add(-time.Duration(50-i)*time.Minute))
	}
	wantAllowed(t, e, designer)
	refuseAt(t, e, designer, batch, "refused_unsafe", base.Add(-10*time.Minute))
	wantPaused(t, e, designer, "50 minutes")

	// The pause ends an hour after the fifth refusal and the account is not paused again by the same ones.
	e.s.Now = func() time.Time { return base.Add(51 * time.Minute) }
	wantAllowed(t, e, designer)
	e.s.Now = func() time.Time { return base.Add(5 * time.Hour) }
	wantAllowed(t, e, designer)
	e.s.Now = func() time.Time { return base }

	// It is per account: someone else is not paused by these refusals.
	other, _ := newDesigner(t, e)
	wantAllowed(t, e, other)

	// Five refusals spread over more than an hour never reach the limit.
	slow, slowBatch := newDesigner(t, e)
	for i := 0; i < 5; i++ {
		refuseAt(t, e, slow, slowBatch, "refused_not_fashion", base.Add(-time.Duration(i)*20*time.Minute))
	}
	wantAllowed(t, e, slow)

	// Allowed decisions never count.
	good, goodBatch := newDesigner(t, e)
	for i := 0; i < 8; i++ {
		refuseAt(t, e, good, goodBatch, "allowed", base.Add(-time.Duration(i)*time.Minute))
	}
	wantAllowed(t, e, good)
}

func TestAnApprovedAppealDoesNotCountTowardThePause(t *testing.T) {
	e := setup(t)
	base := time.Now()
	e.s.Now = func() time.Time { return base }
	designer, batch := newDesigner(t, e)
	ids := make([]string, 5)
	for i := range ids {
		id := uuid.NewString()
		review := "apparule/test/review/post_media/" + batch.ID + "/" + id + "/0.jpg"
		e.store.objects[review] = []byte("held-image")
		ev := decidedEvent(designer.AccountID, claimsOf(t, batch.Upload.Ticket).JTI, batch.ID, "refused_unsure", id,
			appealOf(review, uuid.NewString(), base.Add(time.Hour)))
		ev["decided_at"] = base.Add(-time.Duration(30-i) * time.Minute).UTC().Format(time.RFC3339Nano)
		e.deliver(t, kafka.EventModerationDecided, ev, e.s.OnModerationDecided)
		ids[i] = id
	}
	wantPaused(t, e, designer, "minutes")
	setAppeal := func(status string) {
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			_, err := tx.Exec(ctx, `UPDATE upload_moderation SET appeal_status = $2 WHERE decision_id = $1`, ids[0], status)
			return err
		})
	}
	setAppeal("approved")
	wantAllowed(t, e, designer)
	// A dismissed appeal still counts.
	setAppeal("dismissed")
	wantPaused(t, e, designer, "minutes")
}

// measuringCustomer signs in a customer who may start a capture.
func measuringCustomer(t *testing.T, e *env) *service.Principal {
	t.Helper()
	ctx := context.Background()
	p := e.signIn(t, "uid-"+uuid.NewString(), "c"+uuid.NewString()[:8]+"@example.com")
	for _, d := range []string{"tos", "privacy"} {
		if _, err := e.s.RecordConsent(ctx, p, d, "2026-07"); err != nil {
			t.Fatal(err)
		}
	}
	tmpl := "women"
	if _, err := e.s.UpdateMe(ctx, p, service.MePatch{MeasurementTemplate: &tmpl, TemplateSet: true}); err != nil {
		t.Fatal(err)
	}
	return p
}

// captureDecision is the gate's safety-only decision on a capture's two photos.
func captureDecision(p *service.Principal, jti, sessionID, outcome, decision string, at time.Time) map[string]any {
	ev := decidedEvent(p.AccountID, jti, sessionID, outcome, decision, nil)
	ev["target"] = map[string]string{"kind": "capture", "id": sessionID}
	ev["gate_kind"], ev["checks"] = "capture", []string{"safety"}
	item := ev["items"].([]any)[0].(map[string]any)
	item["fashion_score"] = nil
	ev["items"] = []any{item, map[string]any{"index": 1, "media": "image", "frames": 1, "outcome": "allowed", "fashion_score": nil,
		"unsafe_scores": map[string]any{"nudity_sexual": 0.01, "gore_violence": 0, "hate_symbols": 0}}}
	ev["decided_at"] = at.UTC().Format(time.RFC3339Nano)
	return ev
}

func TestACaptureDecisionIsKeptWithScoresOnlyAndNeverHeld(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	p := measuringCustomer(t, e)
	started, err := e.s.CreateCapture(ctx, p, 168, nil, "")
	if err != nil {
		t.Fatal(err)
	}
	jti := claimsOf(t, started.Upload.Ticket).JTI
	id := uuid.NewString()
	e.deliver(t, kafka.EventModerationDecided, captureDecision(p, jti, started.ID, "refused_unsafe", id, time.Now()), e.s.OnModerationDecided)
	got := scalar[string](t, e, `SELECT target_kind || '/' || gate_kind || '/' || outcome || '/' || (appeal_status IS NULL)::text || '/' || (appeal_images IS NULL)::text
		FROM upload_moderation WHERE decision_id = $1`, id)
	if got != "capture/capture/refused_unsafe/true/true" {
		t.Fatalf("capture decision = %s", got)
	}
	// Nothing can hold a measurement photo for review, whatever writes the row.
	err = e.db.AsSystem(ctx, func(tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE upload_moderation SET appeal_images = '[]' WHERE decision_id = $1`, id)
		return err
	})
	if err == nil || !strings.Contains(err.Error(), "upload_moderation_capture_never_held") {
		t.Fatalf("holding a capture = %v, want the never-held check", err)
	}
}

func TestUnsafeCaptureRefusalsPauseCapturesLikeAnyUpload(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	base := time.Now()
	e.s.Now = func() time.Time { return base }
	p := measuringCustomer(t, e)
	started, err := e.s.CreateCapture(ctx, p, 168, nil, "")
	if err != nil {
		t.Fatal(err)
	}
	jti := claimsOf(t, started.Upload.Ticket).JTI
	for i := 0; i < 5; i++ {
		e.deliver(t, kafka.EventModerationDecided,
			captureDecision(p, jti, started.ID, "refused_unsafe", uuid.NewString(), base.Add(-time.Duration(30-i)*time.Minute)), e.s.OnModerationDecided)
	}
	_, err = e.s.CreateCapture(ctx, p, 168, nil, "")
	var apiErr *service.Error
	if !errors.As(err, &apiErr) || apiErr.Status != http.StatusTooManyRequests || apiErr.Code != "uploads_paused" {
		t.Fatalf("CreateCapture = %v, want 429 uploads_paused", err)
	}
	e.s.Now = func() time.Time { return base.Add(2 * time.Hour) }
	if _, err := e.s.CreateCapture(ctx, p, 168, nil, ""); err != nil {
		t.Fatalf("CreateCapture after the pause = %v", err)
	}
}
