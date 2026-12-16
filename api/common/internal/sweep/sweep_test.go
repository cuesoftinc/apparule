package sweep

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

func TestPaymentsSweepSkipsWhenPaystackIsNotConfigured(t *testing.T) {
	var logs bytes.Buffer
	previous := slog.Default()
	slog.SetDefault(slog.New(slog.NewTextHandler(&logs, nil)))
	t.Cleanup(func() { slog.SetDefault(previous) })

	job := &Sweeper{Services: &service.Services{Config: &config.Config{}}}
	if err := job.Payments(context.Background()); err != nil {
		t.Fatalf("unconfigured sweep should skip cleanly: %v", err)
	}
	if !strings.Contains(logs.String(), "payment verification sweep skipped") ||
		!strings.Contains(logs.String(), "Paystack is not configured") {
		t.Fatalf("missing clear skip diagnostic: %s", logs.String())
	}
}

func TestReconcileLooksPastBothEdgesButNotIntoTheFuture(t *testing.T) {
	now := time.Date(2026, 10, 19, 11, 2, 0, 0, time.UTC)
	from, to, lookupFrom, lookupTo := reconcileWindow(now)
	want := func(name string, got time.Time, hh, mm int) {
		if exp := time.Date(2026, 10, 19, hh, mm, 0, 0, time.UTC); !got.Equal(exp) {
			t.Errorf("%s = %s, want %s", name, got, exp)
		}
	}
	want("from", from, 9, 45)
	want("to", to, 10, 45)
	want("lookup from", lookupFrom, 9, 30)
	want("lookup to", lookupTo, 11, 0)
	if lookupTo.After(now) {
		t.Fatal("the lookup must not reach past now: the ledger can't have it yet")
	}
	// Consecutive runs cover every instant exactly once.
	nextFrom, _, _, _ := reconcileWindow(now.Add(time.Hour))
	if !nextFrom.Equal(to) {
		t.Fatalf("windows must tile: next from %s, this to %s", nextFrom, to)
	}
}

func TestAPassThatChangedNothingIsDebug(t *testing.T) {
	if got := idleLevel(0, 0, 0); got != slog.LevelDebug {
		t.Fatalf("idle pass level %v, want debug", got)
	}
	for _, counts := range [][]int64{{1, 0, 0}, {0, 2, 0}, {0, 0, 3}} {
		if got := idleLevel(counts...); got != slog.LevelInfo {
			t.Fatalf("pass %v level %v, want info", counts, got)
		}
	}
}

// fakeStore is a storage.Store whose Delete and List results are scripted by key and prefix.
// A deletion the store accepts removes the object, so a later pass no longer lists it.
type fakeStore struct {
	storage.Store
	objects    map[string][]storage.Object
	deleteErr  map[string]error
	listErr    map[string]error
	deleteCall []string
}

func (f *fakeStore) Prefix() string { return "p" }

func (f *fakeStore) List(_ context.Context, prefix string) ([]storage.Object, error) {
	if err := f.listErr[prefix]; err != nil {
		return nil, err
	}
	return append([]storage.Object(nil), f.objects[prefix]...), nil
}

func (f *fakeStore) Delete(_ context.Context, key string) error {
	f.deleteCall = append(f.deleteCall, key)
	if err := f.deleteErr[key]; err != nil {
		return err
	}
	for prefix, list := range f.objects {
		for i, o := range list {
			if o.Key == key {
				f.objects[prefix] = append(list[:i:i], list[i+1:]...)
				break
			}
		}
	}
	return nil
}

func (f *fakeStore) holds(key string) bool {
	for _, list := range f.objects {
		for _, o := range list {
			if o.Key == key {
				return true
			}
		}
	}
	return false
}

func captureLogs(t *testing.T) *bytes.Buffer {
	t.Helper()
	var logs bytes.Buffer
	previous := slog.Default()
	slog.SetDefault(slog.New(slog.NewTextHandler(&logs, nil)))
	t.Cleanup(func() { slog.SetDefault(previous) })
	return &logs
}

var sweepNow = time.Date(2026, 11, 27, 12, 0, 0, 0, time.UTC)

func TestRejectedDeleteCountsAsFailureNotDeletion(t *testing.T) {
	old := sweepNow.Add(-48 * time.Hour)
	older := sweepNow.Add(-72 * time.Hour)
	store := &fakeStore{
		objects: map[string][]storage.Object{
			"p/compute/": {{Key: "p/compute/ok", Created: old}, {Key: "p/compute/denied", Created: older}, {Key: "p/compute/fresh", Created: sweepNow}},
			"p/tmp/":     {{Key: "p/tmp/gone", Created: old}},
		},
		deleteErr: map[string]error{
			"p/compute/denied": errors.New("access denied"),
			"p/tmp/gone":       storage.ErrMissing,
			"row-key-bad":      errors.New("access denied"),
		},
	}
	job := &Sweeper{Store: store}
	counts := map[string]int64{}
	var total objectTally
	failures := job.sweepObjects(context.Background(), []string{"row-key-ok", "row-key-bad"}, sweepNow, counts, &total)
	if failures != 2 {
		t.Fatalf("failures = %d, want 2", failures)
	}
	want := objectTally{attempted: 5, deleted: 2, absent: 1, failed: 2, oldest: older}
	if total != want {
		t.Fatalf("total = %+v, want %+v", total, want)
	}
	if counts["row_objects"] != 1 || counts["objects"] != 1 || counts["listings_failed"] != 0 {
		t.Fatalf("counts = %v", counts)
	}
	for _, key := range store.deleteCall {
		if key == "p/compute/fresh" {
			t.Fatal("an object newer than the cutoff was deleted")
		}
	}
	total.report(sweepNow, counts)
	if counts["objects_attempted"] != 5 || counts["objects_absent"] != 1 || counts["objects_failed"] != 2 || counts["oldest_outstanding_age_s"] != 72*3600 {
		t.Fatalf("report = %v", counts)
	}
}

func TestOldestOutstandingIsZeroWhenNothingFailed(t *testing.T) {
	counts := map[string]int64{}
	(&objectTally{attempted: 2, deleted: 1, absent: 1}).report(sweepNow, counts)
	if counts["oldest_outstanding_age_s"] != 0 || counts["objects_failed"] != 0 {
		t.Fatalf("report = %v", counts)
	}
}

func TestListingErrorMarksTheSweepPartial(t *testing.T) {
	logs := captureLogs(t)
	store := &fakeStore{
		objects: map[string][]storage.Object{
			"p/tmp/": {{Key: "p/tmp/secret-photo.jpg", Created: sweepNow.Add(-48 * time.Hour)}},
		},
		listErr:   map[string]error{"p/compute/": errors.New("backend unavailable")},
		deleteErr: map[string]error{"p/tmp/secret-photo.jpg": errors.New("denied")},
	}
	job := &Sweeper{Store: store}
	counts := map[string]int64{}
	var total objectTally
	if failures := job.sweepObjects(context.Background(), nil, sweepNow, counts, &total); failures != 2 {
		t.Fatalf("failures = %d, want 2 (one listing, one deletion)", failures)
	}
	if counts["listings_failed"] != 1 || counts["objects"] != 0 || total.failed != 1 {
		t.Fatalf("counts = %v total = %+v", counts, total)
	}
	if strings.Contains(logs.String(), "secret-photo") {
		t.Fatalf("log names an object key: %s", logs.String())
	}
}

func TestListingFailureAloneFailsTheSweep(t *testing.T) {
	logs := captureLogs(t)
	store := &fakeStore{listErr: map[string]error{"p/compute/": errors.New("backend unavailable")}}
	job := &Sweeper{Store: store, Now: func() time.Time { return sweepNow },
		HeldKeys: func(context.Context, []string) (map[string]bool, error) { return nil, nil }}
	counts := map[string]int64{}
	err := job.sweepStore(context.Background(), nil, counts)
	if err == nil {
		t.Fatal("a listing failure left the sweep reported as complete")
	}
	if counts["listings_failed"] != 1 || counts["objects_failed"] != 0 {
		t.Fatalf("counts = %v", counts)
	}
	if !strings.Contains(logs.String(), "retention swept partially") || strings.Contains(logs.String(), `msg="retention swept"`) {
		t.Fatalf("log = %s", logs.String())
	}
}

func TestRejectedDeletionFailsTheSweepAndLogsNoKey(t *testing.T) {
	logs := captureLogs(t)
	store := &fakeStore{
		objects:   map[string][]storage.Object{"p/tmp/": {{Key: "p/tmp/secret-photo.jpg", Created: sweepNow.Add(-48 * time.Hour)}}},
		deleteErr: map[string]error{"p/tmp/secret-photo.jpg": errors.New("denied for p/tmp/secret-photo.jpg")},
	}
	job := &Sweeper{Store: store, Now: func() time.Time { return sweepNow },
		HeldKeys: func(context.Context, []string) (map[string]bool, error) { return nil, nil }}
	counts := map[string]int64{}
	if err := job.sweepStore(context.Background(), nil, counts); err == nil {
		t.Fatal("a rejected deletion left the sweep reported as complete")
	}
	if counts["objects"] != 0 || counts["objects_failed"] != 1 || counts["objects_attempted"] != 1 || counts["oldest_outstanding_age_s"] != 48*3600 {
		t.Fatalf("counts = %v", counts)
	}
	if strings.Contains(logs.String(), "secret-photo") {
		t.Fatalf("log names an object key: %s", logs.String())
	}
}

func TestACleanSweepSucceeds(t *testing.T) {
	store := &fakeStore{
		objects: map[string][]storage.Object{"p/tmp/": {{Key: "p/tmp/a", Created: sweepNow.Add(-48 * time.Hour)}}},
	}
	job := &Sweeper{Store: store, Now: func() time.Time { return sweepNow },
		HeldKeys: func(context.Context, []string) (map[string]bool, error) { return nil, nil }}
	counts := map[string]int64{}
	if err := job.sweepStore(context.Background(), nil, counts); err != nil {
		t.Fatalf("err = %v", err)
	}
	if counts["objects"] != 1 || counts["objects_failed"] != 0 || counts["oldest_outstanding_age_s"] != 0 || store.holds("p/tmp/a") {
		t.Fatalf("counts = %v", counts)
	}
}

func TestReconciliationRemovesAnObjectWhoseDeletionWasRejected(t *testing.T) {
	// The row is already gone, so only the object is left behind.
	old := sweepNow.Add(-48 * time.Hour)
	store := &fakeStore{
		objects:   map[string][]storage.Object{"p/captures/": {{Key: "p/captures/img", Created: old}, {Key: "p/captures/kept", Created: old}}},
		deleteErr: map[string]error{"p/captures/img": errors.New("denied"), "row-key": errors.New("denied")},
	}
	held := func(_ context.Context, keys []string) (map[string]bool, error) {
		out := map[string]bool{}
		for _, k := range keys {
			out[k] = k == "p/captures/kept"
		}
		return out, nil
	}
	job := &Sweeper{Store: store, Now: func() time.Time { return sweepNow }, HeldKeys: held}

	first := map[string]int64{}
	if err := job.sweepStore(context.Background(), []string{"p/captures/img"}, first); err == nil {
		t.Fatal("first pass hid the rejected deletion")
	}
	if first["objects_failed"] != 2 || first["orphans"] != 0 || !store.holds("p/captures/img") {
		t.Fatalf("first = %v", first)
	}

	delete(store.deleteErr, "p/captures/img")
	second := map[string]int64{}
	if err := job.sweepStore(context.Background(), nil, second); err != nil {
		t.Fatalf("second pass err = %v", err)
	}
	if second["orphans"] != 1 || second["objects_failed"] != 0 || second["oldest_outstanding_age_s"] != 0 {
		t.Fatalf("second = %v", second)
	}
	if store.holds("p/captures/img") {
		t.Fatal("the orphan pass did not remove the object")
	}
	if !store.holds("p/captures/kept") {
		t.Fatal("the orphan pass removed an object a row still points at")
	}
}

func TestOrphanListingErrorIsCountedAsFailure(t *testing.T) {
	store := &fakeStore{listErr: map[string]error{
		"p/captures/":    errors.New("backend unavailable"),
		"p/attachments/": errors.New("backend unavailable"),
	}}
	job := &Sweeper{Store: store}
	counts := map[string]int64{}
	var total objectTally
	failures := job.sweepOrphans(context.Background(), sweepNow, counts, &total)
	if counts["orphans"] != 0 || failures != 2 || counts["orphan_checks_failed"] != 2 {
		t.Fatalf("counts %v failures %d, want 0 orphans and 2 failures", counts, failures)
	}
}

func TestOrphanReferenceCheckFailureStopsTheOrphanPassAsFailure(t *testing.T) {
	store := &fakeStore{objects: map[string][]storage.Object{
		"p/captures/": {{Key: "p/captures/a", Created: sweepNow.Add(-48 * time.Hour)}},
	}}
	job := &Sweeper{Store: store, HeldKeys: func(context.Context, []string) (map[string]bool, error) {
		return nil, errors.New("database unavailable")
	}}
	counts := map[string]int64{}
	var total objectTally
	if failures := job.sweepOrphans(context.Background(), sweepNow, counts, &total); failures != 1 || len(store.deleteCall) != 0 {
		t.Fatalf("failures %d deleteCall %v, want 1 and none", failures, store.deleteCall)
	}
}

func TestRetentionBudgetStopsNewPurgesOnlyWhenSet(t *testing.T) {
	long := time.Now().Add(-time.Hour)
	if (&Sweeper{}).overBudget(long) {
		t.Fatal("no budget means a run is never cut")
	}
	if !(&Sweeper{Budget: time.Minute}).overBudget(long) || (&Sweeper{Budget: 2 * time.Hour}).overBudget(long) {
		t.Fatal("a run past its budget starts no more purges, and one inside it carries on")
	}
}

func TestASweepThatSettlesAfterItsJobKeepsTheJobsError(t *testing.T) {
	settled := 0
	s := &Sweeper{Settle: func(context.Context) { settled++ }}
	boom := errors.New("boom")
	if err := s.settledAfter(func(context.Context) error { return boom })(context.Background()); !errors.Is(err, boom) {
		t.Fatalf("error %v, want the job's", err)
	}
	if settled != 1 {
		t.Fatalf("settled %d times, want once", settled)
	}
}

func TestOrphanPassKeepsALadderCopyWhileItsMasterIsHeld(t *testing.T) {
	old := sweepNow.Add(-48 * time.Hour)
	store := &fakeStore{objects: map[string][]storage.Object{
		"p/attachments/": {
			{Key: "p/attachments/r/kept.jpg", Created: old},
			{Key: "p/attachments/r/kept.w640.webp", Created: old},
			{Key: "p/attachments/r/gone.w640.webp", Created: old},
		},
	}}
	job := &Sweeper{Store: store, HeldKeys: func(_ context.Context, keys []string) (map[string]bool, error) {
		out := map[string]bool{}
		for _, k := range keys {
			out[k] = k == "p/attachments/r/kept.jpg"
		}
		return out, nil
	}}
	counts := map[string]int64{}
	var total objectTally
	if failures := job.sweepOrphans(context.Background(), sweepNow, counts, &total); failures != 0 {
		t.Fatalf("failures = %d", failures)
	}
	if !store.holds("p/attachments/r/kept.w640.webp") || !store.holds("p/attachments/r/kept.jpg") {
		t.Fatal("the orphan pass removed a copy whose master a row still points at")
	}
	if store.holds("p/attachments/r/gone.w640.webp") {
		t.Fatal("the orphan pass kept a copy whose master is gone")
	}
}

// The garment gauge reads post_garment3d and designer_garment_sketch (repository.OpenGarment3D); a request left open in either must be
// expired, or one lost sketch holds the garment3d.open_age_seconds monitor in Alert for ever (staging, 12-16 Dec 2026).
func TestGarmentExpiryCoversEveryTableTheGaugeReads(t *testing.T) {
	gauge, err := os.ReadFile("../repository/observe.go")
	if err != nil {
		t.Fatal(err)
	}
	expire, err := os.ReadFile("../repository/garment3d.go")
	if err != nil {
		t.Fatal(err)
	}
	for _, table := range []string{"post_garment3d", "designer_garment_sketch"} {
		if !strings.Contains(string(gauge), "FROM "+table+" WHERE status IN ('queued', 'processing')") {
			t.Fatalf("the gauge no longer reads %s; update this check and the expiry together", table)
		}
		if !strings.Contains(string(expire), "UPDATE "+table+" SET status = 'failed', reason = $4, updated_at = now()") {
			t.Fatalf("ExpireOpenGarment3D does not fail open rows of %s", table)
		}
	}
	if GarmentIdleAfter <= 2*time.Hour || GarmentLostAfter < 24*time.Hour {
		t.Fatal("the expiry must outlast the 2 hour garment3d.open_age_seconds monitor and a day-long bulk redraw backlog")
	}
}
