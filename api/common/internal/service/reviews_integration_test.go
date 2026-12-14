package service_test

import (
	"context"
	"encoding/json"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// Reviews (R48): a verified shopper rates a delivered order once, the
// designer replies once, the review shows on the designer and the look, a
// report can hide it, and erasing the shopper removes it.

type reviewRig struct {
	heldRig
	username string
	post     string
}

func deliveredOrder(t *testing.T, tag string) reviewRig {
	t.Helper()
	r := heldOrder(t, tag, "delivered")
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE payment SET state = 'released' WHERE request_id = $1`, r.id)
		return err
	})
	var username, post string
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT a.username, r.post_id::text FROM request r JOIN account a ON a.id = r.designer_account_id WHERE r.id = $1`, r.id).Scan(&username, &post)
	})
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE post SET playback_state = 'ready' WHERE id = $1`, post)
		return err
	})
	return reviewRig{heldRig: r, username: username, post: post}
}

func TestOnlyTheVerifiedShopperReviewsADeliveredOrderOnce(t *testing.T) {
	r := deliveredOrder(t, "rev1")
	ctx := context.Background()
	stranger := r.e.signIn(t, "uid-rev1-stranger", "rev1-stranger@example.com")
	for name, who := range map[string]*service.Principal{"a stranger": stranger, "the designer": r.designer} {
		if _, err := r.e.s.CreateReview(ctx, who, r.id, 5, "Lovely", nil); code(err) != "not_found" {
			t.Fatalf("%s must not review: %v", name, err)
		}
	}
	for _, bad := range []struct {
		rating int
		body   string
	}{{0, "x"}, {6, "x"}, {3, "  "}, {3, strings.Repeat("a", 1001)}} {
		if _, err := r.e.s.CreateReview(ctx, r.customer, r.id, bad.rating, bad.body, nil); code(err) != "validation_failed" {
			t.Fatalf("%+v: %v", bad, err)
		}
	}
	got, err := r.e.s.CreateReview(ctx, r.customer, r.id, 4, " The fit was perfect ", nil)
	if err != nil || got.Rating != 4 || got.Body != "The fit was perfect" || !got.Mine || got.CanReply {
		t.Fatalf("review: %v %+v", err, got)
	}
	if _, err := r.e.s.CreateReview(ctx, r.customer, r.id, 5, "Again", nil); code(err) != "already_reviewed" {
		t.Fatalf("once per order: %v", err)
	}
	order, err := r.e.s.Order(ctx, r.customer, r.id)
	if err != nil || !order.Reviewed || order.Review == nil || order.Review.ID != got.ID {
		t.Fatalf("the order carries its review: %v %+v", err, order)
	}
}

func TestAnOrderThatIsNotDeliveredOrWasRefundedTakesNoReview(t *testing.T) {
	ctx := context.Background()
	for status, want := range map[string]string{"shipped": "not_delivered", "disputed": "not_delivered", "refunded": "not_delivered"} {
		r := heldOrder(t, "rev2"+status, status)
		if _, err := r.e.s.CreateReview(ctx, r.customer, r.id, 5, "Great", nil); code(err) != want {
			t.Fatalf("%s: %v", status, err)
		}
	}
	r := heldOrder(t, "rev2nopay", "delivered")
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE payment SET state = 'refunded' WHERE request_id = $1`, r.id)
		return err
	})
	if _, err := r.e.s.CreateReview(ctx, r.customer, r.id, 5, "Great", nil); code(err) != "not_a_buyer" {
		t.Fatalf("a shopper whose money came back all is not a buyer: %v", err)
	}
	if _, err := r.e.s.StartReviewPhoto(ctx, r.customer, r.id, 0); code(err) != "not_a_buyer" {
		t.Fatalf("no upload either: %v", err)
	}
}

func TestTheDesignerRepliesOnceAndOnlyToTheirOwnReviews(t *testing.T) {
	r := deliveredOrder(t, "rev3")
	ctx := context.Background()
	rev, err := r.e.s.CreateReview(ctx, r.customer, r.id, 2, "Late", nil)
	if err != nil {
		t.Fatal(err)
	}
	other := r.e.signIn(t, "uid-rev3-other", "rev3-other@example.com")
	if _, err := enableAdultDesigner(r.e.s, ctx, other, "Another Designer", ""); err != nil {
		t.Fatal(err)
	}
	other = r.e.refresh(t, other)
	for name, who := range map[string]*service.Principal{"the shopper": r.customer, "another designer": other} {
		if _, err := r.e.s.ReplyToReview(ctx, who, rev.ID, "Thanks"); code(err) != "not_found" && code(err) != "forbidden" {
			t.Fatalf("%s must not reply: %v", name, err)
		}
	}
	if _, err := r.e.s.ReplyToReview(ctx, r.designer, rev.ID, "  "); code(err) != "validation_failed" {
		t.Fatalf("empty reply: %v", err)
	}
	got, err := r.e.s.ReplyToReview(ctx, r.designer, rev.ID, "Sorry for the wait")
	if err != nil || got.Reply == nil || got.Reply.Body != "Sorry for the wait" || got.CanReply {
		t.Fatalf("reply: %v %+v", err, got)
	}
	if _, err := r.e.s.ReplyToReview(ctx, r.designer, rev.ID, "Again"); code(err) != "already_replied" {
		t.Fatalf("one reply: %v", err)
	}
}

func TestReviewsShowOnTheProfileAndTheLookWithAverageAndCount(t *testing.T) {
	r := deliveredOrder(t, "rev4")
	ctx := context.Background()
	viewer := r.e.signIn(t, "uid-rev4-viewer", "rev4-viewer@example.com")
	empty, err := r.e.s.DesignerReviews(ctx, viewer, r.username, service.Paging{Limit: 20})
	if err != nil || empty.Summary.Count != 0 || len(empty.Items) != 0 {
		t.Fatalf("no reviews yet: %v %+v", err, empty)
	}
	if _, err := r.e.s.CreateReview(ctx, r.customer, r.id, 5, "Perfect", nil); err != nil {
		t.Fatal(err)
	}
	// A second delivered order on the same look, rated 2.
	second := insertPaymentOrder(t, r.e, r.customer, r.designer, "apr_rev4b", "released", "delivered")
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE request SET post_id = $2 WHERE id = $1`, second, r.post)
		return err
	})
	if _, err := r.e.s.CreateReview(ctx, r.customer, second, 2, "Slow", nil); err != nil {
		t.Fatal(err)
	}
	list, err := r.e.s.DesignerReviews(ctx, viewer, r.username, service.Paging{Limit: 20})
	if err != nil || list.Summary.Count != 2 || list.Summary.Average != 3.5 || list.Summary.Stars != [5]int{0, 1, 0, 0, 1} || len(list.Items) != 2 {
		t.Fatalf("profile reviews: %v %+v", err, list)
	}
	if list.Items[0].Mine || list.Items[0].CanReply {
		t.Fatalf("a viewer owns neither: %+v", list.Items[0])
	}
	if owner, _ := r.e.s.DesignerReviews(ctx, r.designer, r.username, service.Paging{Limit: 20}); !owner.Items[0].CanReply {
		t.Fatalf("the designer can reply: %+v", owner.Items[0])
	}
	look, err := r.e.s.PostReviews(ctx, viewer, r.post, service.Paging{Limit: 1})
	if err != nil || look.Summary.Count != 2 || len(look.Items) != 1 || look.NextCursor == nil {
		t.Fatalf("look reviews page: %v %+v", err, look)
	}
	if _, err := r.e.s.PostReviews(ctx, viewer, "00000000-0000-4000-8000-000000000000", service.Paging{Limit: 5}); code(err) != "not_found" {
		t.Fatalf("an unknown look: %v", err)
	}
	profile, err := r.e.s.Profile(ctx, viewer, r.username)
	if err != nil || profile.Designer == nil || profile.Designer.Rating == nil || profile.Designer.Rating.Count != 2 || profile.Designer.Rating.Average != 3.5 {
		t.Fatalf("the profile carries the rating: %v %+v", err, profile.Designer)
	}
}

func TestAReportedReviewGoesToModerationAndHidingItDropsTheRating(t *testing.T) {
	r := deliveredOrder(t, "rev5")
	ctx := context.Background()
	rev, err := r.e.s.CreateReview(ctx, r.customer, r.id, 1, "Terrible, avoid", nil)
	if err != nil {
		t.Fatal(err)
	}
	viewer := r.e.signIn(t, "uid-rev5-viewer", "rev5-viewer@example.com")
	if _, err := r.e.s.FileReport(ctx, r.customer, "review", rev.ID, "spam", nil); code(err) != "validation_failed" {
		t.Fatalf("a shopper cannot report their own review: %v", err)
	}
	report, err := r.e.s.FileReport(ctx, r.designer, "review", rev.ID, "harassment", nil)
	if err != nil || report.SubjectKind != "review" {
		t.Fatalf("designer report: %v %+v", err, report)
	}
	queue, err := r.e.s.ModerationQueueOf(ctx, r.staff, "review", service.Paging{Limit: 10})
	if err != nil || !strings.Contains(toJSON(queue), rev.ID) {
		t.Fatalf("the report reaches moderation: %v %s", err, toJSON(queue))
	}
	if _, err := r.e.s.ActOnReport(ctx, viewer, report.ID, "hide_review"); code(err) != "forbidden" {
		t.Fatalf("staff only: %v", err)
	}
	if _, err := r.e.s.ActOnReport(ctx, r.staff, report.ID, "hide_post"); code(err) != "validation_failed" {
		t.Fatalf("hide_post does not apply to a review: %v", err)
	}
	if _, err := r.e.s.ActOnReport(ctx, r.staff, report.ID, "hide_review"); err != nil {
		t.Fatal(err)
	}
	list, err := r.e.s.DesignerReviews(ctx, viewer, r.username, service.Paging{Limit: 20})
	if err != nil || list.Summary.Count != 0 || len(list.Items) != 0 {
		t.Fatalf("a hidden review shows nowhere: %v %+v", err, list)
	}
	if _, err := r.e.s.FileReport(ctx, viewer, "review", rev.ID, "spam", nil); code(err) != "not_found" {
		t.Fatalf("a hidden review cannot be reported: %v", err)
	}
	// Its writer and the designer still read it.
	order, err := r.e.s.Order(ctx, r.customer, r.id)
	if err != nil || order.Review == nil {
		t.Fatalf("the parties still see it: %v %+v", err, order)
	}
}

func TestAReviewTakesPhotosThroughTheUploadPathAndErasingTheShopperRemovesIt(t *testing.T) {
	r := deliveredOrder(t, "rev6")
	ctx := context.Background()
	var ids []string
	for i := 0; i < 2; i++ {
		batch, err := r.e.s.StartReviewPhoto(ctx, r.customer, r.id, 1)
		if err != nil {
			t.Fatal(err)
		}
		key := "apparule/test/tmp/attachment/rev6/" + string(rune('a'+i)) + "/0.jpg"
		r.e.store.objects[key] = []byte("img")
		r.e.deliver(t, kafka.EventMediaUploaded, map[string]any{"ticket_id": claimsOf(t, batch.Upload.Ticket).JTI, "account_id": r.customer.AccountID,
			"target": map[string]string{"kind": "attachment", "id": batch.ID}, "images": []any{image(key)}}, r.e.s.OnMediaUploaded)
		got, err := r.e.s.MediaBatch(ctx, r.customer, batch.ID)
		if err != nil || len(got.Items) != 1 {
			t.Fatalf("batch: %v %+v", err, got)
		}
		ids = append(ids, got.Items[0].ID)
	}
	other := r.e.signIn(t, "uid-rev6-other", "rev6-other@example.com")
	if _, err := r.e.s.CreateReview(ctx, other, r.id, 5, "Great", ids[:1]); code(err) != "not_found" {
		t.Fatalf("someone else's order: %v", err)
	}
	if _, err := r.e.s.CreateReview(ctx, r.customer, r.id, 5, "Great", []string{ids[0], ids[0]}); code(err) != "validation_failed" {
		t.Fatalf("the same photo twice: %v", err)
	}
	if _, err := r.e.s.CreateReview(ctx, r.customer, r.id, 5, "Great", []string{ids[0], ids[1], ids[0], ids[1]}); code(err) != "validation_failed" {
		t.Fatalf("more than three: %v", err)
	}
	if _, err := r.e.s.CreateReview(ctx, r.customer, r.id, 5, "Great", []string{"00000000-0000-4000-8000-000000000001"}); code(err) != "validation_failed" {
		t.Fatalf("a photo that is not theirs: %v", err)
	}
	rev, err := r.e.s.CreateReview(ctx, r.customer, r.id, 5, "Great", ids)
	if err != nil || len(rev.Photos) != 2 || !strings.HasPrefix(rev.Photos[0].URL, "https://signed.test/apparule/test/attachments/"+r.id+"/") {
		t.Fatalf("review with photos: %v %+v", err, rev)
	}
	for _, k := range []string{"apparule/test/tmp/attachment/rev6/a/0.jpg", "apparule/test/tmp/attachment/rev6/b/0.jpg"} {
		if _, ok := r.e.store.objects[k]; ok {
			t.Fatalf("the tmp upload %s should be gone", k)
		}
	}
	viewer := r.e.signIn(t, "uid-rev6-viewer", "rev6-viewer@example.com")
	list, err := r.e.s.DesignerReviews(ctx, viewer, r.username, service.Paging{Limit: 5})
	if err != nil || len(list.Items) != 1 || len(list.Items[0].Photos) != 2 {
		t.Fatalf("photos show on the profile: %v %+v", err, list)
	}
	// Erasing the shopper's account removes the review, its photos and its uploads.
	r.e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `DELETE FROM review WHERE reviewer_account_id = $1`, r.customer.AccountID); err != nil {
			return err
		}
		var n int
		if err := tx.QueryRow(ctx, `SELECT count(*) FROM review_photo`).Scan(&n); err != nil || n != 0 {
			t.Errorf("photos go with the review: %d %v", n, err)
		}
		if err := tx.QueryRow(ctx, `SELECT count(*) FROM media WHERE id::text = ANY($1)`, ids).Scan(&n); err != nil || n != 0 {
			t.Errorf("the upload rows go with the photos: %d %v", n, err)
		}
		return nil
	})
}

func toJSON(v any) string {
	raw, _ := json.Marshal(v)
	return string(raw)
}

// Erasing the shopper takes their review with them; erasing the designer
// takes the reviews written about them. The order record stays either way.
func TestDeletingTheShopperOrTheDesignerRemovesTheirReviews(t *testing.T) {
	for _, who := range []string{"shopper", "designer"} {
		a := adsSetup(t)
		ctx := context.Background()
		ada := a.viewer(t)
		a.withOrder(t, ada.AccountID, "delivered")
		order := a.text(t, `SELECT id::text FROM request WHERE customer_account_id = $1`, ada.AccountID)
		designerAccount := a.text(t, `SELECT designer_account_id::text FROM request WHERE id = $1`, order)
		a.system(t, func(ctx context.Context, tx pgx.Tx) error {
			_, err := tx.Exec(ctx, `INSERT INTO review (request_id, designer_id, designer_account_id, reviewer_account_id, rating, body)
				SELECT id, designer_id, designer_account_id, customer_account_id, 4, 'Nice' FROM request WHERE id = $1`, order)
			return err
		})
		if a.one(t, `SELECT count(*) FROM review`) != 1 {
			t.Fatalf("%s: the review was not stored", who)
		}
		leaving := ada
		if who == "designer" {
			p, err := a.s.ResolveSession(ctx, mustClaims(t, a.signinEnv, designerAccount))
			if err != nil {
				t.Fatal(err)
			}
			leaving = p
		}
		a.deleteAndAge(t, leaving)
		if err := a.sweeper().Retention(ctx); err != nil {
			t.Fatalf("%s: retention: %v", who, err)
		}
		if n := a.one(t, `SELECT count(*) FROM review`); n != 0 {
			t.Fatalf("%s left: %d review(s) remain", who, n)
		}
		if n := a.one(t, `SELECT count(*) FROM request WHERE id = $1`, order); n != 1 {
			t.Fatalf("%s left: the order record must stay", who)
		}
	}
}

func TestAReviewPhotoTicketTakesOneToThreePhotos(t *testing.T) {
	r := deliveredOrder(t, "rev7")
	ctx := context.Background()
	for _, n := range []int{-1, 4} {
		if _, err := r.e.s.StartReviewPhoto(ctx, r.customer, r.id, n); code(err) != "validation_failed" {
			t.Fatalf("count %d: %v", n, err)
		}
	}
	batch, err := r.e.s.StartReviewPhoto(ctx, r.customer, r.id, 3)
	if err != nil || claimsOf(t, batch.Upload.Ticket).JTI == "" {
		t.Fatalf("three photos: %v", err)
	}
	if _, err := r.e.s.StartReviewPhoto(ctx, r.designer, r.id, 1); code(err) != "not_found" {
		t.Fatalf("only the shopper uploads: %v", err)
	}
}
