package repository

import (
	"context"
	"math"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// ReviewScope is what a list of reviews is about: one designer or one look.
type ReviewScope struct {
	DesignerID string
	PostID     string
}

func (c ReviewScope) where() (string, string) {
	if c.PostID != "" {
		return "rv.post_id = $1", c.PostID
	}
	return "rv.designer_id = $1", c.DesignerID
}

// RatingOf is the average and count of the reviews that show; the average is
// kept to one decimal.
func RatingOf(ctx context.Context, tx pgx.Tx, scope ReviewScope) (model.RatingSummary, error) {
	cond, arg := scope.where()
	var counts [5]int
	err := tx.QueryRow(ctx, ratingSQL(cond), arg).Scan(&counts[0], &counts[1], &counts[2], &counts[3], &counts[4])
	if err != nil {
		return model.RatingSummary{}, err
	}
	return summarise(counts), nil
}

func ratingSQL(cond string) string {
	return `SELECT count(*) FILTER (WHERE rating = 1), count(*) FILTER (WHERE rating = 2), count(*) FILTER (WHERE rating = 3),
			count(*) FILTER (WHERE rating = 4), count(*) FILTER (WHERE rating = 5)
		FROM review rv WHERE ` + cond + ` AND rv.hidden_at IS NULL`
}

func summarise(counts [5]int) model.RatingSummary {
	var out model.RatingSummary
	sum := 0
	for i, n := range counts {
		out.Count += n
		sum += n * (i + 1)
	}
	out.Stars = counts
	if out.Count > 0 {
		out.Average = math.Round(float64(sum)/float64(out.Count)*10) / 10
	}
	return out
}

// ProfileFacts is what a designer's profile page adds to the designer row for its viewer.
type ProfileFacts struct {
	// Blocked: the viewer and the designer have blocked each other.
	Blocked bool
	// Follows: the viewer follows the designer.
	Follows bool
	Rating  model.RatingSummary
	// Adult: the designer's age band is 18 and over; read only for a designer who is not the viewer.
	Adult bool
}

// ReadProfileFacts reads, for a signed-in viewer, everything a designer's profile page needs beyond the designer in
// one round trip: the block between them, the follow, the rating and, unless the viewer is the designer, the age band.
// Each read is checked in the order the page checked them, so a block still wins over any other answer.
func ReadProfileFacts(ctx context.Context, tx pgx.Tx, viewer, designerID, designerAccountID string) (ProfileFacts, error) {
	var f ProfileFacts
	b := &pgx.Batch{}
	b.Queue(`SELECT EXISTS (SELECT 1 FROM block WHERE (blocker_id = $1 AND blocked_id = $2) OR (blocker_id = $2 AND blocked_id = $1))`, viewer, designerAccountID)
	b.Queue(`SELECT EXISTS (SELECT 1 FROM follow WHERE follower_id = $1 AND designer_id = $2)`, viewer, designerID)
	cond, arg := ReviewScope{DesignerID: designerID}.where()
	b.Queue(ratingSQL(cond), arg)
	self := designerAccountID == viewer
	if !self {
		b.Queue(`SELECT age_band FROM account WHERE id = $1`, designerAccountID)
	}
	br := tx.SendBatch(ctx, b)
	defer br.Close()
	if err := br.QueryRow().Scan(&f.Blocked); err != nil {
		return f, err
	}
	if err := br.QueryRow().Scan(&f.Follows); err != nil {
		return f, err
	}
	var counts [5]int
	if err := br.QueryRow().Scan(&counts[0], &counts[1], &counts[2], &counts[3], &counts[4]); err != nil {
		return f, err
	}
	f.Rating = summarise(counts)
	if !self {
		var band *string
		if err := br.QueryRow().Scan(&band); err != nil {
			return f, err
		}
		f.Adult = band != nil && *band == "18_plus"
	}
	return f, br.Close()
}

const reviewCols = `rv.id, rv.request_id, rv.rating, rv.body, a.username, a.avatar_url, rv.reply_body, rv.replied_at, rv.post_id,
	rv.reviewer_account_id, rv.designer_account_id, rv.created_at`

// ReviewRow is a review with the object keys of its photos, which the
// service signs.
type ReviewRow struct {
	model.Review
	// PhotoObj are the stored keys of Photos, in order; the service signs them.
	PhotoObj []string
}

func scanReview(r pgx.Row) (*ReviewRow, error) {
	var v ReviewRow
	var replyBody *string
	var repliedAt *time.Time
	var orderID string
	err := r.Scan(&v.ID, &orderID, &v.Rating, &v.Body, &v.Reviewer.Username, &v.Reviewer.AvatarURL, &replyBody, &repliedAt, &v.PostID,
		&v.ReviewerAccountID, &v.DesignerAccountID, &v.CreatedAt)
	if err != nil {
		return nil, translate(err)
	}
	v.OrderID = &orderID
	if replyBody != nil && repliedAt != nil {
		v.Reply = &model.ReviewReply{Body: *replyBody, CreatedAt: *repliedAt}
	}
	v.Photos = []model.ReviewPhoto{}
	return &v, nil
}

// ListReviews pages the reviews that show, newest first.
func ListReviews(ctx context.Context, tx pgx.Tx, scope ReviewScope, viewerID string, offset, limit int) ([]ReviewRow, error) {
	cond, arg := scope.where()
	rows, err := tx.Query(ctx, `SELECT `+reviewCols+` FROM review rv JOIN account a ON a.id = rv.reviewer_account_id
		WHERE `+cond+` AND rv.hidden_at IS NULL AND NOT app_blocked($2, rv.reviewer_account_id)
		ORDER BY rv.created_at DESC, rv.id OFFSET $3 LIMIT $4`, arg, viewerID, offset, limit)
	if err != nil {
		return nil, err
	}
	list, err := collect(rows, scanReview)
	if err != nil {
		return nil, err
	}
	ptrs := make([]*ReviewRow, len(list))
	for i := range list {
		ptrs[i] = &list[i]
	}
	return list, loadReviewPhotos(ctx, tx, ptrs)
}

// ReviewOfOrder reads the review of an order, hidden or not when the viewer is one of its parties.
func ReviewOfOrder(ctx context.Context, tx pgx.Tx, requestID string) (*ReviewRow, error) {
	v, err := scanReview(tx.QueryRow(ctx, `SELECT `+reviewCols+` FROM review rv JOIN account a ON a.id = rv.reviewer_account_id
		WHERE rv.request_id = $1`, requestID))
	if err != nil {
		return nil, err
	}
	return v, loadReviewPhotos(ctx, tx, []*ReviewRow{v})
}

// GetReview reads one review by id.
func GetReview(ctx context.Context, tx pgx.Tx, id string) (*ReviewRow, error) {
	v, err := scanReview(tx.QueryRow(ctx, `SELECT `+reviewCols+` FROM review rv JOIN account a ON a.id = rv.reviewer_account_id
		WHERE rv.id = $1`, id))
	if err != nil {
		return nil, err
	}
	return v, loadReviewPhotos(ctx, tx, []*ReviewRow{v})
}

func loadReviewPhotos(ctx context.Context, tx pgx.Tx, list []*ReviewRow) error {
	if len(list) == 0 {
		return nil
	}
	byID := make(map[string]*ReviewRow, len(list))
	ids := make([]string, len(list))
	for i, v := range list {
		byID[v.ID], ids[i] = v, v.ID
	}
	rows, err := tx.Query(ctx, `SELECT p.review_id, m.id, m.object_key, m.width, m.height
		FROM review_photo p JOIN media m ON m.id = p.media_id WHERE p.review_id::text = ANY($1) ORDER BY p.review_id, p.position`, ids)
	if err != nil {
		return err
	}
	defer rows.Close()
	for rows.Next() {
		var reviewID, key string
		var ph model.ReviewPhoto
		if err := rows.Scan(&reviewID, &ph.ID, &key, &ph.Width, &ph.Height); err != nil {
			return err
		}
		v := byID[reviewID]
		v.Photos = append(v.Photos, ph)
		v.PhotoObj = append(v.PhotoObj, key)
	}
	return rows.Err()
}

// InsertReview stores the review of an order and the photos it carries; the
// request's unique key turns a second review into ErrConflict.
func InsertReview(ctx context.Context, tx pgx.Tx, o *OrderRow, rating int, body string, mediaIDs []string) (string, error) {
	var id string
	var postID *string
	if o.Post.ID != "" {
		postID = &o.Post.ID
	}
	err := tx.QueryRow(ctx, `INSERT INTO review (request_id, designer_id, designer_account_id, reviewer_account_id, post_id, rating, body)
		VALUES ($1, $2, $3, $4, $5, $6, $7) ON CONFLICT (request_id) DO NOTHING RETURNING id`,
		o.ID, o.Designer.ID, o.DesignerAccountID, o.CustomerAccountID, postID, rating, body).Scan(&id)
	if err == pgx.ErrNoRows {
		return "", ErrConflict
	}
	if err != nil {
		return "", err
	}
	for i, m := range mediaIDs {
		if _, err := tx.Exec(ctx, `INSERT INTO review_photo (review_id, media_id, position) VALUES ($1, $2, $3)`, id, m, i); err != nil {
			return "", err
		}
	}
	return id, nil
}

// ReplyToReview stores the designer's one reply; false means it already has one or the review is gone.
func ReplyToReview(ctx context.Context, tx pgx.Tx, id, designerAccountID, body string) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE review SET reply_body = $3, replied_at = now()
		WHERE id = $1 AND designer_account_id = $2 AND reply_body IS NULL AND hidden_at IS NULL`, id, designerAccountID, body)
	return tag.RowsAffected() == 1, err
}

// HideReview takes a review off every list (staff).
func HideReview(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `UPDATE review SET hidden_at = coalesce(hidden_at, now()) WHERE id = $1`, id)
	return err
}

// ReviewMediaKeys are the stored photos of a review, for evidence and removal.
func ReviewMediaKeys(ctx context.Context, tx pgx.Tx, id string) ([]string, error) {
	return ids(ctx, tx, `SELECT m.object_key FROM review_photo p JOIN media m ON m.id = p.media_id WHERE p.review_id = $1 ORDER BY p.position`, id)
}

func reviewTarget(ctx context.Context, tx pgx.Tx, viewerID, id string) (*ReportTarget, error) {
	if !IsUUID(id) {
		return nil, ErrNotFound
	}
	t := &ReportTarget{SubjectID: lowerID(id)}
	err := tx.QueryRow(ctx, `SELECT rv.body, a.username, a.id FROM review rv JOIN account a ON a.id = rv.reviewer_account_id
		WHERE rv.id = $1 AND rv.hidden_at IS NULL AND NOT app_blocked($2, a.id)`, id, viewerID).
		Scan(&t.Preview.Text, &t.Preview.AuthorUsername, &t.OwnerID)
	if err != nil {
		return nil, translate(err)
	}
	keys, err := ReviewMediaKeys(ctx, tx, t.SubjectID)
	if err != nil {
		return nil, err
	}
	t.MediaKeys = keys
	if len(keys) > 0 {
		t.Preview.ThumbKey = &keys[0]
	}
	return t, nil
}

// PostVisible reports whether the viewer may read a look: the post is shown and its designer is not blocked.
func PostVisible(ctx context.Context, tx pgx.Tx, viewerID, postID string) (bool, error) {
	if !IsUUID(postID) {
		return false, nil
	}
	var ok bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM post p JOIN designer_profile d ON d.id = p.designer_id JOIN account a ON a.id = d.account_id
		WHERE p.id = $1 AND `+postReadable+` AND NOT app_blocked($2, a.id))`, postID, viewerID).Scan(&ok)
	return ok, err
}
