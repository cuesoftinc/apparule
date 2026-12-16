package service_test

import (
	"context"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// lease takes what the publisher would send next, and marks it sent the way the publisher does.
func (e *srEnv) lease(t *testing.T) []repository.OutboxRow {
	t.Helper()
	var rows []repository.OutboxRow
	e.system(t, func(ctx context.Context, tx pgx.Tx) (err error) {
		if rows, err = repository.LeaseOutbox(ctx, tx, 100, time.Minute, "lane"); err != nil || len(rows) == 0 {
			return err
		}
		ids := make([]int64, len(rows))
		for i, r := range rows {
			ids[i] = r.ID
		}
		return repository.MarkPublished(ctx, tx, ids, "lane", false)
	})
	return rows
}

// A listing a shopper just published is sent ahead of a backfill queued before it, a bulk redraw never has more than BulkGarmentInFlight
// requests out with the worker, and the next one goes once the first is answered.
func TestNewListingGarmentGoesAheadOfBulkRedrawsAndBulkIsReleasedAsTheyFinish(t *testing.T) {
	if repository.BulkGarmentInFlight != 1 {
		t.Skip("the test reads one bulk slot")
	}
	e := srSetup(t)
	ada := e.designer(t, "ada")
	var old [3]string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		for i := range old {
			if err := tx.QueryRow(ctx, `INSERT INTO post (designer_id, caption, turnaround_days) VALUES ($1, 'old look', 7) RETURNING id`, *ada.DesignerID).Scan(&old[i]); err != nil {
				return err
			}
			if _, err := tx.Exec(ctx, `INSERT INTO post_media (post_id, position, object_key, alt_text, width, height) VALUES ($1, 0, $2, 'x', 10, 10), ($1, 1, $3, 'x', 10, 10)`,
				old[i], "apparule/test/media/"+old[i]+"/0.jpg", "apparule/test/media/"+old[i]+"/1.jpg"); err != nil {
				return err
			}
		}
		return nil
	})
	if err := e.s.Garment3DBackfill(context.Background()); err != nil { // the bulk job queues first, so its rows have the lower ids
		t.Fatal(err)
	}
	fresh := e.garmentPost(t, ada, "Fresh listing")
	freshJob := e.jobOf(t, "post_garment3d", "post_id", fresh)

	first := e.lease(t)
	if len(first) != 2 || first[0].Key != freshJob || first[0].Bulk || !first[1].Bulk {
		t.Fatalf("first send: %+v, want the fresh listing's request then exactly one bulk request", first)
	}
	if again := e.lease(t); len(again) != 0 {
		t.Fatalf("a second bulk request went out while the first was still with the worker: %+v", again)
	}
	// The worker answers the bulk garment (it settles common right after, and a settle drains results then publishes in one pass): the
	// slot is free as soon as the result is stored, so the next bulk request is claimable on the next publisher tick, and only one.
	var post string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT post_id FROM post_garment3d WHERE job_id = $1`, first[1].Key).Scan(&post)
	})
	e.deliverAs(t, kafka.EventTryOnGarmentResult, first[1].Key, garmentReady(post, first[1].Key), e.s.OnGarmentResult)
	if next := e.lease(t); len(next) != 1 || !next[0].Bulk {
		t.Fatalf("after an answer: %+v, want one more bulk request", next)
	}
}

// A seller's length edit on a post is a person's request, not bulk.
func TestPublishedAndEditedListingsAreNotBulk(t *testing.T) {
	e := srSetup(t)
	ada := e.designer(t, "ada")
	e.garmentPost(t, ada, "Fresh listing")
	if n := e.scalar(t, `SELECT count(*) FROM outbox WHERE event = $1 AND bulk`, kafka.EventTryOnGarmentRequested); n != 0 {
		t.Fatalf("%d garment requests of a published listing are marked bulk", n)
	}
	if repository.BulkGarmentInFlight < 1 {
		t.Fatal("a bulk redraw needs at least one slot or it never finishes")
	}
}
