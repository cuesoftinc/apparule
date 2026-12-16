package repository

import (
	"context"
	"encoding/json"
	"sort"
	"sync/atomic"
	"time"

	"github.com/jackc/pgx/v5"
)

type queuedKey struct{}

// Queued counts the outbox rows one request queued; the server publishes
// them before it answers (S-14).
type Queued struct{ n atomic.Int64 }

func (q *Queued) Any() bool { return q.n.Load() > 0 }

// WithQueued returns a context whose Enqueue calls count on the Queued.
func WithQueued(ctx context.Context) (context.Context, *Queued) {
	q := &Queued{}
	return context.WithValue(ctx, queuedKey{}, q), q
}

// NoteQueued counts one queued row against ctx's Queued, if it has one.
func NoteQueued(ctx context.Context) {
	if q, ok := ctx.Value(queuedKey{}).(*Queued); ok {
		q.n.Add(1)
	}
}

// Enqueue writes an event in the caller's transaction (§6.6): it is sent
// if and only if the business write commits. The row gets a new request_id.
func Enqueue(ctx context.Context, tx pgx.Tx, event, key string, data any) error {
	return EnqueueRequest(ctx, tx, event, key, "", data)
}

// EnqueueRequest is Enqueue with the request_id a re-send must keep; empty
// means a new one.
func EnqueueRequest(ctx context.Context, tx pgx.Tx, event, key, requestID string, data any) error {
	NoteQueued(ctx)
	_, err := tx.Exec(ctx, enqueueSQL, event, key, mustJSON(data), requestID)
	return err
}

const enqueueSQL = `INSERT INTO outbox (event, message_key, payload, request_id)
		VALUES ($1, $2, $3, coalesce(nullif($4, ''), gen_random_uuid()::text))`

// EnqueueBulkRequest is EnqueueRequest for a request that is part of a bulk job (a backfill or a redraw of many posts): the publisher sends
// it after every other row and holds all but BulkGarmentInFlight of them back, so it never waits a shopper's own request behind it.
func EnqueueBulkRequest(ctx context.Context, tx pgx.Tx, event, key, requestID string, data any) error {
	NoteQueued(ctx)
	_, err := tx.Exec(ctx, `INSERT INTO outbox (event, message_key, payload, request_id, bulk)
		VALUES ($1, $2, $3, coalesce(nullif($4, ''), gen_random_uuid()::text), true)`, event, key, mustJSON(data), requestID)
	return err
}

// BulkGarmentInFlight is how many bulk garment requests may be out with the try on worker at once. The worker runs two drapes at a time, so one
// bulk garment leaves the other slot free for a listing a shopper just made; a bulk request counts until its garment is no longer queued or processing.
const BulkGarmentInFlight = 1

// bulkInFlightWindow ends a bulk request's claim on its slot: a request no answer came for in this long (a lost one) stops holding the next one back.
const bulkInFlightWindow = 3 * time.Hour

const garmentRequestedEvent = "apparule.tryon.garment_requested"

// QueueEnqueue is EnqueueRequest as a statement of a batch, so the row travels with the statements around it.
func QueueEnqueue(ctx context.Context, b *pgx.Batch, event, key string, data any) {
	queueEnqueue(ctx, b, event, key, "", data)
}

func queueEnqueue(ctx context.Context, b *pgx.Batch, event, key, requestID string, data any) {
	NoteQueued(ctx)
	b.Queue(enqueueSQL, event, key, mustJSON(data), requestID)
}

type OutboxRow struct {
	ID        int64
	Event     string
	Key       string
	RequestID string
	Payload   json.RawMessage
	Bulk      bool
}

// LeaseOutbox takes up to limit unsent rows whose lease is free or lapsed and
// leases them to owner for `lease`; concurrent publishers skip each other's
// rows (SKIP LOCKED) and the statement holds no lock after it returns.
func LeaseOutbox(ctx context.Context, tx pgx.Tx, limit int, lease time.Duration, owner string) ([]OutboxRow, error) {
	rows, err := tx.Query(ctx, leaseOutboxSQL, limit, lease.Seconds(), owner, BulkGarmentInFlight, garmentRequestedEvent, bulkInFlightWindow.Seconds())
	if err != nil {
		return nil, err
	}
	return leased(rows)
}

// Rows of a bulk job come last, and only as many as free the slots: a garment request of a post's backfill or redraw is leased only while fewer
// than $4 of them are out with the worker (published and still queued or processing), so a new listing's request is never behind a backlog.
const leaseOutboxSQL = `WITH open AS (
			SELECT id, bulk FROM outbox WHERE published_at IS NULL AND dead_at IS NULL AND (lease_until IS NULL OR lease_until < now())),
		out AS (
			SELECT count(*)::int AS n FROM outbox o JOIN post_garment3d g ON g.job_id = o.message_key
			WHERE o.bulk AND o.event = $5 AND g.status IN ('queued', 'processing') AND o.dead_at IS NULL
				AND (o.lease_until > now() OR o.published_at > now() - make_interval(secs => $6))),
		bulk AS (
			SELECT id FROM (SELECT id, row_number() OVER (ORDER BY id) AS rn FROM open WHERE bulk) b
			WHERE rn <= greatest(0, $4 - (SELECT n FROM out)))
		UPDATE outbox SET lease_until = now() + make_interval(secs => $2), lease_owner = $3
		WHERE id IN (SELECT id FROM outbox WHERE id IN (SELECT id FROM open WHERE NOT bulk UNION ALL SELECT id FROM bulk)
			ORDER BY bulk, id LIMIT $1 FOR UPDATE SKIP LOCKED)
		RETURNING id, event, message_key, request_id, payload, bulk`

func leased(rows pgx.Rows) ([]OutboxRow, error) {
	out, err := collect(rows, func(r pgx.Row) (*OutboxRow, error) {
		var o OutboxRow
		return &o, r.Scan(&o.ID, &o.Event, &o.Key, &o.RequestID, &o.Payload, &o.Bulk)
	})
	sort.Slice(out, func(i, j int) bool {
		return !out[i].Bulk && out[j].Bulk || out[i].Bulk == out[j].Bulk && out[i].ID < out[j].ID
	})
	return out, err
}

// LeaseOutboxOnce is LeaseOutbox as its own system transaction in one round trip instead of three.
func (db *DB) LeaseOutboxOnce(ctx context.Context, limit int, lease time.Duration, owner string) (out []OutboxRow, err error) {
	err = db.AsSystemPipelined(ctx, func(b *pgx.Batch) {
		b.Queue(leaseOutboxSQL, limit, lease.Seconds(), owner, BulkGarmentInFlight, garmentRequestedEvent, bulkInFlightWindow.Seconds())
	},
		func(br pgx.BatchResults) error {
			rows, err := br.Query()
			if err != nil {
				return err
			}
			out, err = leased(rows)
			return err
		})
	return out, err
}

// ReleaseOutbox frees owner's lease on rows that were not sent, so the next
// pass retries them in order. Rows another pass has leased since are left alone.
func ReleaseOutbox(ctx context.Context, tx pgx.Tx, ids []int64, owner string) error {
	_, err := tx.Exec(ctx, releaseOutboxSQL, ids, owner)
	return err
}

const releaseOutboxSQL = `UPDATE outbox SET lease_until = NULL, lease_owner = NULL
		WHERE id = ANY($1) AND published_at IS NULL AND lease_owner = $2`

// ReleaseOutboxOnce is ReleaseOutbox as its own system transaction in one round trip instead of three.
func (db *DB) ReleaseOutboxOnce(ctx context.Context, ids []int64, owner string) error {
	return db.AsSystemPipelined(ctx, func(b *pgx.Batch) { b.Queue(releaseOutboxSQL, ids, owner) },
		func(br pgx.BatchResults) error { _, err := br.Exec(); return err })
}

// ParkOutboxRow takes a row that can never be sent out of the queue and keeps
// its event, key and cause, so it blocks nothing and is not lost; the payload
// is scrubbed, so a parked row holds nothing a deleted account owned. A row
// another pass has leased since is left alone.
func ParkOutboxRow(ctx context.Context, tx pgx.Tx, id int64, cause, owner string) error {
	_, err := tx.Exec(ctx, `UPDATE outbox SET dead_at = now(), dead_cause = left($3, 300), payload = '{}'::jsonb, lease_until = NULL, lease_owner = NULL
		WHERE id = $1 AND published_at IS NULL AND lease_owner = $2`, id, owner, cause)
	return err
}

// MarkPublished marks owner's rows sent; a row another pass leased after
// owner's lease lapsed is left to that pass. With awaitSettle the rows stay
// unsettled until a settle of their consumer is confirmed (MarkSettled);
// without it (consumers that run all the time) they are settled at once.
func MarkPublished(ctx context.Context, tx pgx.Tx, ids []int64, owner string, awaitSettle bool) error {
	_, err := tx.Exec(ctx, markPublishedSQL, ids, owner, awaitSettle)
	return err
}

const markPublishedSQL = `UPDATE outbox SET published_at = now(), lease_until = NULL, lease_owner = NULL,
			settled_at = CASE WHEN $3 THEN NULL ELSE now() END
		WHERE id = ANY($1) AND lease_owner = $2`

// MarkPublishedOnce is MarkPublished as its own system transaction in one round trip instead of three.
func (db *DB) MarkPublishedOnce(ctx context.Context, ids []int64, owner string, awaitSettle bool) error {
	return db.AsSystemPipelined(ctx, func(b *pgx.Batch) { b.Queue(markPublishedSQL, ids, owner, awaitSettle) },
		func(br pgx.BatchResults) error { _, err := br.Exec(); return err })
}

// Unsettled is a published row whose consumer has not yet confirmed a settle.
type Unsettled struct {
	ID    int64
	Event string
	Age   time.Duration
}

// UnsettledRows lists up to limit published rows no confirmed settle has
// covered yet, at least minAge after they were published, oldest first.
func UnsettledRows(ctx context.Context, tx pgx.Tx, minAge time.Duration, limit int) ([]Unsettled, error) {
	rows, err := tx.Query(ctx, unsettledSQL, minAge.Seconds(), limit)
	if err != nil {
		return nil, err
	}
	return scanUnsettled(rows)
}

const unsettledSQL = `SELECT id, event, extract(epoch FROM now() - published_at)::float8
		FROM outbox WHERE published_at IS NOT NULL AND settled_at IS NULL
			AND published_at <= now() - make_interval(secs => $1)
		ORDER BY id LIMIT $2`

func scanUnsettled(rows pgx.Rows) ([]Unsettled, error) {
	return collect(rows, func(r pgx.Row) (*Unsettled, error) {
		var u Unsettled
		var secs float64
		if err := r.Scan(&u.ID, &u.Event, &secs); err != nil {
			return nil, err
		}
		u.Age = time.Duration(secs * float64(time.Second))
		return &u, nil
	})
}

// UnsettledRowsOnce is UnsettledRows as its own system transaction in one round trip instead of three.
func (db *DB) UnsettledRowsOnce(ctx context.Context, minAge time.Duration, limit int) (out []Unsettled, err error) {
	err = db.AsSystemPipelined(ctx, func(b *pgx.Batch) { b.Queue(unsettledSQL, minAge.Seconds(), limit) },
		func(br pgx.BatchResults) error {
			rows, err := br.Query()
			if err != nil {
				return err
			}
			out, err = scanUnsettled(rows)
			return err
		})
	return out, err
}

// MarkSettled records that a settle answered after these rows were published.
func MarkSettled(ctx context.Context, tx pgx.Tx, ids []int64) error {
	_, err := tx.Exec(ctx, markSettledSQL, ids)
	return err
}

const markSettledSQL = `UPDATE outbox SET settled_at = now() WHERE id = ANY($1) AND settled_at IS NULL`

// MarkSettledOnce is MarkSettled as its own system transaction in one round trip instead of three.
func (db *DB) MarkSettledOnce(ctx context.Context, ids []int64) error {
	return db.AsSystemPipelined(ctx, func(b *pgx.Batch) { b.Queue(markSettledSQL, ids) },
		func(br pgx.BatchResults) error { _, err := br.Exec(); return err })
}

// PruneOutbox deletes rows published longer ago than olderThan and parked rows
// older than 30 days.
func PruneOutbox(ctx context.Context, tx pgx.Tx, olderThan time.Duration) (int64, error) {
	tag, err := tx.Exec(ctx, `DELETE FROM outbox WHERE published_at < now() - make_interval(secs => $1)
		OR dead_at < now() - interval '30 days'`, olderThan.Seconds())
	return tag.RowsAffected(), err
}

// ClaimResult reports whether this is the first result for requestID
// (shared-messaging.md rule 9); it is claimed in the caller's transaction.
func ClaimResult(ctx context.Context, tx pgx.Tx, requestID, event string) (bool, error) {
	tag, err := tx.Exec(ctx, `INSERT INTO result_claim (request_id, event) VALUES ($1, $2) ON CONFLICT DO NOTHING`, requestID, event)
	return tag.RowsAffected() > 0, err
}

// ── Idempotency (api.md §4) ─────────────────────────────────────────────

type Replay struct {
	PayloadHash string
	Status      int
	Response    json.RawMessage
}

// FindIdempotent returns the stored response for a key, or nil.
func FindIdempotent(ctx context.Context, tx pgx.Tx, accountID, scope, key string) (*Replay, error) {
	var r Replay
	err := tx.QueryRow(ctx, `SELECT payload_hash, status, response FROM idempotency_key
		WHERE account_id = $1 AND scope = $2 AND key = $3`, accountID, scope, key).Scan(&r.PayloadHash, &r.Status, &r.Response)
	if err == pgx.ErrNoRows {
		return nil, nil
	}
	return &r, err
}

func SaveIdempotent(ctx context.Context, tx pgx.Tx, accountID, scope, key, hash string, status int, response any) error {
	_, err := tx.Exec(ctx, `INSERT INTO idempotency_key (account_id, scope, key, payload_hash, status, response)
		VALUES ($1, $2, $3, $4, $5, $6)`, accountID, scope, key, hash, status, mustJSON(response))
	return translate(err)
}

func PruneIdempotency(ctx context.Context, tx pgx.Tx, olderThan time.Duration) (int64, error) {
	tag, err := tx.Exec(ctx, `DELETE FROM idempotency_key WHERE created_at < now() - make_interval(secs => $1)`, olderThan.Seconds())
	return tag.RowsAffected(), err
}

// DeadMessage identifies a message a consumer gave up on. Envelope is the
// message's envelope (ids and a pointer to the payload, never the payload),
// kept only when it is valid JSON; the cause is cut to 300 characters.
type DeadMessage struct {
	Topic, Event, RequestID string
	Envelope                []byte
	Cause                   string
	Attempts                int
}

// SaveDeadMessage keeps what identifies a message its consumer gave up on.
func SaveDeadMessage(ctx context.Context, tx pgx.Tx, m DeadMessage) error {
	var envelope any
	if len(m.Envelope) > 0 && len(m.Envelope) <= 4096 && json.Valid(m.Envelope) {
		envelope = []byte(m.Envelope)
	}
	_, err := tx.Exec(ctx, `INSERT INTO dead_message (topic, event, request_id, envelope, cause, attempts)
		VALUES ($1, $2, $3, $4, left($5, 300), $6)`, m.Topic, m.Event, m.RequestID, envelope, m.Cause, m.Attempts)
	return err
}

func PruneDeadMessages(ctx context.Context, tx pgx.Tx, olderThan time.Duration) (int64, error) {
	tag, err := tx.Exec(ctx, `DELETE FROM dead_message WHERE created_at < now() - make_interval(secs => $1)`, olderThan.Seconds())
	return tag.RowsAffected(), err
}
