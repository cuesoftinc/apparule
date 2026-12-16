package repository

import (
	"context"
	"encoding/json"
	"errors"
	"slices"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// Principal is everything authorization needs about the caller, resolved
// once per request (engineering.md §2).
type Principal struct {
	AccountID       string
	Email           string
	Username        string
	IsStaff         bool
	Suspended       bool
	DeletionPending bool
	WorkspaceID     string
	SelfCustomerID  string
	DesignerID      *string
	KYCVerified     bool
	// AgeBand is "13_17", "18_plus" or "" until the account answers (D72, FX-9).
	AgeBand string
	// ParentConsent is the 13 to 17 account's approval state: "pending",
	// "approved", "declined", or "" for an account that needs none.
	ParentConsent string
	// MessagingRestrictedUntil and LiveSuspendedUntil are the staff and strike
	// limits of flows/trust-safety.md; nil when none is running.
	MessagingRestrictedUntil *time.Time
	LiveSuspendedUntil       *time.Time
	// ReviewAccount is the one account a store reviewer signs in with
	// (account.review_account): never staff, never linked, never paid out.
	ReviewAccount bool
	// Roles are the extra roles the account holds: "organiser" and "model".
	Roles []string
}

// IsOrganiser reports the organiser role.
func (p *Principal) IsOrganiser() bool { return slices.Contains(p.Roles, RoleOrganiser) }

// IsModel reports the model role.
func (p *Principal) IsModel() bool { return slices.Contains(p.Roles, RoleModel) }

// Minor reports whether the 13_17 rules apply: a declared minor and an account
// that has not answered are held to them (D72).
func (p *Principal) Minor() bool { return p.AgeBand != AgeBand18Plus }

// AwaitingParent reports a held account: 13 to 17 and no parent or guardian
// has approved it (waiting, declined or expired). It reaches only its Parent
// Approval screen, and account.parent_held hides it from everyone else. A
// missing state is held too, so the hold fails closed.
func (p *Principal) AwaitingParent() bool {
	return p.AgeBand == AgeBand13to17 && p.ParentConsent != ParentConsentApproved
}

// MessagingRestricted reports a running restrict_messaging action at now.
func (p *Principal) MessagingRestricted(now time.Time) bool {
	return p.MessagingRestrictedUntil != nil && p.MessagingRestrictedUntil.After(now)
}

// LiveSuspended reports a running hosting suspension at now.
func (p *Principal) LiveSuspended(now time.Time) bool {
	return p.LiveSuspendedUntil != nil && p.LiveSuspendedUntil.After(now)
}

const (
	AgeBand13to17 = "13_17"
	AgeBand18Plus = "18_plus"

	RoleOrganiser = "organiser"
	RoleModel     = "model"
)

// FindAccountBySub returns the account id for a Google subject.
func FindAccountBySub(ctx context.Context, tx pgx.Tx, sub string) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `SELECT id FROM account WHERE google_sub = $1`, sub).Scan(&id)
	return id, translate(err)
}

// FindAccountByEmail returns the account id for an email (case-insensitive);
// the unique index on lower(email) makes the match exact.
func FindAccountByEmail(ctx context.Context, tx pgx.Tx, email string) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `SELECT id FROM account WHERE lower(email) = lower($1)`, email).Scan(&id)
	return id, translate(err)
}

// SetStaff sets is_staff on the account with this email (any case) and returns
// its id, and whether the flag changed.
func SetStaff(ctx context.Context, tx pgx.Tx, email string, staff bool) (string, bool, error) {
	TouchAuthAll(tx)
	id, err := FindAccountByEmail(ctx, tx, email)
	if err != nil {
		return "", false, err
	}
	tag, err := tx.Exec(ctx, `UPDATE account SET is_staff = $2 WHERE id = $1 AND is_staff <> $2`, id, staff)
	return id, tag.RowsAffected() > 0, translate(err)
}

// BindGoogleSub links an existing account to the Google subject that proved its email.
func BindGoogleSub(ctx context.Context, tx pgx.Tx, accountID, sub string) error {
	_, err := tx.Exec(ctx, `UPDATE account SET google_sub = $2 WHERE id = $1`, accountID, sub)
	return translate(err)
}

// FindAccountByAppleSub returns the account id for an Apple subject.
func FindAccountByAppleSub(ctx context.Context, tx pgx.Tx, sub string) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `SELECT id FROM account WHERE apple_sub = $1`, sub).Scan(&id)
	return id, translate(err)
}

// BindAppleSub links an existing account to the Apple subject that proved its
// email. An account already linked to another Apple subject is ErrConflict.
func BindAppleSub(ctx context.Context, tx pgx.Tx, accountID, sub string) error {
	tag, err := tx.Exec(ctx, `UPDATE account SET apple_sub = $2 WHERE id = $1 AND (apple_sub IS NULL OR apple_sub = $2)`, accountID, sub)
	if err != nil {
		return translate(err)
	}
	if tag.RowsAffected() == 0 {
		return ErrConflict
	}
	return nil
}

// SetAppleRefresh stores the sealed Apple refresh token kept for revocation.
func SetAppleRefresh(ctx context.Context, tx pgx.Tx, accountID string, sealed []byte) error {
	_, err := tx.Exec(ctx, `UPDATE account SET apple_refresh_ciphertext = $2 WHERE id = $1`, accountID, sealed)
	return translate(err)
}

// ClearAppleRefresh drops the sealed token once Apple revoked it, unless a
// newer sign-in stored a different one meanwhile.
func ClearAppleRefresh(ctx context.Context, tx pgx.Tx, accountID string, sealed []byte) error {
	_, err := tx.Exec(ctx, `UPDATE account SET apple_refresh_ciphertext = NULL WHERE id = $1 AND apple_refresh_ciphertext = $2`, accountID, sealed)
	return translate(err)
}

// SessionState is what a session token is checked against on every request.
type SessionState struct {
	Epoch           int64
	Suspended       bool
	DeletionPending bool
	Revoked         bool // the token's own session was logged out (ReadSession only)
}

// GetSessionState reads the account's session epoch and suspension. A seeded
// account (seed_set) always reads as suspended, so no session is ever issued
// or accepted for it.
func GetSessionState(ctx context.Context, tx pgx.Tx, accountID string) (SessionState, error) {
	return scanSessionState(tx.QueryRow(ctx, sessionStateSQL, accountID))
}

const sessionStateSQL = `SELECT session_epoch, suspended_at, deletion_state, seed_set IS NOT NULL FROM account WHERE id = $1`

func scanSessionState(row pgx.Row) (SessionState, error) {
	var s SessionState
	var suspended *time.Time
	var deletion string
	var seeded bool
	err := row.Scan(&s.Epoch, &suspended, &deletion, &seeded)
	s.Suspended = suspended != nil || seeded
	s.DeletionPending = deletion == "deletion_pending"
	return s, translate(err)
}

// ReadSession is GetSessionState and LoadPrincipal in one round trip, for the check every request makes: the account's session
// state and the principal it signs in as; ErrNotFound when the account is gone.
func ReadSession(ctx context.Context, db *DB, accountID, jti string) (SessionState, *Principal, error) {
	var state SessionState
	var p *Principal
	err := db.AsSystemPipelined(ctx, func(b *pgx.Batch) {
		b.Queue(sessionStateSQL, accountID)
		b.Queue(principalSQL, accountID)
		b.Queue(rolesSQL, accountID)
		b.Queue(`SELECT EXISTS (SELECT 1 FROM revoked_session WHERE jti = $1)`, jti)
	}, func(br pgx.BatchResults) (err error) {
		if state, err = scanSessionState(br.QueryRow()); err != nil {
			return err
		}
		if p, err = scanPrincipal(br.QueryRow(), accountID); err != nil {
			return err
		}
		rows, err := br.Query()
		if err != nil {
			return err
		}
		if p.Roles, err = scanIDs(rows); err != nil {
			return err
		}
		return translate(br.QueryRow().Scan(&state.Revoked))
	})
	return state, p, err
}

// BumpSessionEpoch invalidates every session token issued for the account.
func BumpSessionEpoch(ctx context.Context, tx pgx.Tx, accountID string) error {
	TouchAuth(tx, accountID)
	_, err := tx.Exec(ctx, `UPDATE account SET session_epoch = session_epoch + 1 WHERE id = $1`, accountID)
	return translate(err)
}

// SessionTokenRevoked reports whether the token id was logged out.
func SessionTokenRevoked(ctx context.Context, tx pgx.Tx, jti string) (bool, error) {
	var gone bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM revoked_session WHERE jti = $1)`, jti).Scan(&gone)
	return gone, translate(err)
}

// RevokeSessionToken ends one session: the token id is refused until the token
// can no longer parse (expires is its expiry plus the parser's leeway). Lapsed rows are dropped on the way.
func RevokeSessionToken(ctx context.Context, tx pgx.Tx, accountID, jti string, expires, now time.Time) error {
	TouchAuth(tx, accountID)
	if _, err := tx.Exec(ctx, `DELETE FROM revoked_session WHERE expires_at < $1`, now); err != nil {
		return translate(err)
	}
	_, err := tx.Exec(ctx, `INSERT INTO revoked_session (jti, expires_at) VALUES ($1, $2) ON CONFLICT DO NOTHING`, jti, expires)
	return translate(err)
}

// BumpSessionEpochFrom invalidates the account's sessions only while its epoch
// is still epoch, and reports whether it did: a token from an earlier epoch has
// already been revoked and must not end the sessions issued after it.
func BumpSessionEpochFrom(ctx context.Context, tx pgx.Tx, accountID string, epoch int64) (bool, error) {
	TouchAuth(tx, accountID)
	tag, err := tx.Exec(ctx, `UPDATE account SET session_epoch = session_epoch + 1 WHERE id = $1 AND session_epoch = $2`, accountID, epoch)
	return tag.RowsAffected() == 1, translate(err)
}

// NewAccount is a first sign-in. A blank GoogleSub, AppleSub or Email is
// stored as NULL: an account made by an email code or by Apple has no Google
// subject, and an Apple account whose address Apple did not vouch for as a
// real mailbox has no email.
type NewAccount struct {
	GoogleSub   string
	AppleSub    string
	Email       string
	Phone       string
	Username    string
	DisplayName string
	AvatarURL   *string
}

// CreateAccount inserts the account with its personal workspace and self
// customer (data-model.md §6.1). A racing first sign-in loses on the
// google_sub, apple_sub or email constraint and returns ErrConflict (flows/auth.md §6).
func CreateAccount(ctx context.Context, tx pgx.Tx, a NewAccount) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `INSERT INTO account (google_sub, apple_sub, email, phone, username, display_name, avatar_url)
		VALUES (nullif($1, ''), nullif($2, ''), nullif($3, ''), nullif($7, ''), $4, $5, $6) RETURNING id`,
		a.GoogleSub, a.AppleSub, a.Email, a.Username, a.DisplayName, a.AvatarURL, a.Phone).Scan(&id)
	if err != nil {
		return "", translate(err)
	}
	var ws string
	if err := tx.QueryRow(ctx, `INSERT INTO workspace (name) VALUES ($1) RETURNING id`, a.DisplayName).Scan(&ws); err != nil {
		return "", err
	}
	if _, err := tx.Exec(ctx, `INSERT INTO workspace_member (workspace_id, account_id, role) VALUES ($1, $2, 'owner')`, ws, id); err != nil {
		return "", err
	}
	if _, err := tx.Exec(ctx, `INSERT INTO customer (workspace_id, account_id, kind, display_name) VALUES ($1, $2, 'self', $3)`,
		ws, id, a.DisplayName); err != nil {
		return "", err
	}
	return id, nil
}

// UsernameTaken reports whether a username is in use (case-insensitive).
func UsernameTaken(ctx context.Context, tx pgx.Tx, username string) (bool, error) {
	var taken bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM account WHERE lower(username) = lower($1))`, username).Scan(&taken)
	return taken, err
}

// LoadPrincipal reads the caller's authorization facts.
func LoadPrincipal(ctx context.Context, tx pgx.Tx, accountID string) (*Principal, error) {
	p, err := scanPrincipal(tx.QueryRow(ctx, principalSQL, accountID), accountID)
	if err != nil {
		return nil, err
	}
	if p.Roles, err = RolesOf(ctx, tx, accountID); err != nil {
		return nil, err
	}
	return p, nil
}

const principalSQL = `SELECT coalesce(a.email, ''), a.username, a.is_staff, a.suspended_at, a.deletion_state,
			c.workspace_id, c.id, d.id, coalesce(d.kyc_state = 'verified', false),
			coalesce(a.age_band, ''), coalesce(a.parent_consent_state, ''), a.messaging_restricted_until, a.live_suspended_until, a.review_account
		FROM account a
		JOIN customer c ON c.account_id = a.id AND c.kind = 'self'
		LEFT JOIN designer_profile d ON d.account_id = a.id AND d.kind = 'designer'
		WHERE a.id = $1`

func scanPrincipal(row pgx.Row, accountID string) (*Principal, error) {
	p := &Principal{AccountID: accountID}
	var suspended *time.Time
	var deletion string
	err := row.Scan(&p.Email, &p.Username, &p.IsStaff, &suspended, &deletion, &p.WorkspaceID, &p.SelfCustomerID, &p.DesignerID, &p.KYCVerified,
		&p.AgeBand, &p.ParentConsent, &p.MessagingRestrictedUntil, &p.LiveSuspendedUntil, &p.ReviewAccount)
	if err != nil {
		return nil, translate(err)
	}
	p.Suspended = suspended != nil
	p.DeletionPending = deletion == "deletion_pending"
	return p, nil
}

// RolesOf lists the account's organiser and model roles, sorted.
func RolesOf(ctx context.Context, tx pgx.Tx, accountID string) ([]string, error) {
	return ids(ctx, tx, rolesSQL, accountID)
}

const rolesSQL = `SELECT role FROM account_role WHERE account_id = $1 ORDER BY role`

func scanIDs(rows pgx.Rows) ([]string, error) {
	return collect(rows, func(r pgx.Row) (*string, error) {
		var s string
		return &s, r.Scan(&s)
	})
}

// SetRole adds or removes a role; adding one the account holds is fine.
func SetRole(ctx context.Context, tx pgx.Tx, accountID, role string, on bool) error {
	TouchAuth(tx, accountID)
	if on {
		_, err := tx.Exec(ctx, `INSERT INTO account_role (account_id, role) VALUES ($1, $2) ON CONFLICT DO NOTHING`, accountID, role)
		return err
	}
	_, err := tx.Exec(ctx, `DELETE FROM account_role WHERE account_id = $1 AND role = $2`, accountID, role)
	return err
}

// GetAccount reads the caller's own account (GET /me).
func GetAccount(ctx context.Context, tx pgx.Tx, accountID string) (*model.Account, error) {
	a, err := scanAccount(tx.QueryRow(ctx, accountSQL, accountID))
	if err != nil {
		return nil, err
	}
	if a.designerID != nil {
		if a.Designer.PausedAt, err = DesignerPausedAt(ctx, tx, *a.designerID); err != nil {
			return nil, err
		}
	}
	if a.Consent, err = ListConsent(ctx, tx, accountID); err != nil {
		return nil, err
	}
	if a.PrivacyPrefs.ModelTraining, err = ModelTrainingConsented(ctx, tx, accountID); err != nil {
		return nil, err
	}
	if a.Roles, err = RolesOf(ctx, tx, accountID); err != nil {
		return nil, err
	}
	if err := a.finish(ctx, tx, accountID); err != nil {
		return nil, err
	}
	return &a.Account, nil
}

// ReadAccount is GetAccount in one round trip (two for a 13 to 17 account, whose parent's consent is read after): the answer
// to GET /me.
func ReadAccount(ctx context.Context, db *DB, accountID string) (*model.Account, error) {
	var a *readAccount
	err := db.AsAccountPipelined(ctx, accountID, func(b *pgx.Batch) {
		b.Queue(accountSQL, accountID)
		b.Queue(designerPausedByAccountSQL, accountID)
		b.Queue(consentListSQL, accountID)
		b.Queue(modelTrainingSQL, accountID, ModelTrainingDocument, AgeBand18Plus)
		b.Queue(rolesSQL, accountID)
	}, func(br pgx.BatchResults) (err error) {
		if a, err = scanAccount(br.QueryRow()); err != nil {
			return err
		}
		if err = br.QueryRow().Scan(&a.Designer.PausedAt); err != nil {
			return err
		}
		rows, err := br.Query()
		if err != nil {
			return err
		}
		if a.Consent, err = scanConsents(rows); err != nil {
			return err
		}
		if err = br.QueryRow().Scan(&a.PrivacyPrefs.ModelTraining); err != nil {
			return err
		}
		if rows, err = br.Query(); err != nil {
			return err
		}
		a.Roles, err = scanIDs(rows)
		return err
	})
	if err != nil {
		return nil, err
	}
	if a.AgeBand != nil && *a.AgeBand == AgeBand13to17 {
		if err := db.AsAccount(ctx, accountID, func(tx pgx.Tx) error { return a.finish(ctx, tx, accountID) }); err != nil {
			return nil, err
		}
	}
	return &a.Account, nil
}

// A designer's name and bio are the designer profile's: the ones their profile, posts and search show.
const accountSQL = `SELECT a.id, coalesce(a.google_sub, ''), coalesce(a.email, ''), a.username, coalesce(d.display_name, a.display_name), a.avatar_url,
			a.profile_location, a.deletion_state, a.is_staff, c.measurement_template, a.notification_prefs, a.created_at,
			d.id, d.kyc_state, a.apple_sub IS NOT NULL, a.age_band, coalesce(d.bio, a.bio), a.privacy_prefs,
			CASE WHEN a.messaging_restricted_until > now() THEN a.messaging_restricted_until END, a.review_account, coalesce(a.body_choice, c.measurement_template, 'neutral'), a.body_choice IS NOT NULL, a.body_choice IS NOT NULL OR a.body_step_skipped_at IS NOT NULL, a.language, a.measurement_unit
		FROM account a
		JOIN customer c ON c.account_id = a.id AND c.kind = 'self'
		LEFT JOIN designer_profile d ON d.account_id = a.id AND d.kind = 'designer'
		WHERE a.id = $1`

// readAccount is an account read in two steps: its own row first, the rows of other tables next, and finish for the teen's parent consent.
type readAccount struct {
	model.Account
	designerID *string
}

func scanAccount(row pgx.Row) (*readAccount, error) {
	var a readAccount
	var location, prefs, privacy []byte
	var kyc *string
	var hasApple, review bool
	err := row.Scan(&a.ID, &a.GoogleSub, &a.Email, &a.Username, &a.DisplayName, &a.AvatarURL, &location, &a.DeletionState,
		&a.IsStaff, &a.MeasurementTemplate, &prefs, &a.CreatedAt, &a.designerID, &kyc, &hasApple, &a.AgeBand, &a.Bio, &privacy, &a.MessagingRestrictedUntil, &review, &a.BodyChoice, &a.BodyChosen, &a.BodyStepDone, &a.Language, &a.MeasurementUnit)
	if err != nil {
		return nil, translate(err)
	}
	a.SignInMethod = model.SignInMethodFor(a.GoogleSub, hasApple)
	if len(location) > 0 {
		a.ProfileLocation = &model.Location{}
		_ = json.Unmarshal(location, a.ProfileLocation)
	}
	_ = json.Unmarshal(prefs, &a.NotificationPrefs)
	_ = json.Unmarshal(privacy, &a.PrivacyPrefs)
	a.Designer = model.DesignerFlags{Enabled: a.designerID != nil, KYCComplete: kyc != nil && *kyc == "verified", PayoutsAvailable: !review}
	return &a, nil
}

// finish reads what only a 13 to 17 account has: the parent's consent.
func (a *readAccount) finish(ctx context.Context, tx pgx.Tx, accountID string) (err error) {
	if a.AgeBand != nil && *a.AgeBand == AgeBand13to17 {
		a.ParentConsent, err = parentConsentOf(ctx, tx, accountID)
	}
	return err
}

// parentConsentOf is GET /me's parent_consent for a 13 to 17 account. It
// reads the request whose link still works when there is one, so a link that
// was replaced, used or ran out never shows as waiting.
func parentConsentOf(ctx context.Context, tx pgx.Tx, accountID string) (*model.ParentConsent, error) {
	state, err := ParentConsentStateOf(ctx, tx, accountID)
	if err != nil {
		return nil, err
	}
	if state == "" {
		state = ParentConsentPending
	}
	out := &model.ParentConsent{State: state}
	if state == ParentConsentApproved {
		if out.AgreedVersions, err = ParentAgreedVersions(ctx, tx, accountID); err != nil {
			return nil, err
		}
	}
	req, err := CurrentConsentRequest(ctx, tx, accountID)
	switch {
	case errors.Is(err, ErrNotFound):
		return out, nil
	case err != nil:
		return nil, err
	}
	out.SentAt = req.SentAt
	if req.ParentEmail != "" {
		// Blank once forgotten (ForgetConsentAddresses): nothing to show.
		out.ParentEmail = &req.ParentEmail
	}
	if req.ParentName != "" {
		out.ParentName = &req.ParentName
	}
	if declined, err := DeclinedConsentEmail(ctx, tx, accountID); err != nil {
		return nil, err
	} else if declined != "" {
		out.DeclinedBy = &declined
	}
	if req.Decision == nil || *req.Decision == "expired" || *req.Decision == "replaced" {
		out.ExpiresAt = &req.ExpiresAt
		out.Expired = req.Decision != nil || !req.ExpiresAt.After(time.Now())
	}
	return out, nil
}

// ListConsent returns the latest record per document.
func ListConsent(ctx context.Context, tx pgx.Tx, accountID string) ([]model.Consent, error) {
	rows, err := tx.Query(ctx, consentListSQL, accountID)
	if err != nil {
		return nil, err
	}
	return scanConsents(rows)
}

const consentListSQL = `SELECT DISTINCT ON (document) document, version, granted, accepted_at FROM consent_record
		WHERE account_id = $1 ORDER BY document, seq DESC`

func scanConsents(rows pgx.Rows) ([]model.Consent, error) {
	return collect(rows, func(r pgx.Row) (*model.Consent, error) {
		var c model.Consent
		return &c, r.Scan(&c.Document, &c.Version, &c.Granted, &c.AcceptedAt)
	})
}

// RecordConsent adds a record; a withdrawal is a record with granted false.
func RecordConsent(ctx context.Context, tx pgx.Tx, accountID, document, version string, granted bool) (*model.Consent, error) {
	var c model.Consent
	err := tx.QueryRow(ctx, `INSERT INTO consent_record (account_id, document, version, granted) VALUES ($1, $2, $3, $4)
		RETURNING document, version, granted, accepted_at`, accountID, document, version, granted).
		Scan(&c.Document, &c.Version, &c.Granted, &c.AcceptedAt)
	return &c, err
}

// ModelTrainingDocument is the consent document for tuning the measurement model.
const ModelTrainingDocument = "model_training"

// ModelTrainingConsented reports whether the account's latest model_training
// record is a grant; no record is no consent.
func ModelTrainingConsented(ctx context.Context, tx pgx.Tx, accountID string) (bool, error) {
	var granted bool
	err := tx.QueryRow(ctx, modelTrainingSQL, accountID, ModelTrainingDocument, AgeBand18Plus).Scan(&granted)
	return granted, err
}

const modelTrainingSQL = `SELECT coalesce((SELECT c.granted FROM consent_record c JOIN account a ON a.id = c.account_id
		WHERE c.account_id = $1 AND c.document = $2 AND a.age_band = $3
		ORDER BY c.seq DESC LIMIT 1), false)`

// SessionSubject is the account a session is about: the owner of a personal
// vault, or the account a shared client entry points at. A client with no
// account has none ("").
func SessionSubject(ctx context.Context, tx pgx.Tx, customerID string) (string, error) {
	var id *string
	err := tx.QueryRow(ctx, `SELECT coalesce(account_id, source_account_id)::text FROM customer WHERE id = $1`, customerID).Scan(&id)
	if err != nil || id == nil {
		return "", translate(err)
	}
	return *id, nil
}

// DeleteTrainingForSessions removes the set's copies of the sessions and
// returns their object keys.
func DeleteTrainingForSessions(ctx context.Context, tx pgx.Tx, sessionIDs []string) ([]string, error) {
	return trainingKeys(ctx, tx, `DELETE FROM training_item WHERE session_id = ANY($1::uuid[]) RETURNING object_key`, sessionIDs)
}

// DeleteTrainingForCustomer removes the set's copies of every session of a
// customer entry and returns their object keys.
func DeleteTrainingForCustomer(ctx context.Context, tx pgx.Tx, customerID string) ([]string, error) {
	return trainingKeys(ctx, tx, `DELETE FROM training_item WHERE session_id IN (SELECT id FROM measurement_session WHERE customer_id = $1) RETURNING object_key`, customerID)
}

func trainingKeys(ctx context.Context, tx pgx.Tx, q string, arg any) ([]string, error) {
	rows, err := tx.Query(ctx, q, arg)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var keys []string
	for rows.Next() {
		var k string
		if err := rows.Scan(&k); err != nil {
			return nil, err
		}
		keys = append(keys, k)
	}
	return keys, rows.Err()
}

// TrainingItem is a capture image copied into the training set.
type TrainingItem struct {
	SessionID, Pose, Key string
}

// AddTrainingItems puts the copies in the set; a session already in it keeps
// the copy it has.
func AddTrainingItems(ctx context.Context, tx pgx.Tx, accountID string, items []TrainingItem) error {
	for _, it := range items {
		if _, err := tx.Exec(ctx, `INSERT INTO training_item (account_id, session_id, pose, object_key) VALUES ($1, $2, $3, $4)
			ON CONFLICT (session_id, pose) DO NOTHING`, accountID, it.SessionID, it.Pose, it.Key); err != nil {
			return err
		}
	}
	return nil
}

// DropWithdrawnTraining removes the set's copies of every account whose latest
// model_training record is not a grant, and returns their object keys.
func DropWithdrawnTraining(ctx context.Context, tx pgx.Tx) ([]string, error) {
	return trainingKeys(ctx, tx, `DELETE FROM training_item t WHERE NOT coalesce((SELECT c.granted FROM consent_record c JOIN account a ON a.id = c.account_id
		WHERE c.account_id = t.account_id AND c.document = $1 AND a.age_band = '18_plus'
		ORDER BY c.seq DESC LIMIT 1), false) RETURNING t.object_key`, ModelTrainingDocument)
}

// TrainingItemExists reports whether the set still holds the copy.
func TrainingItemExists(ctx context.Context, tx pgx.Tx, sessionID, pose string) (bool, error) {
	var ok bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM training_item WHERE session_id = $1 AND pose = $2)`, sessionID, pose).Scan(&ok)
	return ok, err
}

// AccountPatch is a partial update of the caller's own account.
type AccountPatch struct {
	Username            *string
	DisplayName         *string
	Bio                 *string
	ProfileLocation     **model.Location
	NotificationPrefs   *model.NotificationPrefs
	PrivacyPrefs        *model.PrivacyPrefs
	MeasurementTemplate *string
	BodyChoice          *string
	// SkipBodyStep records that the account skipped the body step; the body stays unchosen.
	SkipBodyStep    bool
	Language        *string
	MeasurementUnit *string
	// AvatarKey is the stored photo's object key; a pointer to nil clears it.
	AvatarKey **string
}

func UpdateAccount(ctx context.Context, tx pgx.Tx, accountID string, p AccountPatch) error {
	TouchAuth(tx, accountID)
	if p.Username != nil {
		if _, err := tx.Exec(ctx, `UPDATE account SET username = $2, username_changed_at = now() WHERE id = $1`, accountID, *p.Username); err != nil {
			return translate(err)
		}
	}
	// A designer's profile carries the name and bio everyone else reads, so both rows change together.
	if p.DisplayName != nil {
		if _, err := tx.Exec(ctx, `UPDATE account SET display_name = $2 WHERE id = $1`, accountID, *p.DisplayName); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE designer_profile SET display_name = $2 WHERE account_id = $1`, accountID, *p.DisplayName); err != nil {
			return err
		}
	}
	if p.Bio != nil {
		if _, err := tx.Exec(ctx, `UPDATE account SET bio = $2 WHERE id = $1`, accountID, *p.Bio); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE designer_profile SET bio = $2 WHERE account_id = $1`, accountID, *p.Bio); err != nil {
			return err
		}
	}
	if p.ProfileLocation != nil {
		if _, err := tx.Exec(ctx, `UPDATE account SET profile_location = $2 WHERE id = $1`, accountID, jsonOrNil(*p.ProfileLocation)); err != nil {
			return err
		}
	}
	if p.NotificationPrefs != nil {
		if _, err := tx.Exec(ctx, `UPDATE account SET notification_prefs = $2 WHERE id = $1`, accountID, mustJSON(p.NotificationPrefs)); err != nil {
			return err
		}
	}
	if p.PrivacyPrefs != nil {
		// Model training lives in the consent records, not in this column.
		stored := *p.PrivacyPrefs
		stored.ModelTraining = false
		if _, err := tx.Exec(ctx, `UPDATE account SET privacy_prefs = $2 WHERE id = $1`, accountID, mustJSON(&stored)); err != nil {
			return err
		}
	}
	if p.AvatarKey != nil {
		if _, err := tx.Exec(ctx, `UPDATE account SET avatar_url = $2 WHERE id = $1`, accountID, *p.AvatarKey); err != nil {
			return err
		}
	}
	if p.MeasurementTemplate != nil {
		if _, err := tx.Exec(ctx, `UPDATE customer SET measurement_template = $2 WHERE account_id = $1 AND kind = 'self'`,
			accountID, *p.MeasurementTemplate); err != nil {
			return err
		}
	}
	if p.Language != nil {
		if _, err := tx.Exec(ctx, `UPDATE account SET language = $2 WHERE id = $1`, accountID, *p.Language); err != nil {
			return err
		}
	}
	if p.MeasurementUnit != nil {
		if _, err := tx.Exec(ctx, `UPDATE account SET measurement_unit = $2 WHERE id = $1`, accountID, *p.MeasurementUnit); err != nil {
			return err
		}
	}
	if p.SkipBodyStep {
		if _, err := tx.Exec(ctx, `UPDATE account SET body_step_skipped_at = coalesce(body_step_skipped_at, now()) WHERE id = $1`, accountID); err != nil {
			return err
		}
	}
	if p.BodyChoice != nil {
		if _, err := tx.Exec(ctx, `UPDATE account SET body_choice = $2 WHERE id = $1`, accountID, *p.BodyChoice); err != nil {
			return err
		}
		// The measurement set starts from the body chosen; one already set stays.
		if *p.BodyChoice != "neutral" {
			if _, err := tx.Exec(ctx, `UPDATE customer SET measurement_template = $2 WHERE account_id = $1 AND kind = 'self' AND measurement_template IS NULL`,
				accountID, *p.BodyChoice); err != nil {
				return err
			}
		}
	}
	return nil
}

// RetireAvatarMedia drops the upload rows of a profile photo the account no
// longer wears; their batch goes with them.
func RetireAvatarMedia(ctx context.Context, tx pgx.Tx, accountID, key string) error {
	_, err := tx.Exec(ctx, `DELETE FROM media_batch WHERE id IN (
		SELECT batch_id FROM media WHERE account_id = $1 AND kind = 'avatar' AND object_key = $2)`, accountID, key)
	return err
}

// RewriteActorAvatar points the picture copied into the account's
// notifications at its current photo; nil is none.
func RewriteActorAvatar(ctx context.Context, tx pgx.Tx, accountID string, key *string) error {
	_, err := tx.Exec(ctx, `UPDATE notification SET actor = jsonb_set(actor, '{avatar_url}', coalesce(to_jsonb($2::text), 'null'::jsonb))
		WHERE actor_account_id = $1 AND actor IS NOT NULL`, accountID, key)
	return err
}

// UsernameChangedAt is when the caller last renamed (max once per 30 days).
func UsernameChangedAt(ctx context.Context, tx pgx.Tx, accountID string) (*time.Time, error) {
	var at *time.Time
	err := tx.QueryRow(ctx, `SELECT username_changed_at FROM account WHERE id = $1`, accountID).Scan(&at)
	return at, translate(err)
}

// ActiveMoney reports non-terminal orders (either role) or unsettled payouts
// (flows/auth.md §4: deletion is blocked while money is in flight).
func ActiveMoney(ctx context.Context, tx pgx.Tx, accountID string) (bool, error) {
	var active bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (
			SELECT 1 FROM request WHERE (customer_account_id = $1 OR designer_account_id = $1)
				AND status NOT IN ('delivered', 'refunded', 'declined', 'cancelled'))
		OR EXISTS (SELECT 1 FROM payout p JOIN designer_profile d ON d.id = p.designer_id
			WHERE d.account_id = $1 AND p.state = 'pending')`, accountID).Scan(&active)
	return active, err
}

func RequestDeletion(ctx context.Context, tx pgx.Tx, accountID string) error {
	TouchAuth(tx, accountID)
	_, err := tx.Exec(ctx, `UPDATE account SET deletion_state = 'deletion_pending', deletion_requested_at = now()
		WHERE id = $1 AND deletion_state = 'active'`, accountID)
	return err
}

// CancelDeletion returns an account flagged for deletion to active; it reports
// false when the account was not flagged.
func CancelDeletion(ctx context.Context, tx pgx.Tx, accountID string) (bool, error) {
	TouchAuth(tx, accountID)
	tag, err := tx.Exec(ctx, `UPDATE account SET deletion_state = 'active', deletion_requested_at = NULL
		WHERE id = $1 AND deletion_state = 'deletion_pending'`, accountID)
	return tag.RowsAffected() == 1, err
}

// AccountNotify is what writing a notification for an account needs.
type AccountNotify struct {
	ID          string
	Username    string
	DisplayName string
	Email       string
	AvatarURL   *string
	Prefs       model.NotificationPrefs
	// Language is the interface language the account picked, "" until it does.
	Language string
}

func LoadAccountNotify(ctx context.Context, tx pgx.Tx, accountID string) (*AccountNotify, error) {
	return scanAccountNotify(tx.QueryRow(ctx, accountNotifySQL, accountID))
}

const accountNotifySQL = `SELECT id, username, display_name, coalesce(email, ''), avatar_url, notification_prefs, coalesce(language, '') FROM account WHERE id = $1`

const deviceTokensSQL = `SELECT token FROM device_token WHERE account_id = $1 ORDER BY updated_at DESC LIMIT 10`

func scanAccountNotify(row pgx.Row) (*AccountNotify, error) {
	var a AccountNotify
	var prefs []byte
	err := row.Scan(&a.ID, &a.Username, &a.DisplayName, &a.Email, &a.AvatarURL, &prefs, &a.Language)
	if err != nil {
		return nil, translate(err)
	}
	_ = json.Unmarshal(prefs, &a.Prefs)
	return &a, nil
}

// AccountByUsername resolves a username to its account id.
func AccountByUsername(ctx context.Context, tx pgx.Tx, username string) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `SELECT id FROM account WHERE lower(username) = lower($1)`, username).Scan(&id)
	return id, translate(err)
}

// AccountByRef finds an account by username or by id.
func AccountByRef(ctx context.Context, tx pgx.Tx, ref string) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `SELECT id FROM account WHERE lower(username) = lower($1) OR id::text = lower($1) ORDER BY (lower(username) = lower($1)) DESC LIMIT 1`, ref).Scan(&id)
	return id, translate(err)
}

// SetDeviceToken gives the phone's token to accountID. A token held by another
// account (the last person on this phone never signed out) moves over, which
// the owner's row policy alone would refuse.
func SetDeviceToken(ctx context.Context, tx pgx.Tx, accountID, token, platform string) error {
	return Bypass(ctx, tx, func() error {
		_, err := tx.Exec(ctx, `INSERT INTO device_token (token, account_id, platform) VALUES ($1, $2, $3)
			ON CONFLICT (token) DO UPDATE SET account_id = EXCLUDED.account_id, platform = EXCLUDED.platform, updated_at = now()`,
			token, accountID, platform)
		return err
	})
}

func DeleteDeviceToken(ctx context.Context, tx pgx.Tx, accountID, token string) error {
	_, err := tx.Exec(ctx, `DELETE FROM device_token WHERE token = $1 AND account_id = $2`, token, accountID)
	return err
}

// DeleteDeviceTokens drops every push token of the account.
func DeleteDeviceTokens(ctx context.Context, tx pgx.Tx, accountID string) error {
	_, err := tx.Exec(ctx, `DELETE FROM device_token WHERE account_id = $1`, accountID)
	return err
}

// PruneDeviceTokens drops tokens their phone has not registered for olderThan:
// the app registers at every launch, so a silent token belongs to a phone
// that was reset, reinstalled or left behind, and FCM refuses it.
func PruneDeviceTokens(ctx context.Context, tx pgx.Tx, olderThan time.Duration) (int64, error) {
	tag, err := tx.Exec(ctx, `DELETE FROM device_token WHERE updated_at < now() - make_interval(secs => $1)`, olderThan.Seconds())
	return tag.RowsAffected(), err
}

func DeviceTokens(ctx context.Context, tx pgx.Tx, accountID string) ([]string, error) {
	rows, err := tx.Query(ctx, deviceTokensSQL, accountID)
	if err != nil {
		return nil, err
	}
	return scanTokens(rows)
}

func scanTokens(rows pgx.Rows) ([]string, error) {
	return collect(rows, func(r pgx.Row) (*string, error) {
		var t string
		return &t, r.Scan(&t)
	})
}

// NotifyRecipient is who a note goes to as notify reads them: the account and its device tokens, read with row-level
// security lifted in the caller's transaction until Finish or Skip restores it.
type NotifyRecipient struct {
	Account *AccountNotify
	Tokens  []string
	prev    string
}

// BeginNotify lifts row-level security (Bypass) and reads the recipient's account and device tokens: one round trip
// where the three statements were three.
func BeginNotify(ctx context.Context, tx pgx.Tx, accountID string) (*NotifyRecipient, error) {
	b := &pgx.Batch{}
	b.Queue(bypassOnSQL)
	b.Queue(accountNotifySQL, accountID)
	b.Queue(deviceTokensSQL, accountID)
	br := tx.SendBatch(ctx, b)
	defer br.Close()
	var r NotifyRecipient
	if err := br.QueryRow().Scan(&r.prev, new(string)); err != nil {
		return nil, err
	}
	var err error
	if r.Account, err = scanAccountNotify(br.QueryRow()); err != nil {
		return nil, err
	}
	rows, err := br.Query()
	if err != nil {
		return nil, err
	}
	if r.Tokens, err = scanTokens(rows); err != nil {
		return nil, err
	}
	return &r, br.Close()
}

// Skip restores row-level security when nothing is sent.
func (r *NotifyRecipient) Skip(ctx context.Context, tx pgx.Tx) error {
	_, err := tx.Exec(ctx, bypassRestoreSQL, r.prev)
	return err
}

// Finish queues the note's delivery (Enqueue) and restores row-level security, in one round trip.
func (r *NotifyRecipient) Finish(ctx context.Context, tx pgx.Tx, event, key string, data any) error {
	b := &pgx.Batch{}
	queueEnqueue(ctx, b, event, key, "", data)
	b.Queue(bypassRestoreSQL, r.prev)
	return tx.SendBatch(ctx, b).Close()
}

// Bypass runs fn with row-level security lifted inside the caller's
// transaction, for the few writes one account makes on another's behalf
// (the notification a request sends its designer).
func Bypass(ctx context.Context, tx pgx.Tx, fn func() error) error {
	var prev string
	if err := tx.QueryRow(ctx, bypassOnSQL).
		Scan(&prev, new(string)); err != nil {
		return err
	}
	if err := fn(); err != nil {
		return err // the transaction is aborted; it rolls back with the setting
	}
	_, err := tx.Exec(ctx, bypassRestoreSQL, prev)
	return err
}

const (
	bypassOnSQL      = `SELECT coalesce(current_setting('app.bypass_rls', true), ''), set_config('app.bypass_rls', 'on', true)`
	bypassRestoreSQL = `SELECT set_config('app.bypass_rls', $1, true)`
)

// SetLanguageIfNone gives the account the language when it has none; one it already picked stays.
func SetLanguageIfNone(ctx context.Context, tx pgx.Tx, accountID, language string) error {
	_, err := tx.Exec(ctx, `UPDATE account SET language = $2 WHERE id = $1 AND language IS NULL`, accountID, language)
	return err
}
