package wake

import (
	"context"
	"log/slog"
	"slices"
	"strings"
	"sync"
	"time"
)

const (
	// RecheckAfter is how old a published row must be before a pass settles its target again: longer than one
	// settle pass, so the rows a pass has just dispatched are left to the answer it is waiting for.
	RecheckAfter = 45 * time.Second
	// UnhandledAfter is how long a published row may stay unconfirmed before it is reported as a warning.
	UnhandledAfter = 10 * time.Minute
	recordTimeout  = 5 * time.Second
)

// SendOnlyWait is how long a call waits when every event it settles for is send only: long enough to put the request on the wire.
var SendOnlyWait = 3 * time.Second

// Row is a published outbox row that no confirmed settle has covered.
type Row struct {
	ID    int64
	Event string
	Age   time.Duration
}

// Ledger is the durable record of what was published and not yet confirmed.
type Ledger interface {
	// Unsettled lists the rows at least minAge old that no confirmed settle has covered.
	Unsettled(ctx context.Context, minAge time.Duration) ([]Row, error)
	// Settled records that a settle answered after these rows were published.
	Settled(ctx context.Context, ids []int64) error
}

// Dispatcher wakes the target of what was published and confirms, from the
// ledger, that the target handled it. It keeps nothing in memory.
type Dispatcher struct {
	Waker  *Waker
	Ledger Ledger
	// BaseFor maps an event to the base URL of the service that consumes it; "" means nothing to wake.
	BaseFor func(event string) string
	// SendOnly marks the events whose work outlasts any answer worth waiting for (a body build): a call that settles only
	// those waits SendOnlyWait, and the target finishes the request and the next Recheck confirms it.
	SendOnly func(event string) bool
}

// Wake settles the targets of events. A target that answers caught up has
// handled every row published before the call, which the ledger records; a
// target that was only dispatched to stays unconfirmed until Recheck.
func (d *Dispatcher) Wake(ctx context.Context, events []string) {
	bases := map[string][]string{}
	for _, event := range events {
		base := d.BaseFor(event)
		bases[base] = append(bases[base], event)
	}
	d.settle(ctx, bases, 0)
}

// Recheck settles again every target with published rows still unconfirmed
// after RecheckAfter, and warns about rows unconfirmed after UnhandledAfter
// that the settle did not clear.
func (d *Dispatcher) Recheck(ctx context.Context) {
	rows, err := d.Ledger.Unsettled(ctx, RecheckAfter)
	if err != nil {
		slog.WarnContext(ctx, "unconfirmed settles not read; the next pass retries", "step", "settle", "error", err)
		return
	}
	bases := map[string][]string{}
	for _, r := range rows {
		base := d.BaseFor(r.Event)
		if !slices.Contains(bases[base], r.Event) {
			bases[base] = append(bases[base], r.Event)
		}
	}
	if len(bases) == 0 {
		return
	}
	slog.InfoContext(ctx, "settling again what no settle has confirmed", "step", "settle", "targets", len(bases), "rows", len(rows))
	d.settle(ctx, bases, UnhandledAfter)
}

// settle calls every base in parallel and waits for all. warnAfter > 0 also
// reports the rows still unconfirmed at that age once the calls are done.
func (d *Dispatcher) settle(ctx context.Context, bases map[string][]string, warnAfter time.Duration) {
	var wg sync.WaitGroup
	for base, events := range bases {
		wg.Add(1)
		go func() {
			defer wg.Done()
			d.settleTarget(ctx, base, events, warnAfter)
		}()
	}
	wg.Wait()
}

func (d *Dispatcher) sendOnly(events []string) bool {
	return d.SendOnly != nil && len(events) > 0 && !slices.ContainsFunc(events, func(e string) bool { return !d.SendOnly(e) })
}

func (d *Dispatcher) settleTarget(ctx context.Context, base string, events []string, warnAfter time.Duration) {
	// The rows are read before the call: only rows published before it can be covered by its answer.
	before, err := d.Ledger.Unsettled(ctx, 0)
	if err != nil {
		slog.WarnContext(ctx, "unconfirmed settles not read; the next pass retries", "step", "settle", "error", err)
		before = nil
	}
	ids := d.idsFor(before, base)
	callCtx := ctx
	if d.sendOnly(events) {
		var cancel context.CancelFunc
		callCtx, cancel = context.WithTimeout(ctx, SendOnlyWait)
		defer cancel()
	}
	result, _ := d.Waker.Settle(callCtx, base, strings.Join(events, ","))
	if result.Outcome == Settled && result.CaughtUp {
		// The pass may have ended: the record is still written.
		rctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), recordTimeout)
		defer cancel()
		if err := d.Ledger.Settled(rctx, ids); err != nil {
			slog.WarnContext(ctx, "settle not recorded; the next pass settles again", "step", "settle", "target", host(base), "error", err)
		}
		return
	}
	if warnAfter > 0 {
		d.warnUnhandled(ctx, base, before, warnAfter)
	}
}

func (d *Dispatcher) idsFor(rows []Row, base string) []int64 {
	var ids []int64
	for _, r := range rows {
		if d.BaseFor(r.Event) == base {
			ids = append(ids, r.ID)
		}
	}
	return ids
}

func (d *Dispatcher) warnUnhandled(ctx context.Context, base string, rows []Row, after time.Duration) {
	var count int
	var oldest time.Duration
	var events []string
	for _, r := range rows {
		if d.BaseFor(r.Event) != base || r.Age < after {
			continue
		}
		count++
		oldest = max(oldest, r.Age)
		if !slices.Contains(events, r.Event) {
			events = append(events, r.Event)
		}
	}
	if count > 0 {
		slog.WarnContext(ctx, "published rows still unhandled", "step", "settle", "target", host(base),
			"rows", count, "oldest_s", int(oldest.Seconds()), "events", strings.Join(events, ","))
	}
}
