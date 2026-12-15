package repository

import (
	"context"
	"encoding/json"
	"slices"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

const (
	RolePress = "press"
	RoleBuyer = "buyer"
)

// VisibleKinds gains the press and buyer rows of the activity sheet.
func init() {
	VisibleKinds = append(VisibleKinds, "press_verification", "buyer_verification", "press_accreditation_request", "press_accreditation_decision",
		"wholesale_inquiry", "wholesale_message")
}

// IsPress reports the press role.
func (p *Principal) IsPress() bool { return slices.Contains(p.Roles, RolePress) }

// IsBuyer reports the buyer role.
func (p *Principal) IsBuyer() bool { return slices.Contains(p.Roles, RoleBuyer) }

// pressHeld keeps a replay in its press-only window from everyone but its author and verified press; $1 is the viewer.
const pressHeld = ` AND (p.press_until IS NULL OR p.press_until <= now() OR a.id = $1 OR app_press_verified($1))`

// HasRole reads one role from the database, so a role just turned off stops working at once.
func HasRole(ctx context.Context, tx pgx.Tx, accountID, role string) (bool, error) {
	var ok bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM account_role WHERE account_id = $1 AND role = $2)`, accountID, role).Scan(&ok)
	return ok, err
}

// AccountPerson reads the public face of an account.
func AccountPerson(ctx context.Context, tx pgx.Tx, accountID string) (*model.PersonRef, error) {
	var p model.PersonRef
	err := tx.QueryRow(ctx, `SELECT a.id, a.username, coalesce(d.display_name, a.display_name), a.avatar_url, d.id IS NOT NULL, coalesce(d.verified, false),
			app_press_verified(a.id), app_buyer_verified(a.id)
		FROM account a LEFT JOIN designer_profile d ON d.account_id = a.id WHERE a.id = $1`, accountID).
		Scan(&p.ID, &p.Username, &p.DisplayName, &p.AvatarURL, &p.IsDesigner, &p.Verified, &p.PressVerified, &p.BuyerVerified)
	return &p, translate(err)
}

// AccountIDByUsername resolves a username to an account.
func AccountIDByUsername(ctx context.Context, tx pgx.Tx, username string) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `SELECT id FROM account WHERE lower(username) = lower($1)`, username).Scan(&id)
	return id, translate(err)
}

// ── Verification, shared by the press and buyer profiles ────────────────

// Verification tables are the two below; the names are constants, never input.
const (
	TablePress = "press_profile"
	TableBuyer = "buyer_profile"
)

// verifyKeys are the two columns a verification request is made for.
var verifyKeys = map[string][2]string{TablePress: {"outlet", "outlet_url"}, TableBuyer: {"store_name", "website"}}

const verifyCols = `status, evidence_url, evidence_note, decision_note, requested_at, decided_at`

func scanVerification(r pgx.Row, extra ...any) (model.Verification, error) {
	var v model.Verification
	err := r.Scan(append(extra, &v.Status, &v.EvidenceURL, &v.EvidenceNote, &v.DecisionNote, &v.RequestedAt, &v.DecidedAt)...)
	v.Badge = v.Status == "verified"
	return v, err
}

// RequestVerification moves an unverified or rejected profile to pending; it reports whether the state allowed it.
func RequestVerification(ctx context.Context, tx pgx.Tx, table, accountID, url, note string) (bool, error) {
	k := verifyKeys[table]
	tag, err := tx.Exec(ctx, `UPDATE `+table+` SET status = 'pending', evidence_url = $2, evidence_note = $3, requested_at = now(), decided_at = NULL, decision_note = '',
		requested_name = `+k[0]+`, requested_url = `+k[1]+`, updated_at = now() WHERE account_id = $1 AND status IN ('unverified', 'rejected')`, accountID, url, note)
	return tag.RowsAffected() > 0, err
}

// DecideVerification is staff's answer on a pending request; it reports whether one was pending.
// An approval stands only while the outlet and address are those the request was made for.
func DecideVerification(ctx context.Context, tx pgx.Tx, table, accountID, status, note string) (bool, error) {
	k := verifyKeys[table]
	same := ` AND ($2 <> 'verified' OR (requested_name = ` + k[0] + ` AND requested_url = ` + k[1] + `))`
	tag, err := tx.Exec(ctx, `UPDATE `+table+` SET status = $2, decision_note = $3, decided_at = now(), updated_at = now() WHERE account_id = $1 AND status = 'pending'`+same,
		accountID, status, note)
	return tag.RowsAffected() > 0, err
}

// VerificationQueue lists profiles of both kinds in a state, oldest request first.
func VerificationQueue(ctx context.Context, tx pgx.Tx, kind, state string, offset, limit int) ([]model.VerificationItem, error) {
	rows, err := tx.Query(ctx, `SELECT kind, name, url, role, city, country, about, account_id, `+verifyCols+` FROM (
			SELECT 'press' AS kind, outlet AS name, outlet_url AS url, job_title AS role, '' AS city, country, bio AS about, account_id, `+verifyCols+` FROM press_profile
			UNION ALL SELECT 'buyer', store_name, website, store_type, city, country, about, account_id, `+verifyCols+` FROM buyer_profile) q
		WHERE ($1 = '' OR kind = $1) AND status = $2 ORDER BY requested_at NULLS LAST, account_id OFFSET $3 LIMIT $4`, kind, state, offset, limit)
	if err != nil {
		return nil, err
	}
	type raw struct {
		model.VerificationItem
		account string
	}
	list, err := collect(rows, func(r pgx.Row) (*raw, error) {
		var it raw
		d := &it.Detail
		v, err := scanVerification(r, &it.Kind, &it.Name, &d.URL, &d.Role, &d.City, &d.Country, &d.About, &it.account)
		it.Verification = v
		return &it, err
	})
	if err != nil {
		return nil, err
	}
	out := make([]model.VerificationItem, 0, len(list))
	for _, it := range list {
		person, err := AccountPerson(ctx, tx, it.account)
		if err != nil {
			return nil, err
		}
		it.Person = *person
		out = append(out, it.VerificationItem)
	}
	return out, nil
}

// ── Press profile ───────────────────────────────────────────────────────

type PressWrite struct{ Outlet, OutletURL, JobTitle, Country, Bio string }

const pressCols = `outlet, outlet_url, job_title, country, bio, ` + verifyCols

func scanPress(r pgx.Row) (*model.PressProfile, error) {
	var p model.PressProfile
	v, err := scanVerification(r, &p.Outlet, &p.OutletURL, &p.JobTitle, &p.Country, &p.Bio)
	p.Verification = v
	return &p, translate(err)
}

func PressByAccount(ctx context.Context, tx pgx.Tx, accountID string) (*model.PressProfile, error) {
	p, err := scanPress(tx.QueryRow(ctx, `SELECT `+pressCols+` FROM press_profile WHERE account_id = $1`, accountID))
	if err != nil {
		return nil, err
	}
	person, err := AccountPerson(ctx, tx, accountID)
	if err != nil {
		return nil, err
	}
	p.Person = *person
	return p, nil
}

// SavePress writes the outlet details; changing the outlet of a verified account takes the badge back.
func SavePress(ctx context.Context, tx pgx.Tx, accountID string, w PressWrite) error {
	_, err := tx.Exec(ctx, `INSERT INTO press_profile (account_id, outlet, outlet_url, job_title, country, bio) VALUES ($1, $2, $3, $4, $5, $6)
		ON CONFLICT (account_id) DO UPDATE SET
			status = CASE WHEN press_profile.status IN ('verified', 'pending') AND (press_profile.outlet <> EXCLUDED.outlet OR press_profile.outlet_url <> EXCLUDED.outlet_url)
				THEN 'unverified' ELSE press_profile.status END,
			outlet = EXCLUDED.outlet, outlet_url = EXCLUDED.outlet_url, job_title = EXCLUDED.job_title, country = EXCLUDED.country, bio = EXCLUDED.bio, updated_at = now()`,
		accountID, w.Outlet, w.OutletURL, w.JobTitle, w.Country, w.Bio)
	return err
}

// ── Buyer profile ───────────────────────────────────────────────────────

type BuyerWrite struct{ StoreName, StoreType, City, Country, Website, About string }

const buyerCols = `store_name, store_type, city, country, website, about, ` + verifyCols

func scanBuyer(r pgx.Row) (*model.BuyerProfile, error) {
	var b model.BuyerProfile
	v, err := scanVerification(r, &b.StoreName, &b.StoreType, &b.City, &b.Country, &b.Website, &b.About)
	b.Verification = v
	return &b, translate(err)
}

func BuyerByAccount(ctx context.Context, tx pgx.Tx, accountID string) (*model.BuyerProfile, error) {
	b, err := scanBuyer(tx.QueryRow(ctx, `SELECT `+buyerCols+` FROM buyer_profile WHERE account_id = $1`, accountID))
	if err != nil {
		return nil, err
	}
	person, err := AccountPerson(ctx, tx, accountID)
	if err != nil {
		return nil, err
	}
	b.Person = *person
	return b, nil
}

// SaveBuyer writes the store details; renaming or re-typing the store of a verified buyer takes the badge back.
func SaveBuyer(ctx context.Context, tx pgx.Tx, accountID string, w BuyerWrite) error {
	_, err := tx.Exec(ctx, `INSERT INTO buyer_profile (account_id, store_name, store_type, city, country, website, about) VALUES ($1, $2, $3, $4, $5, $6, $7)
		ON CONFLICT (account_id) DO UPDATE SET
			status = CASE WHEN buyer_profile.status IN ('verified', 'pending') AND (buyer_profile.store_name <> EXCLUDED.store_name OR buyer_profile.website <> EXCLUDED.website)
				THEN 'unverified' ELSE buyer_profile.status END,
			store_name = EXCLUDED.store_name, store_type = EXCLUDED.store_type, city = EXCLUDED.city, country = EXCLUDED.country,
			website = EXCLUDED.website, about = EXCLUDED.about, updated_at = now()`,
		accountID, w.StoreName, w.StoreType, w.City, w.Country, w.Website, w.About)
	return err
}

// BuyerStatus is a buyer's verification state, "" when there is no profile.
func BuyerStatus(ctx context.Context, tx pgx.Tx, accountID string) (string, error) {
	var s string
	err := tx.QueryRow(ctx, `SELECT status FROM buyer_profile WHERE account_id = $1`, accountID).Scan(&s)
	if translate(err) == ErrNotFound {
		return "", nil
	}
	return s, err
}

// ── Accreditation ───────────────────────────────────────────────────────

type AccreditationRow struct {
	model.Accreditation
	PressID string
}

const accCols = `a.id, a.event_id, a.state, a.note, a.decision_note, a.pass_code, a.created_at, a.decided_at, a.press_id`

func scanAcc(r pgx.Row) (*AccreditationRow, error) {
	var a AccreditationRow
	err := r.Scan(&a.ID, &a.EventID, &a.State, &a.Note, &a.DecisionNote, &a.PassCode, &a.CreatedAt, &a.DecidedAt, &a.PressID)
	return &a, translate(err)
}

func AccreditationByID(ctx context.Context, tx pgx.Tx, id string, forUpdate bool) (*AccreditationRow, error) {
	q := `SELECT ` + accCols + ` FROM press_accreditation a WHERE a.id = $1`
	if forUpdate {
		q += ` FOR UPDATE OF a`
	}
	return scanAcc(tx.QueryRow(ctx, q, id))
}

func AccreditationFor(ctx context.Context, tx pgx.Tx, eventID, pressID string) (*AccreditationRow, error) {
	return scanAcc(tx.QueryRow(ctx, `SELECT `+accCols+` FROM press_accreditation a WHERE a.event_id = $1 AND a.press_id = $2 FOR UPDATE OF a`, eventID, pressID))
}

func InsertAccreditation(ctx context.Context, tx pgx.Tx, eventID, pressID, note string) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `INSERT INTO press_accreditation (event_id, press_id, note) VALUES ($1, $2, $3) RETURNING id`, eventID, pressID, note).Scan(&id)
	return id, translate(err)
}

// ReopenAccreditation asks again after a decline or a withdrawal.
func ReopenAccreditation(ctx context.Context, tx pgx.Tx, id, note string) error {
	_, err := tx.Exec(ctx, `UPDATE press_accreditation SET state = 'requested', note = $2, pass_code = NULL, decision_note = '', decided_by = NULL, decided_at = NULL,
		created_at = now() WHERE id = $1`, id, note)
	return err
}

// DecideAccreditation sets the state; an approval carries the pass.
func DecideAccreditation(ctx context.Context, tx pgx.Tx, id, state string, pass *string, by *string, note string) error {
	_, err := tx.Exec(ctx, `UPDATE press_accreditation SET state = $2, pass_code = $3, decided_by = $4, decision_note = $5, decided_at = now() WHERE id = $1`,
		id, state, pass, by, note)
	return err
}

// PassTaken reports whether a pass code is already issued.
func PassTaken(ctx context.Context, tx pgx.Tx, code string) (bool, error) {
	var ok bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM press_accreditation WHERE pass_code = $1)`, code).Scan(&ok)
	return ok, err
}

// AccreditationsOfEvent lists an event's requests with each journalist's outlet and badge; it reads other accounts' rows.
func AccreditationsOfEvent(ctx context.Context, tx pgx.Tx, eventID, state string, offset, limit int) ([]model.Accreditation, error) {
	var out []model.Accreditation
	err := Bypass(ctx, tx, func() error {
		rows, err := tx.Query(ctx, `SELECT `+accCols+` FROM press_accreditation a WHERE a.event_id = $1 AND ($2 = '' OR a.state = $2)
			ORDER BY a.created_at DESC, a.id OFFSET $3 LIMIT $4`, eventID, state, offset, limit)
		if err != nil {
			return err
		}
		list, err := collect(rows, scanAcc)
		if err != nil {
			return err
		}
		for _, a := range list {
			press, err := PressByAccount(ctx, tx, a.PressID)
			if err != nil {
				return err
			}
			press.Verification.EvidenceURL, press.Verification.EvidenceNote, press.Verification.DecisionNote = "", "", ""
			a.Press = press
			out = append(out, a.Accreditation)
		}
		return nil
	})
	return out, err
}

// MyAccreditations lists the journalist's requests and passes with the event of each.
func MyAccreditations(ctx context.Context, tx pgx.Tx, pressID, state string, offset, limit int) ([]model.Accreditation, error) {
	rows, err := tx.Query(ctx, `SELECT `+accCols+`, e.title, e.starts_at, e.ends_at, e.venue, cm.object_key
		FROM press_accreditation a JOIN event e ON e.id = a.event_id LEFT JOIN media cm ON cm.id = e.cover_media_id
		WHERE a.press_id = $1 AND ($2 = '' OR a.state = $2) AND e.status <> 'draft' AND NOT e.hidden_by_moderation
		ORDER BY e.starts_at DESC, a.id OFFSET $3 LIMIT $4`, pressID, state, offset, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.Accreditation, error) {
		var a AccreditationRow
		var e model.EventBrief
		var venue []byte
		if err := r.Scan(&a.ID, &a.EventID, &a.State, &a.Note, &a.DecisionNote, &a.PassCode, &a.CreatedAt, &a.DecidedAt, &a.PressID,
			&e.Title, &e.StartsAt, &e.EndsAt, &venue, &e.CoverKey); err != nil {
			return nil, err
		}
		e.ID = a.EventID
		if len(venue) > 0 {
			var v model.EventVenue
			if json.Unmarshal(venue, &v) == nil {
				e.Venue = &v
			}
		}
		a.Event = &e
		return &a.Accreditation, nil
	})
}

// ── Press kit ───────────────────────────────────────────────────────────

type KitRow struct {
	ID      string
	OwnerID string
	// DesignerID or EventID is the kit's subject; the other is nil.
	DesignerID, EventID *string
	Bio                 string
	Contact             model.PressContact
	Published           bool
	UpdatedAt           time.Time
}

// KitOf reads the kit of a designer (designerID) or an event (eventID); the other is "".
func KitOf(ctx context.Context, tx pgx.Tx, designerID, eventID string) (*KitRow, error) {
	var k KitRow
	err := tx.QueryRow(ctx, `SELECT id, owner_id, bio, contact_name, contact_email, contact_phone, published, updated_at FROM press_kit
		WHERE ($1 <> '' AND designer_id::text = $1) OR ($2 <> '' AND event_id::text = $2)`, designerID, eventID).
		Scan(&k.ID, &k.OwnerID, &k.Bio, &k.Contact.Name, &k.Contact.Email, &k.Contact.Phone, &k.Published, &k.UpdatedAt)
	return &k, translate(err)
}

type KitWrite struct {
	Bio       string
	Contact   model.PressContact
	Published bool
}

// SaveKit creates or replaces a kit's text; the owner is the account that controls it.
func SaveKit(ctx context.Context, tx pgx.Tx, ownerID string, designerID, eventID *string, w KitWrite) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `INSERT INTO press_kit (owner_id, designer_id, event_id, bio, contact_name, contact_email, contact_phone, published)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
		ON CONFLICT (`+kitConflict(designerID != nil)+`) DO UPDATE SET owner_id = EXCLUDED.owner_id, bio = EXCLUDED.bio, contact_name = EXCLUDED.contact_name,
			contact_email = EXCLUDED.contact_email, contact_phone = EXCLUDED.contact_phone, published = EXCLUDED.published, updated_at = now() RETURNING id`,
		ownerID, designerID, eventID, w.Bio, w.Contact.Name, w.Contact.Email, w.Contact.Phone, w.Published).Scan(&id)
	return id, translate(err)
}

func kitConflict(designer bool) string {
	if designer {
		return "designer_id"
	}
	return "event_id"
}

// KitImages lists the photos (kind photo) or the lookbook pages (kind lookbook) of a kit in the order they were added.
func KitImages(ctx context.Context, tx pgx.Tx, kitID, kind string) ([]model.PressKitImage, error) {
	rows, err := tx.Query(ctx, `SELECT i.id, i.caption, m.object_key FROM press_kit_image i JOIN media m ON m.id = i.media_id WHERE i.kit_id = $1 AND i.kind = $2
		ORDER BY i.created_at, i.id`, kitID, kind)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.PressKitImage, error) {
		var im model.PressKitImage
		return &im, r.Scan(&im.ID, &im.Caption, &im.MediaKey)
	})
}

func CountKitImages(ctx context.Context, tx pgx.Tx, kitID, kind string) (n int, err error) {
	err = tx.QueryRow(ctx, `SELECT count(*) FROM press_kit_image WHERE kit_id = $1 AND kind = $2`, kitID, kind).Scan(&n)
	return n, err
}

func InsertKitImage(ctx context.Context, tx pgx.Tx, kitID, mediaID, caption, kind string) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `INSERT INTO press_kit_image (kit_id, media_id, caption, kind) VALUES ($1, $2, $3, $4) RETURNING id`, kitID, mediaID, caption, kind).Scan(&id)
	return id, translate(err)
}

// DesignerSuspended reports whether the account behind a designer profile is suspended or held.
func DesignerSuspended(ctx context.Context, tx pgx.Tx, designerID string) (bool, error) {
	var off bool
	err := tx.QueryRow(ctx, `SELECT a.suspended_at IS NOT NULL OR a.parent_held IS TRUE FROM designer_profile d JOIN account a ON a.id = d.account_id WHERE d.id = $1`, designerID).Scan(&off)
	return off, translate(err)
}

// KitByID reads a kit by its id.
func KitByID(ctx context.Context, tx pgx.Tx, id string) (*KitRow, error) {
	var k KitRow
	err := tx.QueryRow(ctx, `SELECT id, owner_id, designer_id::text, event_id::text, bio, contact_name, contact_email, contact_phone, published, updated_at FROM press_kit WHERE id = $1`, id).
		Scan(&k.ID, &k.OwnerID, &k.DesignerID, &k.EventID, &k.Bio, &k.Contact.Name, &k.Contact.Email, &k.Contact.Phone, &k.Published, &k.UpdatedAt)
	return &k, translate(err)
}

// DeleteKitImage removes an image of the kit; true when there was one.
func DeleteKitImage(ctx context.Context, tx pgx.Tx, kitID, imageID string) (bool, error) {
	tag, err := tx.Exec(ctx, `DELETE FROM press_kit_image WHERE kit_id = $1 AND id = $2`, kitID, imageID)
	return tag.RowsAffected() > 0, err
}

// ── Press-only early replays ────────────────────────────────────────────

// OwnReplayPost reads a replay post of the designer; false when it is not theirs.
func OwnReplayPost(ctx context.Context, tx pgx.Tx, designerID, postID string) (bool, error) {
	var ok bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM post WHERE id = $1 AND designer_id = $2 AND kind = 'replay')`, postID, designerID).Scan(&ok)
	return ok, err
}

func SetPressUntil(ctx context.Context, tx pgx.Tx, postID string, until *time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE post SET press_until = $2 WHERE id = $1`, postID, until)
	return err
}

// PressReplays lists the replays still held for press.
func PressReplays(ctx context.Context, tx pgx.Tx, viewerID string, offset, limit int) ([]model.ReplayReel, error) {
	rows, err := tx.Query(ctx, `SELECT `+replayCols+replayFrom+` WHERE p.kind = 'replay' AND p.playback_state = 'ready' AND p.hidden_at IS NULL AND p.host_hidden_at IS NULL AND p.press_until > now()
			AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND NOT app_blocked(a.id, $1)
		ORDER BY p.created_at DESC, p.id OFFSET $2 LIMIT $3`, liveViewerArg(viewerID), offset, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, scanReplay)
}

// ── Wholesale ───────────────────────────────────────────────────────────

func WholesaleOf(ctx context.Context, tx pgx.Tx, designerID string) (*model.WholesaleTerms, error) {
	t := model.WholesaleTerms{MinOrderUnits: 1, LeadTimeDays: 30}
	err := tx.QueryRow(ctx, `SELECT enabled, min_order_units, min_order_minor, currency, lead_time_days, terms, updated_at FROM designer_wholesale WHERE designer_id = $1`, designerID).
		Scan(&t.Enabled, &t.MinOrderUnits, &t.MinOrderMinor, &t.Currency, &t.LeadTimeDays, &t.Terms, &t.UpdatedAt)
	if translate(err) == ErrNotFound {
		return &t, nil
	}
	return &t, err
}

func SaveWholesale(ctx context.Context, tx pgx.Tx, ownerID, designerID string, t model.WholesaleTerms) error {
	_, err := tx.Exec(ctx, `INSERT INTO designer_wholesale (designer_id, owner_id, enabled, min_order_units, min_order_minor, currency, lead_time_days, terms)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8) ON CONFLICT (designer_id) DO UPDATE SET enabled = EXCLUDED.enabled, min_order_units = EXCLUDED.min_order_units,
			min_order_minor = EXCLUDED.min_order_minor, currency = EXCLUDED.currency, lead_time_days = EXCLUDED.lead_time_days, terms = EXCLUDED.terms, updated_at = now()`,
		designerID, ownerID, t.Enabled, t.MinOrderUnits, t.MinOrderMinor, t.Currency, t.LeadTimeDays, t.Terms)
	return err
}

// OwnLookPost is whether the post is a look (image or reel) of the designer.
func OwnLookPost(ctx context.Context, tx pgx.Tx, designerID, postID string) (bool, error) {
	var ok bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM post WHERE id = $1 AND designer_id = $2 AND kind IN ('image', 'reel'))`, postID, designerID).Scan(&ok)
	return ok, err
}

func SavePostWholesale(ctx context.Context, tx pgx.Tx, ownerID, postID string, price int64, currency string, minUnits int, visible bool) error {
	_, err := tx.Exec(ctx, `INSERT INTO post_wholesale (post_id, owner_id, price_minor, currency, min_units, visible) VALUES ($1, $2, $3, $4, $5, $6)
		ON CONFLICT (post_id) DO UPDATE SET price_minor = EXCLUDED.price_minor, currency = EXCLUDED.currency, min_units = EXCLUDED.min_units, visible = EXCLUDED.visible, updated_at = now()`,
		postID, ownerID, price, currency, minUnits, visible)
	return err
}

func DeletePostWholesale(ctx context.Context, tx pgx.Tx, ownerID, postID string) (bool, error) {
	tag, err := tx.Exec(ctx, `DELETE FROM post_wholesale WHERE post_id = $1 AND owner_id = $2`, postID, ownerID)
	return tag.RowsAffected() > 0, err
}

// WholesaleLooks lists the looks a designer offers wholesale; all of them for the designer, the visible ones for a buyer.
func WholesaleLooks(ctx context.Context, tx pgx.Tx, designerID string, all bool, offset, limit int) ([]model.WholesaleLook, error) {
	rows, err := tx.Query(ctx, `SELECT p.id, p.caption, (SELECT object_key FROM post_media m WHERE m.post_id = p.id ORDER BY position LIMIT 1),
			w.price_minor, w.currency, w.min_units, w.visible
		FROM post_wholesale w JOIN post p ON p.id = w.post_id
		WHERE p.designer_id = $1 AND p.hidden_at IS NULL AND ($2 OR w.visible) ORDER BY p.created_at DESC, p.id OFFSET $3 LIMIT $4`, designerID, all, offset, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.WholesaleLook, error) {
		var l model.WholesaleLook
		return &l, r.Scan(&l.PostID, &l.Caption, &l.ImageKey, &l.PriceMinor, &l.Currency, &l.MinUnits, &l.Visible)
	})
}

// ── Wholesale inquiries ─────────────────────────────────────────────────

type InquiryRow struct {
	model.WholesaleInquiry
	BuyerID, DesignerAccount, DesignerID string
}

const inquiryCols = `i.id, i.subject, i.state, i.created_at, i.last_message_at, i.buyer_id, i.designer_account, i.designer_id,
	coalesce(b.store_name, ''), coalesce(b.status, 'unverified'), coalesce((SELECT body FROM wholesale_message m WHERE m.inquiry_id = i.id ORDER BY m.created_at DESC, m.id DESC LIMIT 1), '')`

const inquiryFrom = ` FROM wholesale_inquiry i LEFT JOIN buyer_profile b ON b.account_id = i.buyer_id`

func scanInquiry(r pgx.Row) (*InquiryRow, error) {
	var i InquiryRow
	err := r.Scan(&i.ID, &i.Subject, &i.State, &i.CreatedAt, &i.LastMessageAt, &i.BuyerID, &i.DesignerAccount, &i.DesignerID,
		&i.StoreName, &i.BuyerStatus, &i.LastMessage)
	return &i, translate(err)
}

func InquiryByID(ctx context.Context, tx pgx.Tx, id string, forUpdate bool) (*InquiryRow, error) {
	q := `SELECT ` + inquiryCols + inquiryFrom + ` WHERE i.id = $1`
	if forUpdate {
		q += ` FOR UPDATE OF i`
	}
	return scanInquiry(tx.QueryRow(ctx, q, id))
}

func InsertInquiry(ctx context.Context, tx pgx.Tx, buyerID, designerID, designerAccount, subject string) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `INSERT INTO wholesale_inquiry (buyer_id, designer_id, designer_account, subject) VALUES ($1, $2, $3, $4) RETURNING id`,
		buyerID, designerID, designerAccount, subject).Scan(&id)
	return id, translate(err)
}

func CountOpenInquiries(ctx context.Context, tx pgx.Tx, buyerID, designerID string) (n int, err error) {
	err = tx.QueryRow(ctx, `SELECT count(*) FROM wholesale_inquiry WHERE buyer_id = $1 AND designer_id = $2 AND state = 'open'`, buyerID, designerID).Scan(&n)
	return n, err
}

func InsertWholesaleMessage(ctx context.Context, tx pgx.Tx, inquiryID, senderID, body string, quote *model.WholesaleQuote, postIDs []string) (*model.WholesaleMessage, error) {
	var q []byte
	if quote != nil {
		q, _ = json.Marshal(quote)
	}
	if postIDs == nil {
		postIDs = []string{}
	}
	var m model.WholesaleMessage
	var raw []byte
	err := tx.QueryRow(ctx, `WITH m AS (INSERT INTO wholesale_message (inquiry_id, sender_id, body, quote, post_ids) VALUES ($1, $2, $3, $4, $5::uuid[]) RETURNING *),
		t AS (UPDATE wholesale_inquiry SET last_message_at = (SELECT created_at FROM m) WHERE id = $1)
		SELECT id, sender_id, body, quote, post_ids::text[], created_at FROM m`, inquiryID, senderID, body, q, postIDs).
		Scan(&m.ID, &m.SenderID, &m.Body, &raw, &m.PostIDs, &m.CreatedAt)
	if len(raw) > 0 {
		m.Quote = new(model.WholesaleQuote)
		_ = json.Unmarshal(raw, m.Quote)
	}
	return &m, translate(err)
}

func WholesaleMessages(ctx context.Context, tx pgx.Tx, inquiryID string) ([]model.WholesaleMessage, error) {
	rows, err := tx.Query(ctx, `SELECT id, sender_id, body, quote, post_ids::text[], created_at FROM wholesale_message WHERE inquiry_id = $1 ORDER BY created_at, id`, inquiryID)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.WholesaleMessage, error) {
		var m model.WholesaleMessage
		var raw []byte
		if err := r.Scan(&m.ID, &m.SenderID, &m.Body, &raw, &m.PostIDs, &m.CreatedAt); err != nil {
			return nil, err
		}
		if len(raw) > 0 {
			m.Quote = new(model.WholesaleQuote)
			_ = json.Unmarshal(raw, m.Quote)
		}
		return &m, nil
	})
}

func CloseInquiry(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `UPDATE wholesale_inquiry SET state = 'closed' WHERE id = $1`, id)
	return err
}

// InquiriesOf lists the inquiries the account is a party to, newest activity first.
func InquiriesOf(ctx context.Context, tx pgx.Tx, accountID, state string, offset, limit int) ([]InquiryRow, error) {
	rows, err := tx.Query(ctx, `SELECT `+inquiryCols+inquiryFrom+` WHERE (i.buyer_id = $1 OR i.designer_account = $1) AND ($2 = '' OR i.state = $2)
		ORDER BY i.last_message_at DESC, i.id OFFSET $3 LIMIT $4`, accountID, state, offset, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, scanInquiry)
}
