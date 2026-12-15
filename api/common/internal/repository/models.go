package repository

import (
	"context"
	"encoding/json"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// ModelRow is a model_profile with its account's facts.
type ModelRow struct {
	model.ModelProfile
	AccountID string
	AgeBand   string
	Held      bool
}

const modelCols = `a.id, a.username, coalesce(d.display_name, a.display_name), a.avatar_url, (d.id IS NOT NULL AND d.kind = 'designer'), coalesce(d.verified, false),
	m.headline, m.bio, m.height_cm, m.sizes, m.city, m.bookable, m.rate_note, m.updated_at, coalesce(a.age_band, ''), (a.suspended_at IS NOT NULL OR a.parent_held IS TRUE),
	(SELECT count(*) FROM model_portfolio_item i WHERE i.account_id = m.account_id AND i.kind = 'walk'),
	(SELECT count(*) FROM model_portfolio_item i WHERE i.account_id = m.account_id AND i.kind = 'shoot'),
	(SELECT count(*) FROM post_tag t JOIN post p ON p.id = t.post_id WHERE t.account_id = m.account_id AND t.model AND p.hidden_at IS NULL AND p.playback_state = 'ready' AND p.kind <> 'replay')`

const modelFrom = ` FROM model_profile m JOIN account a ON a.id = m.account_id LEFT JOIN designer_profile d ON d.account_id = a.id
	JOIN account_role r ON r.account_id = m.account_id AND r.role = 'model'`

func scanModel(r pgx.Row) (*ModelRow, error) {
	var m ModelRow
	var sizes []byte
	p := &m.Person
	if err := r.Scan(&p.ID, &p.Username, &p.DisplayName, &p.AvatarURL, &p.IsDesigner, &p.Verified,
		&m.Headline, &m.Bio, &m.HeightCm, &sizes, &m.City, &m.Bookable, &m.RateNote, &m.UpdatedAt, &m.AgeBand, &m.Held,
		&m.WalksCount, &m.ShootsCount, &m.TaggedPostsCount); err != nil {
		return nil, translate(err)
	}
	m.AccountID = p.ID
	_ = json.Unmarshal(sizes, &m.Sizes)
	m.Portfolio = []model.PortfolioItem{}
	return &m, nil
}

// ModelByAccount reads a model's profile; the account must hold the model role.
func ModelByAccount(ctx context.Context, tx pgx.Tx, accountID string) (*ModelRow, error) {
	return scanModel(tx.QueryRow(ctx, `SELECT `+modelCols+modelFrom+` WHERE m.account_id = $1`, accountID))
}

func ModelByUsername(ctx context.Context, tx pgx.Tx, username string) (*ModelRow, error) {
	return scanModel(tx.QueryRow(ctx, `SELECT `+modelCols+modelFrom+` WHERE lower(a.username) = lower($1)`, username))
}

type ModelWrite struct {
	Headline string
	Bio      string
	HeightCm *int
	Sizes    model.ModelSizes
	City     string
	Bookable bool
	RateNote string
}

// EnsureModelProfile creates the empty profile of an account that holds the model role.
func EnsureModelProfile(ctx context.Context, tx pgx.Tx, accountID string) error {
	_, err := tx.Exec(ctx, `INSERT INTO model_profile (account_id) VALUES ($1) ON CONFLICT DO NOTHING`, accountID)
	return err
}

func SaveModelProfile(ctx context.Context, tx pgx.Tx, accountID string, w ModelWrite) error {
	_, err := tx.Exec(ctx, `UPDATE model_profile SET headline = $2, bio = $3, height_cm = $4, sizes = $5, city = $6, bookable = $7, rate_note = $8, updated_at = now()
		WHERE account_id = $1`, accountID, w.Headline, w.Bio, w.HeightCm, mustJSON(w.Sizes), w.City, w.Bookable, w.RateNote)
	return err
}

// ModelList lists models the viewer may find: adults, not suspended, not blocked with the viewer, newest profile first.
func ModelList(ctx context.Context, tx pgx.Tx, viewerID, city, q string, offset, limit int) ([]model.ModelCard, error) {
	sql := `SELECT ` + modelCols + modelFrom + ` WHERE a.age_band = '18_plus' AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND NOT app_blocked(a.id, $1)`
	args := []any{viewerID}
	if city != "" {
		args = append(args, "%"+escapeLike(city)+"%")
		sql += ` AND m.city ILIKE $` + itoa(len(args))
	}
	if q != "" {
		args = append(args, "%"+escapeLike(q)+"%")
		sql += ` AND (a.username ILIKE $` + itoa(len(args)) + ` OR a.display_name ILIKE $` + itoa(len(args)) + ` OR m.headline ILIKE $` + itoa(len(args)) + `)`
	}
	args = append(args, offset, limit)
	sql += ` ORDER BY m.updated_at DESC, a.id OFFSET $` + itoa(len(args)-1) + ` LIMIT $` + itoa(len(args))
	rows, err := tx.Query(ctx, sql, args...)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.ModelCard, error) {
		m, err := scanModel(r)
		if err != nil {
			return nil, err
		}
		return &model.ModelCard{Person: m.Person, Headline: m.Headline, HeightCm: m.HeightCm, City: m.City, Bookable: m.Bookable,
			WalksCount: m.WalksCount, ShootsCount: m.ShootsCount}, nil
	})
}

// ── Portfolio ───────────────────────────────────────────────────────────

const portfolioCols = `i.id, i.kind, i.title, to_char(i.occurred_on, 'YYYY-MM-DD'), i.event_id, i.media_id, cm.object_key, i.created_at`

func scanPortfolio(r pgx.Row) (*model.PortfolioItem, error) {
	var i model.PortfolioItem
	if err := r.Scan(&i.ID, &i.Kind, &i.Title, &i.OccurredOn, &i.EventID, &i.MediaID, &i.MediaKey, &i.CreatedAt); err != nil {
		return nil, translate(err)
	}
	return &i, nil
}

func PortfolioOf(ctx context.Context, tx pgx.Tx, accountID string) ([]model.PortfolioItem, error) {
	rows, err := tx.Query(ctx, `SELECT `+portfolioCols+` FROM model_portfolio_item i LEFT JOIN media cm ON cm.id = i.media_id
		WHERE i.account_id = $1 ORDER BY i.occurred_on DESC, i.created_at DESC, i.id`, accountID)
	if err != nil {
		return nil, err
	}
	return collect(rows, scanPortfolio)
}

func CountPortfolio(ctx context.Context, tx pgx.Tx, accountID string) (n int, err error) {
	err = tx.QueryRow(ctx, `SELECT count(*) FROM model_portfolio_item WHERE account_id = $1`, accountID).Scan(&n)
	return n, err
}

type PortfolioWrite struct {
	Kind, Title string
	OccurredOn  time.Time
	EventID     *string
	MediaID     *string
}

func InsertPortfolio(ctx context.Context, tx pgx.Tx, accountID string, w PortfolioWrite) (*model.PortfolioItem, error) {
	return scanPortfolio(tx.QueryRow(ctx, `WITH i AS (INSERT INTO model_portfolio_item (account_id, kind, title, occurred_on, event_id, media_id)
			VALUES ($1, $2, $3, $4, $5, $6) RETURNING *)
		SELECT `+portfolioCols+` FROM i LEFT JOIN media cm ON cm.id = i.media_id`, accountID, w.Kind, w.Title, w.OccurredOn, w.EventID, w.MediaID))
}

// DeletePortfolio removes an item of the account; true when there was one.
func DeletePortfolio(ctx context.Context, tx pgx.Tx, accountID, id string) (bool, error) {
	tag, err := tx.Exec(ctx, `DELETE FROM model_portfolio_item WHERE id = $1 AND account_id = $2`, id, accountID)
	return tag.RowsAffected() == 1, err
}

// ── Bookings ────────────────────────────────────────────────────────────

type BookingWrite struct {
	ModelID, RequesterID string
	EventID              *string
	StartsOn, EndsOn     time.Time
	Note                 string
	RateOfferMinor       *int64
	Currency             *string
}

// LockModelProfile serialises the bookings of one model.
func LockModelProfile(ctx context.Context, tx pgx.Tx, accountID string) error {
	return Bypass(ctx, tx, func() error {
		var one int
		return translate(tx.QueryRow(ctx, `SELECT 1 FROM model_profile WHERE account_id = $1 FOR UPDATE`, accountID).Scan(&one))
	})
}

// BookedOverlap is whether the model has an accepted booking over the dates, apart from the booking except.
func BookedOverlap(ctx context.Context, tx pgx.Tx, modelID string, from, to time.Time, except string) (ok bool, err error) {
	err = Bypass(ctx, tx, func() error {
		return tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM model_booking WHERE model_account_id = $1 AND state = 'accepted'
			AND starts_on <= $3 AND ends_on >= $2 AND ($4 = '' OR id::text <> $4))`, modelID, from, to, except).Scan(&ok)
	})
	return ok, err
}

// PendingBookingExists is whether the requester already asked the model for these dates.
func PendingBookingExists(ctx context.Context, tx pgx.Tx, modelID, requesterID string, from, to time.Time) (ok bool, err error) {
	err = tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM model_booking WHERE model_account_id = $1 AND requester_id = $2 AND state = 'pending'
		AND starts_on = $3 AND ends_on = $4)`, modelID, requesterID, from, to).Scan(&ok)
	return ok, err
}

func InsertBooking(ctx context.Context, tx pgx.Tx, w BookingWrite) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `INSERT INTO model_booking (model_account_id, requester_id, event_id, starts_on, ends_on, note, rate_offer_minor, currency)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8) RETURNING id`, w.ModelID, w.RequesterID, w.EventID, w.StartsOn, w.EndsOn, w.Note, w.RateOfferMinor, w.Currency).Scan(&id)
	return id, translate(err)
}

type BookingRow struct {
	model.Booking
	ModelID, RequesterID string
}

const bookingCols = `b.id, b.state, to_char(b.starts_on, 'YYYY-MM-DD'), to_char(b.ends_on, 'YYYY-MM-DD'), b.note, b.rate_offer_minor, b.currency, b.created_at, b.responded_at,
	b.model_account_id, b.requester_id,
	ma.id, ma.username, coalesce(md.display_name, ma.display_name), ma.avatar_url, (md.id IS NOT NULL AND md.kind = 'designer'), coalesce(md.verified, false),
	ra.id, ra.username, coalesce(rd.display_name, ra.display_name), ra.avatar_url, (rd.id IS NOT NULL AND rd.kind = 'designer'), coalesce(rd.verified, false),
	e.id, e.title, e.starts_at, e.ends_at, cm.object_key`

const bookingFrom = ` FROM model_booking b JOIN account ma ON ma.id = b.model_account_id LEFT JOIN designer_profile md ON md.account_id = ma.id
	JOIN account ra ON ra.id = b.requester_id LEFT JOIN designer_profile rd ON rd.account_id = ra.id
	LEFT JOIN event e ON e.id = b.event_id LEFT JOIN media cm ON cm.id = e.cover_media_id`

func scanBooking(r pgx.Row) (*BookingRow, error) {
	var b BookingRow
	var eID, eTitle, eCover *string
	var eStarts, eEnds *time.Time
	m, q := &b.Model, &b.Requester
	if err := r.Scan(&b.ID, &b.State, &b.StartsOn, &b.EndsOn, &b.Note, &b.RateOfferMinor, &b.Currency, &b.CreatedAt, &b.RespondedAt, &b.ModelID, &b.RequesterID,
		&m.ID, &m.Username, &m.DisplayName, &m.AvatarURL, &m.IsDesigner, &m.Verified,
		&q.ID, &q.Username, &q.DisplayName, &q.AvatarURL, &q.IsDesigner, &q.Verified,
		&eID, &eTitle, &eStarts, &eEnds, &eCover); err != nil {
		return nil, translate(err)
	}
	if eID != nil {
		b.Event = &model.EventSummary{ID: *eID, Title: *eTitle, StartsAt: *eStarts, EndsAt: *eEnds, CoverKey: eCover}
	}
	return &b, nil
}

func BookingByID(ctx context.Context, tx pgx.Tx, id string, forUpdate bool) (*BookingRow, error) {
	q := `SELECT ` + bookingCols + bookingFrom + ` WHERE b.id = $1`
	if forUpdate {
		q += ` FOR UPDATE OF b`
	}
	return scanBooking(tx.QueryRow(ctx, q, id))
}

func SetBookingState(ctx context.Context, tx pgx.Tx, id, state string) error {
	_, err := tx.Exec(ctx, `UPDATE model_booking SET state = $2, responded_at = now() WHERE id = $1`, id, state)
	return err
}

// BookingsOf lists the caller's bookings: as "model", as "requester" or, empty, both.
func BookingsOf(ctx context.Context, tx pgx.Tx, accountID, as, state string, offset, limit int) ([]BookingRow, error) {
	rows, err := tx.Query(ctx, `SELECT `+bookingCols+bookingFrom+` WHERE
			(($2 = 'model' AND b.model_account_id = $1) OR ($2 = 'requester' AND b.requester_id = $1) OR ($2 = '' AND (b.model_account_id = $1 OR b.requester_id = $1)))
			AND ($3 = '' OR b.state = $3)
		ORDER BY b.starts_on DESC, b.created_at DESC, b.id OFFSET $4 LIMIT $5`, accountID, as, state, offset, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, scanBooking)
}

// ── Model tags ──────────────────────────────────────────────────────────

// ModelTagsOf lists the models tagged on each post, by post id.
func ModelTagsOf(ctx context.Context, tx pgx.Tx, postIDs []string) (map[string][]model.PersonRef, error) {
	rows, err := tx.Query(ctx, modelTagsSQL, postIDs)
	if err != nil {
		return nil, err
	}
	return scanModelTags(rows)
}

// modelTagsSQL reads the model tags of the posts in $1 the reader may see.
const modelTagsSQL = `SELECT t.post_id::text, ` + personCols + ` FROM post_tag t JOIN` + personFrom + ` ON a.id = t.account_id
		WHERE t.post_id::text = ANY($1) AND t.model AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE
		AND (app_account() IS NULL OR NOT app_blocked(a.id, app_account())) ORDER BY t.created_at, a.id`

func scanModelTags(rows pgx.Rows) (map[string][]model.PersonRef, error) {
	defer rows.Close()
	out := map[string][]model.PersonRef{}
	for rows.Next() {
		var id string
		var p model.PersonRef
		if err := rows.Scan(&id, &p.ID, &p.Username, &p.DisplayName, &p.AvatarURL, &p.IsDesigner, &p.Verified); err != nil {
			return nil, err
		}
		out[id] = append(out[id], p)
	}
	return out, rows.Err()
}

// SetModelTags replaces the model tags of a post with accounts; other tags stay. It writes other accounts' rows.
func SetModelTags(ctx context.Context, tx pgx.Tx, postID, taggedBy string, accounts []string) error {
	return Bypass(ctx, tx, func() error {
		if _, err := tx.Exec(ctx, `DELETE FROM post_tag WHERE post_id = $1 AND model AND NOT (account_id::text = ANY($2))`, postID, accounts); err != nil {
			return err
		}
		for _, a := range accounts {
			if _, err := tx.Exec(ctx, `INSERT INTO post_tag (post_id, account_id, model, tagged_by) VALUES ($1, $2, true, $3)
				ON CONFLICT (post_id, account_id) DO UPDATE SET model = true, tagged_by = EXCLUDED.tagged_by`, postID, a, taggedBy); err != nil {
				return err
			}
		}
		return nil
	})
}

// UntagModelSelf takes the caller's model tag off a post. True when there was one.
func UntagModelSelf(ctx context.Context, tx pgx.Tx, postID, accountID string) (bool, error) {
	var ok bool
	err := Bypass(ctx, tx, func() error {
		tag, err := tx.Exec(ctx, `DELETE FROM post_tag WHERE post_id = $1 AND account_id = $2 AND model`, postID, accountID)
		ok = tag.RowsAffected() == 1
		return err
	})
	return ok, err
}

// PersonByID reads one account as a PersonRef.
func PersonByID(ctx context.Context, tx pgx.Tx, accountID string) (*model.PersonRef, error) {
	var p model.PersonRef
	err := scanPerson(tx.QueryRow(ctx, `SELECT `+personCols+` FROM`+personFrom+` WHERE a.id = $1`, accountID), &p)
	return &p, translate(err)
}

// PersonByUsername reads one account as a PersonRef, with its age band and whether it is held.
func PersonByUsername(ctx context.Context, tx pgx.Tx, username string) (*model.PersonRef, string, bool, error) {
	var p model.PersonRef
	var band string
	var held bool
	err := scanPerson(tx.QueryRow(ctx, `SELECT `+personCols+`, coalesce(a.age_band, ''), (a.suspended_at IS NOT NULL OR a.parent_held IS TRUE)
		FROM`+personFrom+` WHERE lower(a.username) = lower($1)`, username), &p, &band, &held)
	return &p, band, held, translate(err)
}

// HoldsRole is whether the account holds the organiser or model role.
func HoldsRole(ctx context.Context, tx pgx.Tx, accountID, role string) (ok bool, err error) {
	err = tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM account_role WHERE account_id = $1 AND role = $2)`, accountID, role).Scan(&ok)
	return ok, err
}
