package service

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/capability"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/tryon"
)

// A first 3D try-on takes minutes (the body and the fit are made on demand), so the shopper may leave Try On while the
// fit is made. FitTryOn watches a fit still processing; the captures sweep asks the worker for the watched fits the
// app has stopped asking for, and tells the shopper when one is ready.
const (
	// TryOnWatchQuiet is how long since the fit was last asked for before the sweep asks: while the app is on Try On
	// it asks every few seconds, and the sweep leaves the watch alone.
	TryOnWatchQuiet = 2 * time.Minute
	// TryOnWatchLife is how long a fit is watched, and how long a done watch is kept (so a late ask for the same fit is
	// not watched again): a fit not made in an hour is not coming.
	TryOnWatchLife = time.Hour
	// TryOnWatchWait is how long one sweep ask waits for the worker before taking processing: nobody waits on the
	// answer, and a fit still being made is asked for again next pass.
	TryOnWatchWait = 2 * time.Second
	// tryOnWatchBatch and tryOnWatchBudget bound one pass, inside the captures job's minute.
	tryOnWatchBatch  = 10
	tryOnWatchBudget = 20 * time.Second
)

// KindTryOnReady is the notification a shopper gets when a watched fit is ready; its payload is the post, and it opens
// Try On for that post.
const KindTryOnReady = "try_on_ready"

// TryOnWatchCounts is what one FinishTryOnWatches pass did.
type TryOnWatchCounts struct {
	Asked, Notified, Ended, Expired int64
}

// FinishTryOnWatches asks the worker for the watched fits nobody has asked for in TryOnWatchQuiet, stores each one
// that is ready and notifies its shopper once. A fit that can no longer be made (the post hidden, the garment or the
// measurements gone, the account on its way out) ends its watch quietly; a busy worker is asked again next pass. Each
// ask waits TryOnWatchWait at most, and the pass stops before an ask could outrun its budget (or ctx's deadline);
// the watches it claimed but did not ask for wait one quiet spell.
func (s *Services) FinishTryOnWatches(ctx context.Context) (TryOnWatchCounts, error) {
	var out TryOnWatchCounts
	if s.TryOnFitter == nil || s.require(capability.TryOn3D) != nil {
		return out, nil
	}
	now := s.now()
	var due []repository.TryOnWatch
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		out.Expired, due, err = repository.ClaimTryOnWatches(ctx, tx, now.Add(-TryOnWatchLife), now.Add(-TryOnWatchQuiet), tryOnWatchBatch)
		return err
	}); err != nil {
		return out, err
	}
	end := time.Now().Add(tryOnWatchBudget)
	if d, ok := ctx.Deadline(); ok && d.Before(end) {
		end = d
	}
	ctx = tryon.WithWait(ctx, TryOnWatchWait)
	for _, w := range due {
		// An ask takes up to one wait plus its database reads and writes: leave room for both.
		if ctx.Err() != nil || time.Until(end) < 2*TryOnWatchWait {
			break
		}
		out.Asked++
		ready, gone, err := s.finishTryOnWatch(ctx, w)
		switch {
		case err != nil:
			slog.WarnContext(ctx, "try on watch not finished; the next pass asks again", "step", "sweep", "post", w.PostID, "error", err)
		case ready:
			out.Notified++
		case gone:
			out.Ended++
		}
	}
	return out, nil
}

// finishTryOnWatch asks for one watched fit: ready when it was ready and the shopper notified, gone when the watch
// ended without a notice.
func (s *Services) finishTryOnWatch(ctx context.Context, w repository.TryOnWatch) (ready, gone bool, err error) {
	end := func() (bool, bool, error) {
		return false, true, s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
			return repository.EndTryOnWatch(ctx, tx, w.AccountID, w.PostID)
		})
	}
	var p *Principal
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		p, err = repository.LoadPrincipal(ctx, tx, w.AccountID)
		return err
	}); err != nil {
		if errors.Is(err, repository.ErrNotFound) {
			return end()
		}
		return false, false, err
	}
	if p.DeletionPending || p.Suspended {
		return end()
	}
	key, _, err := s.fitFor(ctx, p, w.PostID, w.MeasuresHash)
	if err != nil {
		var e *Error
		if errors.Is(err, repository.ErrNotFound) || (errors.As(err, &e) && (e.Status < http.StatusInternalServerError || e.Code == "tryon_fit_refused")) {
			return end()
		}
		return false, false, err
	}
	if key == "" {
		return false, false, nil
	}
	// The claim set polled_at, so a fit still being made waits a quiet spell. Only the pass (or app ask) that marks
	// the watch done tells the shopper; the row stays as done until it expires.
	err = s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		done, err := repository.DoneTryOnWatch(ctx, tx, w.AccountID, w.PostID)
		if err != nil || !done {
			return err
		}
		ready = true
		return notify(ctx, tx, note{To: w.AccountID, Kind: KindTryOnReady, PayloadRef: w.PostID, RefKind: "post", Msg: say("n.try_on_ready")})
	})
	return ready, false, err
}
