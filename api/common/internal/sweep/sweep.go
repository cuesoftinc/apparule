// Package sweep holds the scheduled jobs (system-design.md §6.7). Cloud
// Scheduler calls POST /internal/jobs/{name} on common; cmd/jobs runs the
// same map by hand. All are lookup-then-write and safe to run twice.
package sweep

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/metrics"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

type Sweeper struct {
	DB       *repository.DB
	Store    storage.Store
	Services *service.Services
	Now      func() time.Time
	// Settle publishes the outbox and drains the consumers inside the
	// captures job, so work stuck on request-based CPU (S-14) finishes. Nil:
	// a running server's publisher and consumers do that.
	Settle func(context.Context)
	Limits config.Limits
	// Budget bounds one retention run: no account purge starts once it has
	// passed, and the next run resumes with the accounts still due. Zero is
	// unbounded (the manual runner has no scheduler deadline).
	Budget time.Duration
	// HeldKeys reports which keys a row still points at; nil reads the
	// database. Set only by tests.
	HeldKeys func(ctx context.Context, keys []string) (map[string]bool, error)
}

const defaultPaymentVerificationBatchSize = 25

// Jobs maps the job names to their functions.
func (s *Sweeper) Jobs() map[string]func(context.Context) error {
	return map[string]func(context.Context) error{
		"captures":      s.Captures,
		"orders":        s.Orders,
		"retention":     s.Retention,
		"reconcile":     s.Reconcile,
		"payments":      s.Payments,
		"shipping_poll": s.Services.ShippingPoll,
		"stories":       s.Stories,
		"media":         s.Media,
		// Queues every published photo post that has no 3D garment yet (Post to 3D).
		"garment3d_backfill": s.Services.Garment3DBackfill,
		// Tags every published post with no audience tag (R120); counts only unless POST_TAGS_BACKFILL=write or requeue.
		"post_tags_backfill": s.Services.PostTagsBackfill,
		"live_reaper":        s.settledAfter(s.Services.LiveReaper),
		// Every minute while a stream is open: the live provider samples a window of each connected output.
		"live_sample":     s.Services.LiveSample,
		"event_reminders": s.Services.EventReminders,
		// A parent's approval link: one reminder after three days, closed at a week.
		"parent_consent": s.Services.ParentConsentSweep,
		// The ads domain (docs/social-contract.md): counters_flush's ad half and ads_schedule.
		"ads_flush":    s.AdsFlush,
		"ads_schedule": s.AdsSchedule,
		// Evidence holds past 30 days; messaging and live add their parts in
		// social_retention.go.
		"social_retention": s.SocialRetention,
	}
}

// paymentsBudget is how long one Payments pass starts new verifications: the
// rest wait for the next pass, inside Cloud Scheduler's attempt deadline
// (180 s from cuesoft-iac#1170, which leaves room for a cold start).
const paymentsBudget = 45 * time.Second

// Payments verifies a bounded mix of recent and retained pending Apparule attempts.
// It holds no pooled connection between steps (the staging pool has one, so a
// held connection plus a second acquire waits on itself). Overlapping passes
// are safe: each reference is claimed by a conditional update, so only one
// pass verifies it.
func (s *Sweeper) Payments(ctx context.Context) error {
	if s.Services.Config.Paystack.APIKey == "" {
		slog.InfoContext(ctx, "payment verification sweep skipped", "step", "sweep", "reason", "Paystack is not configured")
		return nil
	}
	var refs []string
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		var err error
		limit := s.Limits.PaymentVerificationBatchSize
		if limit < 1 {
			limit = defaultPaymentVerificationBatchSize
		}
		refs, err = repository.PendingPaymentReferences(ctx, tx, limit)
		return err
	})
	if err != nil {
		return err
	}
	started := time.Now()
	checked, skipped, failed, deferred := 0, 0, 0, 0
	for i, ref := range refs {
		if ctx.Err() != nil || time.Since(started) > paymentsBudget {
			deferred = len(refs) - i
			break
		}
		requested, verifyErr := s.Services.VerifyPendingPayment(ctx, ref)
		if verifyErr != nil {
			failed++
			slog.WarnContext(ctx, "payment reference verification failed", "step", "sweep", "reference", ref, "error", verifyErr)
			continue
		}
		if requested {
			checked++
		} else {
			skipped++
		}
	}
	slog.InfoContext(ctx, "payments swept", "step", "sweep", "eligible", len(refs), "checked", checked, "skipped", skipped, "failed", failed, "deferred", deferred)
	s.settle(ctx)
	return nil
}

// Captures runs every minute (§6.1 "Timeouts", X-11 re-send):
//   - awaiting_upload past its ticket's life -> deleted;
//   - processing past ProcessingResend -> capture.ready queued again, once;
//   - processing past ProcessingFail -> failed with pipeline_busy;
//   - a garment 3D request open past GarmentLostAfter, or past GarmentIdleAfter on an idle queue -> failed;
//
// then settles: common publishes its outbox, drains its consumers and
// settles segmentation and commerce.
func (s *Sweeper) Captures(ctx context.Context) error {
	var expired, resent, failed int64
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		tag, err := tx.Exec(ctx, `DELETE FROM measurement_session s WHERE s.status = 'awaiting_upload'
			AND s.created_at < now() - interval '10 minutes'
			AND NOT EXISTS (SELECT 1 FROM upload_ticket t WHERE t.target_id = s.id AND t.used_at IS NULL AND t.expires_at > now())`)
		if err != nil {
			return err
		}
		expired = tag.RowsAffected()

		stuck, err := idList(ctx, tx, `SELECT id::text FROM measurement_session WHERE status = 'processing'
			AND resent_at IS NULL AND processing_since < now() - make_interval(secs => $1)`, s.Limits.ProcessingResend.Seconds())
		if err != nil {
			return err
		}
		for _, id := range stuck {
			if err := s.Services.ResendCapture(ctx, tx, id); err != nil {
				return err
			}
			resent++
		}

		tag, err = tx.Exec(ctx, `UPDATE measurement_session SET status = 'failed', error_code = 'pipeline_busy',
				processing_since = NULL
			WHERE status = 'processing' AND processing_since < now() - make_interval(secs => $1)`, s.Limits.ProcessingFail.Seconds())
		failed = tag.RowsAffected()
		return err
	})
	if err != nil {
		return err
	}
	slog.Log(ctx, idleLevel(expired, resent, failed), "captures swept", "step", "sweep", "expired", expired, "resent", resent, "failed", failed)
	metrics.Count(metrics.PipelineBusy, failed)
	// Posts with no audience tag are queued a few a pass (POST_TAGS_BACKFILL=write);
	// the settle below drains them. A failure here waits for the next pass.
	if tagged, err := s.Services.QueueUntaggedPosts(ctx); err != nil {
		slog.WarnContext(ctx, "post tags pass failed; the next pass retries", "step", "sweep", "error", err)
	} else if tagged > 0 {
		slog.InfoContext(ctx, "post tags queued", "step", "sweep", "queued", tagged)
	}
	s.expireGarments(ctx)
	s.Observe(ctx)
	s.settle(ctx)
	// Last: its asks wait on the worker, so the settle above never waits behind them.
	s.finishTryOns(ctx)
	return nil
}

// A garment 3D request is lost, and failed by the sweep, when it has been open GarmentLostAfter (a bulk redraw of every staging garment is a
// backlog of about 9 hours, so only a day is certain), or GarmentIdleAfter while nothing was answered in GarmentActiveWithin (the queue is idle).
const (
	GarmentLostAfter    = 24 * time.Hour
	GarmentIdleAfter    = 3 * time.Hour
	GarmentActiveWithin = time.Hour
)

// expireGarments fails the garment requests whose result never came back (see repository.ExpireOpenGarment3D). A failure waits for the next pass.
func (s *Sweeper) expireGarments(ctx context.Context) {
	var posts, sketches int64
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		now := time.Now()
		posts, sketches, err = repository.ExpireOpenGarment3D(ctx, tx, now.Add(-GarmentLostAfter), now.Add(-GarmentIdleAfter), now.Add(-GarmentActiveWithin))
		return err
	})
	if err != nil {
		slog.WarnContext(ctx, "garment requests not expired; the next pass retries", "step", "sweep", "error", err)
		return
	}
	if posts+sketches > 0 {
		slog.WarnContext(ctx, "garment 3D requests unanswered past the limit were failed", "step", "sweep", "posts", posts, "sketches", sketches, "after_s", int(GarmentIdleAfter.Seconds()))
	}
}

// finishTryOns tells the shoppers who left Try On that their 3D fit is ready (service.FinishTryOnWatches). A failure
// waits for the next pass.
func (s *Sweeper) finishTryOns(ctx context.Context) {
	n, err := s.Services.FinishTryOnWatches(ctx)
	if err != nil {
		slog.WarnContext(ctx, "try on watches not read; the next pass retries", "step", "sweep", "error", err)
		return
	}
	slog.Log(ctx, idleLevel(n.Notified, n.Ended, n.Expired), "try on watches swept", "step", "sweep",
		"asked", n.Asked, "notified", n.Notified, "ended", n.Ended, "expired", n.Expired)
}

// idleLevel is debug for a per-minute pass that changed nothing and info once it changed a row.
func idleLevel(counts ...int64) slog.Level {
	for _, n := range counts {
		if n != 0 {
			return slog.LevelInfo
		}
	}
	return slog.LevelDebug
}

// ordersLockKey names the Postgres advisory lock one Orders pass holds for its transaction.
const ordersLockKey = "apparule.sweep.orders"

// Orders runs hourly: the clocks of order-lifecycle.md §1.
//
// Only one pass runs at a time. Cloud Scheduler retries an hourly job whose answer is late (a cold start can take
// longer than its deadline), so a retry can arrive while the first pass is still working. Two passes would both see
// the same unpaid delivery held and ask commerce for its payout twice. The pass therefore takes a transaction-level
// advisory lock first and leaves the work to the pass that holds it. The lock is on the pass's own transaction, never
// a second connection: staging's pool has one.
func (s *Sweeper) Orders(ctx context.Context) error {
	const day = 24 * time.Hour
	counts := map[string]int{}
	skipped := false
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		var won bool
		if err := tx.QueryRow(ctx, `SELECT pg_try_advisory_xact_lock(hashtext($1))`, ordersLockKey).Scan(&won); err != nil {
			return err
		}
		if !won {
			skipped = true
			return nil
		}
		run := func(status, clock string, age time.Duration, name string, fn func(id string) error) error {
			ids, err := repository.DueOrders(ctx, tx, status, clock, age)
			if err != nil {
				return err
			}
			for _, id := range ids {
				if err := fn(id); err != nil {
					var apiErr *service.Error
					if errors.As(err, &apiErr) {
						continue // the order moved since the lookup
					}
					return err
				}
				counts[name]++
			}
			return nil
		}
		if err := run("quoted", "quoted_at", 7*day, "quote_expired", func(id string) error { return s.Services.ExpireQuote(ctx, tx, id) }); err != nil {
			return err
		}
		if err := run("quoted", "quoted_at", 5*day, "quote_reminder", func(id string) error { return s.Services.Remind(ctx, tx, id, "quote_reminder") }); err != nil {
			return err
		}
		if err := run("paid", "paid", 14*day, "escrow_timeout", func(id string) error { return s.Services.EscrowTimeout(ctx, tx, id) }); err != nil {
			return err
		}
		overdue := func(age time.Duration, name string, fn func(id string) error) error {
			ids, err := repository.OverdueOrders(ctx, tx, age)
			if err != nil {
				return err
			}
			for _, id := range ids {
				if err := fn(id); err != nil {
					var apiErr *service.Error
					if errors.As(err, &apiErr) {
						continue // the order moved since the lookup
					}
					return err
				}
				counts[name]++
			}
			return nil
		}
		if err := overdue(0, "due_reminder", func(id string) error { return s.Services.Remind(ctx, tx, id, "due_reminder") }); err != nil {
			return err
		}
		if err := overdue(7*day, "due_reminder_7", func(id string) error { return s.Services.Remind(ctx, tx, id, "due_reminder_7") }); err != nil {
			return err
		}
		if err := overdue(service.RefundOpenAfter, "refund_open", func(id string) error { return s.Services.OpenRefund(ctx, tx, id) }); err != nil {
			return err
		}
		if err := run("shipped", "release_clock", service.AutoReleaseAfter, "auto_confirmed", func(id string) error { return s.Services.AutoConfirm(ctx, tx, id) }); err != nil {
			return err
		}
		if err := run("shipped", "release_clock", 12*day, "reminder_12", func(id string) error { return s.Services.Remind(ctx, tx, id, "reminder_12") }); err != nil {
			return err
		}
		if err := run("shipped", "release_clock", 7*day, "reminder_7", func(id string) error { return s.Services.Remind(ctx, tx, id, "reminder_7") }); err != nil {
			return err
		}
		ids, err := repository.UnpaidDeliveries(ctx, tx, service.PayoutRetryAfter, service.PayoutRetries, service.PayoutBalanceRetryFor)
		if err != nil {
			return err
		}
		for _, id := range ids {
			if err := s.Services.RetryPayout(ctx, tx, id); err != nil {
				return err
			}
			counts["payout_retried"]++
		}
		stale, err := s.Services.FlagStalePayouts(ctx, tx)
		if err != nil {
			return err
		}
		counts["payout_transfer_stale"] = stale
		return nil
	})
	if err != nil {
		return err
	}
	if skipped {
		slog.Info("orders sweep skipped", "step", "sweep", "reason", "another pass is running")
		return nil
	}
	slog.Info("orders swept", "step", "sweep", "counts", counts)
	return nil
}

// Retention runs daily (flows/vault.md §1, §3; data-model.md §6.4).
func (s *Sweeper) Retention(ctx context.Context) error {
	started := time.Now()
	// Once a day, with the rest of the daily upkeep: the try on worker reads the render provider's balance and logs it (an empty one is an error
	// the monitors page on). It never changes how this sweep ends.
	s.Services.CheckRenderCredits(ctx)
	var keys []string
	counts := map[string]int64{}
	appleHeld, err := s.revokeAppleBeforePurge(ctx, counts)
	if err != nil {
		return err
	}
	connectHeld, err := s.closeConnectBeforePurge(ctx, counts)
	if err != nil {
		return err
	}
	err = s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		// Unsaved results (24 h) and abandoned failures go with their images.
		k, err := idList(ctx, tx, `SELECT a.object_key FROM capture_asset a JOIN measurement_session s ON s.id = a.session_id
			WHERE s.status IN ('pending_save', 'failed_qc', 'failed') AND s.created_at < now() - interval '24 hours'`)
		if err != nil {
			return err
		}
		keys = append(keys, k...)
		tag, err := tx.Exec(ctx, `DELETE FROM measurement_session WHERE status IN ('pending_save', 'failed_qc', 'failed')
			AND created_at < now() - interval '24 hours'`)
		if err != nil {
			return err
		}
		counts["sessions"] = tag.RowsAffected()

		// Saved capture images past their 30 days; measurements stay.
		k, err = idList(ctx, tx, `DELETE FROM capture_asset WHERE retention_until < now() RETURNING object_key`)
		if err != nil {
			return err
		}
		keys = append(keys, k...)
		counts["capture_images"] = int64(len(k))

		// A withdrawn model_training consent takes that person's items out of the training set.
		k, err = repository.DropWithdrawnTraining(ctx, tx)
		if err != nil {
			return fmt.Errorf("training set: %w", err)
		}
		keys = append(keys, k...)
		counts["training_items"] = int64(len(k))

		// Unused uploads (composer batches never posted, attachments never sent).
		stale, err := repository.StaleMedia(ctx, tx, 24*time.Hour)
		if err != nil {
			return err
		}
		if len(stale) > 0 {
			k, err = idList(ctx, tx, `SELECT object_key FROM media WHERE batch_id::text = ANY($1)`, stale)
			if err != nil {
				return err
			}
			keys = append(keys, k...)
			if err := repository.DeleteMediaBatches(ctx, tx, stale); err != nil {
				return err
			}
		}
		// Held copies of unsure uploads leave as soon as their appeal can't be answered.
		held, err := repository.ExpireAppeals(ctx, tx)
		if err != nil {
			return fmt.Errorf("appeals: %w", err)
		}
		keys = append(keys, held...)
		counts["appeal_copies"] = int64(len(held))
		for name, prune := range map[string]func() (int64, error){
			"threads":       func() (int64, error) { return repository.PruneThreads(ctx, tx, 30*24*time.Hour) },
			"notifications": func() (int64, error) { return repository.PruneNotifications(ctx, tx, 90*24*time.Hour) },
			"device_tokens": func() (int64, error) { return repository.PruneDeviceTokens(ctx, tx, 60*24*time.Hour) },
			"outbox":        func() (int64, error) { return repository.PruneOutbox(ctx, tx, 7*24*time.Hour) },
			"dead_messages": func() (int64, error) { return repository.PruneDeadMessages(ctx, tx, 30*24*time.Hour) },
			"idempotency":   func() (int64, error) { return repository.PruneIdempotency(ctx, tx, 7*24*time.Hour) },
			"snapshots":     func() (int64, error) { return repository.PruneSnapshots(ctx, tx) },
			// A withdrawn or declined order's measurement copy goes 30 days after it closes.
			"order_snapshots": func() (int64, error) { return repository.PruneWithdrawnSnapshots(ctx, tx, 30*24*time.Hour) },
			// Provider events keep only the money fields (repository.ProviderEventFields).
			"provider_events": func() (int64, error) { return repository.ScrubProviderEvents(ctx, tx) },
			"tickets": func() (int64, error) {
				tag, err := tx.Exec(ctx, `DELETE FROM upload_ticket WHERE expires_at < now() - interval '1 day'`)
				return tag.RowsAffected(), err
			},
		} {
			n, err := prune()
			if err != nil {
				return fmt.Errorf("%s: %w", name, err)
			}
			counts[name] = n
		}
		return nil
	})
	if err != nil {
		return err
	}
	// Accounts in deletion_pending past their grace, with nothing in flight
	// and Apple already told, are purged or anonymised (flows/auth.md §4).
	purged, purgeErr := s.purgeDueAccounts(ctx, counts, started)
	keys = append(keys, purged...)
	storeErr := s.sweepStore(ctx, keys, counts)
	if appleHeld > 0 {
		return errors.Join(purgeErr, storeErr, fmt.Errorf("retention sweep partial: %d accounts wait on Apple revocation", appleHeld))
	}
	if connectHeld > 0 {
		return errors.Join(purgeErr, storeErr, fmt.Errorf("retention sweep partial: %d accounts wait on their Stripe account closing", connectHeld))
	}
	return errors.Join(purgeErr, storeErr)
}

// settledDeletion matches accounts whose deletion is due: flagged longer ago
// than the grace and with no order or payout in flight. A report about the
// account never holds it back (purgeAccount).
var settledDeletion = `a.deletion_state = 'deletion_pending'
	AND a.deletion_requested_at <= now() - make_interval(secs => ` + fmt.Sprint(int64(service.DeletionGrace/time.Second)) + `)
	AND NOT EXISTS (SELECT 1 FROM request r
		WHERE (r.customer_account_id = a.id OR r.designer_account_id = a.id)
			AND r.status NOT IN ('delivered', 'refunded', 'declined', 'cancelled'))
	AND NOT EXISTS (SELECT 1 FROM payout p JOIN designer_profile d ON d.id = p.designer_id
		WHERE d.account_id = a.id AND p.state = 'pending')`

// revokeAppleBeforePurge ends the Apple authorization of every account due for
// purge that signed in with Apple, one at a time and outside the purge
// transaction. An account Apple could not be told about keeps its token and
// stays pending; the count of those is returned so the sweep reports partial.
func (s *Sweeper) revokeAppleBeforePurge(ctx context.Context, counts map[string]int64) (int64, error) {
	type due struct {
		id     string
		sealed []byte
	}
	var list []due
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		rows, err := tx.Query(ctx, `SELECT a.id, a.apple_refresh_ciphertext FROM account a
			WHERE `+settledDeletion+` AND a.apple_refresh_ciphertext IS NOT NULL`)
		if err != nil {
			return err
		}
		list, err = pgx.CollectRows(rows, func(r pgx.CollectableRow) (due, error) {
			var d due
			err := r.Scan(&d.id, &d.sealed)
			return d, err
		})
		return err
	})
	if err != nil {
		return 0, err
	}
	var revoked, held int64
	for _, d := range list {
		if err := s.Services.RevokeAppleOnPurge(ctx, d.id, d.sealed); err != nil {
			slog.ErrorContext(ctx, "apple revoke before purge failed", "step", "sweep", "account", d.id, "error", err)
			held++
			continue
		}
		revoked++
	}
	counts["apple_revoked"] = revoked
	counts["apple_held"] = held
	return held, nil
}

// closeConnectBeforePurge ends the Stripe Connect account of every designer
// due for purge, one at a time and outside the purge transaction: deleted when
// empty, rejected when Stripe will not delete it, let go when it holds funds
// (service.CloseConnectAccount). An account Stripe could not be told about
// keeps its reference and stays pending; the count of those is returned so the
// sweep reports partial.
func (s *Sweeper) closeConnectBeforePurge(ctx context.Context, counts map[string]int64) (int64, error) {
	var accounts []string
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		var err error
		accounts, err = idList(ctx, tx, `SELECT d.stripe_account_id FROM account a JOIN designer_profile d ON d.account_id = a.id
			WHERE `+settledDeletion+` AND d.stripe_account_id IS NOT NULL ORDER BY a.id`)
		return err
	})
	if err != nil {
		return 0, err
	}
	var held int64
	for _, id := range accounts {
		outcome, err := s.Services.CloseConnectAccount(ctx, id)
		if err != nil {
			slog.ErrorContext(ctx, "stripe account close before purge failed", "step", "sweep", "error", err)
			held++
			continue
		}
		counts["connect_"+outcome]++
	}
	counts["connect_held"] = held
	return held, nil
}

// sweepStore removes the objects of the rows the retention pass deleted, then
// claim-check payloads and leftover tmp/ objects older than a day (the bucket
// lifecycle does this in cloud; compose has no lifecycle rule) and unreferenced
// saved objects. A sweep that could not remove or list everything is partial:
// it logs the counts, never an object key, and returns an error so the job
// fails and the scheduler sees it.
func (s *Sweeper) sweepStore(ctx context.Context, keys []string, counts map[string]int64) error {
	now := s.Now()
	var total objectTally
	failures := s.sweepObjects(ctx, keys, now, counts, &total)
	failures += s.sweepOrphans(ctx, now, counts, &total)
	total.report(now, counts)
	if failures > 0 {
		slog.Warn("retention swept partially", "step", "sweep", "counts", counts, "failures", failures)
		return fmt.Errorf("retention sweep partial: %d object steps failed", failures)
	}
	slog.Info("retention swept", "step", "sweep", "counts", counts)
	return nil
}

// objectGrace is how old a claim-check, tmp/ or unreferenced saved object must
// be before the sweep removes it.
const objectGrace = 24 * time.Hour

// reviewGrace is how old a review/ object must be before the sweep removes it
// whatever its row says: the longest an appeal may be held, with a day to spare.
const reviewGrace = 15 * 24 * time.Hour

// objectTally counts one pass of object deletions. A deletion counts as
// deleted only once the store accepted it, as absent when the object was
// already gone, and as failed otherwise; oldest is the creation time of the
// oldest failed object whose creation time is known.
type objectTally struct {
	attempted, deleted, absent, failed int64
	oldest                             time.Time
}

// delete removes key; created is the object's listed creation time, zero when
// the sweep reached it through a row and never listed it.
func (t *objectTally) delete(ctx context.Context, store storage.Store, key string, created time.Time) {
	t.attempted++
	switch err := store.Delete(ctx, key); {
	case err == nil:
		t.deleted++
	case errors.Is(err, storage.ErrMissing):
		t.absent++
	default:
		t.failed++
		if !created.IsZero() && (t.oldest.IsZero() || created.Before(t.oldest)) {
			t.oldest = created
		}
	}
}

func (t *objectTally) merge(o objectTally) {
	t.attempted += o.attempted
	t.deleted += o.deleted
	t.absent += o.absent
	t.failed += o.failed
	if !o.oldest.IsZero() && (t.oldest.IsZero() || o.oldest.Before(t.oldest)) {
		t.oldest = o.oldest
	}
}

// report writes the totals into counts; the outstanding age is 0 while no
// listed object is waiting on a failed deletion.
func (t objectTally) report(now time.Time, counts map[string]int64) {
	counts["objects_attempted"] = t.attempted
	counts["objects_absent"] = t.absent
	counts["objects_failed"] = t.failed
	var age int64
	if !t.oldest.IsZero() {
		age = int64(now.Sub(t.oldest).Seconds())
	}
	counts["oldest_outstanding_age_s"] = age
}

// sweepObjects deletes the objects whose rows the retention pass removed, then
// claim-check and tmp/ objects older than objectGrace. It records the deleted
// counts in counts, adds every attempt to total and returns how many deletions
// and listings failed; a failed deletion is retried by the next run (listed
// objects) or by the orphan pass (objects whose row is already gone).
func (s *Sweeper) sweepObjects(ctx context.Context, keys []string, now time.Time, counts map[string]int64, total *objectTally) (failures int64) {
	var rowObjects, expired objectTally
	for _, k := range keys {
		rowObjects.delete(ctx, s.Store, k, time.Time{})
	}
	var listFailed int64
	for _, prefix := range []string{storage.ComputePrefix(s.Store), storage.TmpPrefix(s.Store), storage.ReviewPrefix(s.Store)} {
		cutoff := now.Add(-objectGrace)
		if prefix == storage.ReviewPrefix(s.Store) {
			cutoff = now.Add(-reviewGrace)
		}
		objects, err := s.Store.List(ctx, prefix)
		if err != nil {
			listFailed++
			slog.Warn("listing for cleanup failed", "prefix", strings.TrimPrefix(prefix, s.Store.Prefix()), "error", err)
			continue
		}
		for _, o := range objects {
			if o.Created.Before(cutoff) {
				expired.delete(ctx, s.Store, o.Key, o.Created)
			}
		}
	}
	counts["row_objects"] = rowObjects.deleted
	counts["objects"] = expired.deleted
	counts["listings_failed"] = listFailed
	total.merge(rowObjects)
	total.merge(expired)
	return rowObjects.failed + expired.failed + listFailed
}

// heldKeys returns those of keys that a row still points at.
func (s *Sweeper) heldKeys(ctx context.Context, keys []string) (held map[string]bool, err error) {
	if s.HeldKeys != nil {
		return s.HeldKeys(ctx, keys)
	}
	err = s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		held, err = repository.ReferencedKeys(ctx, tx, keys)
		return err
	})
	return held, err
}

// sweepOrphans deletes saved capture images and attachments older than
// objectGrace that no row points at: copies a save or a message left when its
// second transaction failed or the session was deleted meanwhile, and objects
// whose first deletion failed after their row went. Post images are not swept
// here: orders and notifications keep their own pointers to them. It records
// the deleted count in counts, adds every attempt to total and returns how
// many deletions, listings and reference checks failed.
func (s *Sweeper) sweepOrphans(ctx context.Context, now time.Time, counts map[string]int64, total *objectTally) int64 {
	var orphans objectTally
	checksFailed := s.deleteOrphans(ctx, now, &orphans)
	counts["orphans"] = orphans.deleted
	counts["orphan_checks_failed"] = checksFailed
	total.merge(orphans)
	return orphans.failed + checksFailed
}

// deleteOrphans runs the deletions into orphans and returns how many listings
// and reference checks failed.
func (s *Sweeper) deleteOrphans(ctx context.Context, now time.Time, orphans *objectTally) (checksFailed int64) {
	cutoff := now.Add(-objectGrace)
	for _, prefix := range []string{storage.CapturesPrefix(s.Store), storage.AttachmentsPrefix(s.Store)} {
		objects, err := s.Store.List(ctx, prefix)
		if err != nil {
			checksFailed++
			slog.Warn("listing for orphan sweep failed", "prefix", strings.TrimPrefix(prefix, s.Store.Prefix()), "error", err)
			continue
		}
		var old []storage.Object
		for _, o := range objects {
			if o.Created.Before(cutoff) {
				old = append(old, o)
			}
		}
		for len(old) > 0 {
			chunk := old[:min(len(old), 500)]
			old = old[len(chunk):]
			// A ladder copy (<stem>.w640.webp) has no row of its own: it is held
			// while its master is, and goes with the master's deletion.
			keys := make([]string, len(chunk))
			for i, o := range chunk {
				keys[i] = o.Key
				if master, ok := storage.MasterOf(o.Key); ok {
					keys[i] = master
				}
			}
			held, err := s.heldKeys(ctx, keys)
			if err != nil {
				slog.Warn("orphan check failed; next run retries", "error", err)
				return checksFailed + 1
			}
			for i, o := range chunk {
				if !held[keys[i]] {
					orphans.delete(ctx, s.Store, o.Key, o.Created)
				}
			}
		}
	}
	return checksFailed
}

// reconcileMargin widens the window on both sides: Paystack dates an item
// by its own clock and the ledger by when the outcome arrived, so an item
// near the window's edge sits on either side of it.
const reconcileMargin = 15 * time.Minute

// Reconcile runs hourly: it hands commerce the hour ending one margin ago,
// and every movement in that hour widened by the margin, to compare with
// Paystack by reference (§6.4).
func (s *Sweeper) Reconcile(ctx context.Context) error {
	from, to, lookupFrom, lookupTo := reconcileWindow(s.Now())
	return s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		movements, err := repository.Movements(ctx, tx, lookupFrom, lookupTo)
		if err != nil {
			return err
		}
		if movements == nil {
			movements = []repository.Movement{}
		}
		return repository.Enqueue(ctx, tx, kafka.EventLedgerReconcile, "reconcile", map[string]any{
			"window":    map[string]string{"from": from.Format(time.RFC3339), "to": to.Format(time.RFC3339)},
			"lookup":    map[string]string{"from": lookupFrom.Format(time.RFC3339), "to": lookupTo.Format(time.RFC3339)},
			"movements": movements,
		})
	})
}

// reconcileWindow is the hour to reconcile and the wider lookup around it,
// which never reaches past now.
func reconcileWindow(now time.Time) (from, to, lookupFrom, lookupTo time.Time) {
	to = now.UTC().Truncate(time.Hour).Add(-reconcileMargin)
	from = to.Add(-time.Hour)
	return from, to, from.Add(-reconcileMargin), to.Add(reconcileMargin)
}

// settledAfter runs a job, then the settle, so the live provider's answers (a channel ready, an encoder
// connected) waiting on the results lane are applied within the minute. The job's own error is the result.
func (s *Sweeper) settledAfter(job func(context.Context) error) func(context.Context) error {
	return func(ctx context.Context) error {
		err := job(ctx)
		s.settle(ctx)
		return err
	}
}

// settle runs the settle the server gave the sweeper, if any. Rows the
// other jobs queue are published by the next captures run, within a minute.
func (s *Sweeper) settle(ctx context.Context) {
	if s.Settle != nil {
		s.Settle(ctx)
	}
}

func idList(ctx context.Context, tx pgx.Tx, sql string, args ...any) ([]string, error) {
	rows, err := tx.Query(ctx, sql, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []string
	for rows.Next() {
		var s string
		if err := rows.Scan(&s); err != nil {
			return nil, err
		}
		out = append(out, s)
	}
	return out, rows.Err()
}
