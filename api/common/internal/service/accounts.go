package service

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"net/http"
	"regexp"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/i18n"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

var usernameRe = regexp.MustCompile(`^[a-z0-9._]{3,30}$`)

// SignInGoogle resolves a verified Google identity to its account id: by
// subject, else by the verified email (rebinding the subject), else a new
// account with its personal workspace and self customer (flows/auth.md §3).
// Concurrent first sign-ins converge on one row.
func (s *Services) SignInGoogle(ctx context.Context, id *auth.Identity) (string, error) {
	var accountID string
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		var err error
		accountID, err = repository.FindAccountBySub(ctx, tx, id.Sub)
		if !errors.Is(err, repository.ErrNotFound) {
			return err
		}
		accountID, err = repository.FindAccountByEmail(ctx, tx, id.Email)
		if err != nil {
			return err
		}
		return repository.BindGoogleSub(ctx, tx, accountID, id.Sub)
	})
	if errors.Is(err, repository.ErrNotFound) {
		return s.createAccount(ctx, newAccount{GoogleSub: id.Sub, Email: id.Email, Name: id.Name, Picture: id.Picture},
			func(tx pgx.Tx) (string, error) { return repository.FindAccountBySub(ctx, tx, id.Sub) })
	}
	if err != nil {
		return "", err
	}
	return accountID, s.admitSignIn(ctx, accountID)
}

// newAccount is the identity a first sign-in brings. Exactly the subject of the
// method used is set; an email-code account has none.
type newAccount struct {
	GoogleSub string
	AppleSub  string
	Email     string
	Phone     string
	Name      string
	Picture   string
}

// createAccount makes the account; racing is the lookup that finds the row a
// concurrent first sign-in of the same identity made.
func (s *Services) createAccount(ctx context.Context, n newAccount, racing func(pgx.Tx) (string, error)) (string, error) {
	var avatar *string
	if n.Picture != "" {
		avatar = &n.Picture
	}
	for attempt := 0; attempt < 5; attempt++ {
		var accountID string
		err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
			username, err := s.freeUsername(ctx, tx, usernameHint(n), attempt)
			if err != nil {
				return err
			}
			// Without a name from the provider the display name is the username: an address never becomes a public name.
			display := strings.TrimSpace(n.Name)
			if display == "" {
				display = username
			}
			accountID, err = repository.CreateAccount(ctx, tx, repository.NewAccount{
				GoogleSub: n.GoogleSub, AppleSub: n.AppleSub, Email: n.Email, Phone: n.Phone, Username: username, DisplayName: display, AvatarURL: avatar,
			})
			return err
		})
		if errors.Is(err, repository.ErrConflict) {
			// Lost a race: either the same subject signed in concurrently, or the
			// username was taken between check and insert.
			var existing string
			if s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
				existing, err = racing(tx)
				return err
			}) == nil {
				return existing, nil
			}
			continue
		}
		return accountID, err
	}
	return "", errors.New("could not allocate a username")
}

// usernameHint is what a default username is made from: the name the provider
// gave, else a plain word, so the sign-in email or phone never becomes the
// public handle.
func usernameHint(n newAccount) string {
	if name := strings.TrimSpace(n.Name); len(usernameChars.ReplaceAllString(strings.ToLower(name), "")) >= 3 {
		return name
	}
	return "member_" + randomHex(3)
}

var usernameChars = regexp.MustCompile(`[^a-z0-9._]`)

// freeUsername derives a default username from the email or name hint
// (claimable later, data-model.md §2).
func (s *Services) freeUsername(ctx context.Context, tx pgx.Tx, hint string, attempt int) (string, error) {
	local, _, _ := strings.Cut(strings.ToLower(hint), "@")
	base := usernameChars.ReplaceAllString(local, "")
	if len(base) > 24 {
		base = base[:24]
	}
	for len(base) < 3 {
		base += "_"
	}
	candidate := base
	if attempt > 0 {
		candidate = base + "_" + randomHex(2)
	}
	if usernameReserved(candidate) {
		return base + "_" + randomHex(2), nil
	}
	taken, err := repository.UsernameTaken(ctx, tx, candidate)
	if err != nil || !taken {
		return candidate, err
	}
	return base + "_" + randomHex(2), nil
}

func randomHex(n int) string {
	b := make([]byte, n)
	_, _ = rand.Read(b)
	return hex.EncodeToString(b)
}

// Me reads the caller's account.
func (s *Services) Me(ctx context.Context, p *Principal) (*model.Account, error) {
	return repository.ReadAccount(ctx, s.DB, p.AccountID)
}

// SetLanguage is PATCH /me/language: the language the account's notifications, push and email are written in.
func (s *Services) SetLanguage(ctx context.Context, p *Principal, language string) (*model.Account, error) {
	if !i18n.Valid(language) {
		return nil, invalid("language must be en, fr, pt, sw or ar")
	}
	var out *model.Account
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		if err := repository.UpdateAccount(ctx, tx, p.AccountID, repository.AccountPatch{Language: &language}); err != nil {
			return err
		}
		var err error
		out, err = repository.GetAccount(ctx, tx, p.AccountID)
		return err
	})
	return out, err
}

// MePatch is PATCH /me's body.
type MePatch struct {
	Username            *string          `json:"username"`
	DisplayName         *string          `json:"display_name"`
	Bio                 *string          `json:"bio"`
	ProfileLocation     *model.Location  `json:"profile_location"`
	ClearLocation       bool             `json:"-"`
	NotificationPrefs   *map[string]bool `json:"notification_prefs"`
	PrivacyPrefs        *map[string]bool `json:"privacy_prefs"`
	MeasurementTemplate *string          `json:"measurement_template"`
	TemplateSet         bool             `json:"-"`
	BodyChoice          *string          `json:"body_choice"`
	// BodyStepSkipped true ends the body step of onboarding without a choice.
	BodyStepSkipped *bool   `json:"body_step_skipped"`
	MeasurementUnit *string `json:"measurement_unit"`
	// AvatarMediaID is an avatar upload of the caller's; AvatarSet with it nil removes the photo.
	AvatarMediaID *string `json:"avatar_media_id"`
	AvatarSet     bool    `json:"-"`
}

func (s *Services) UpdateMe(ctx context.Context, p *Principal, in MePatch) (*model.Account, error) {
	var photo *coverMove
	if in.AvatarSet && in.AvatarMediaID != nil {
		var unchanged bool
		var err error
		if photo, unchanged, err = s.prepareAvatar(ctx, p, *in.AvatarMediaID); err != nil {
			return nil, err
		}
		if unchanged {
			in.AvatarSet = false
		}
	}
	var out *model.Account
	var wore, wears *string
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		current, err := repository.GetAccount(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		wore = current.AvatarURL
		var patch repository.AccountPatch
		if in.AvatarSet {
			var key *string
			if photo != nil {
				if err := photo.confirm(ctx, tx); err != nil {
					return err
				}
				key = &photo.dst
			}
			patch.AvatarKey = &key
		}
		if in.Username != nil && *in.Username != current.Username {
			name := *in.Username
			if !usernameRe.MatchString(name) {
				return invalid("Username must be 3-30 chars of a-z 0-9 . _")
			}
			changed, err := repository.UsernameChangedAt(ctx, tx, p.AccountID)
			if err != nil {
				return err
			}
			if changed != nil && s.Now().Sub(*changed) < 30*24*time.Hour {
				return conflict("rename_too_soon", "You can change your username once every 30 days")
			}
			taken, err := repository.UsernameTaken(ctx, tx, name)
			if err != nil {
				return err
			}
			if taken || usernameReserved(name) {
				return conflict("name_taken", "That username is taken")
			}
			patch.Username = &name
		}
		if in.DisplayName != nil {
			name := strings.TrimSpace(*in.DisplayName)
			if name == "" || utf8.RuneCountInString(name) > 60 {
				return invalid("display_name must be 1-60 characters")
			}
			patch.DisplayName = &name
		}
		if in.Bio != nil {
			bio := strings.TrimSpace(*in.Bio)
			if utf8.RuneCountInString(bio) > 300 {
				return invalid("bio is at most 300 characters")
			}
			patch.Bio = &bio
		}
		if in.ProfileLocation != nil || in.ClearLocation {
			loc := in.ProfileLocation
			if loc != nil {
				cleaned, err := cleanProfileLocation(*loc)
				if err != nil {
					return err
				}
				loc = &cleaned
			}
			patch.ProfileLocation = &loc
		}
		if in.NotificationPrefs != nil {
			prefs := current.NotificationPrefs
			for k, v := range *in.NotificationPrefs {
				switch k {
				case "quotes":
					prefs.Quotes = v
				case "order_status":
					prefs.OrderStatus = v
				case "social":
					prefs.Social = v
				case "payouts":
					prefs.Payouts = v
				case "new_requests":
					prefs.NewRequests = v
				case "new_followers":
					prefs.NewFollowers = v
				case "fresh_outfits":
					prefs.FreshOutfits = v
				case "freshness_reminders":
					prefs.FreshnessReminders = v
				case "email_digest":
					prefs.EmailDigest = v
				case "likes":
					prefs.Likes = v
				case "comments":
					prefs.Comments = v
				case "messages":
					prefs.Messages = v
				case "live_started":
					prefs.LiveStarted = v
				case "event_reminders":
					prefs.EventReminders = v
				case "ads_and_offers":
					prefs.AdsAndOffers = v
				default:
					return invalid("unknown notification preference " + k)
				}
			}
			patch.NotificationPrefs = &prefs
		}
		if in.PrivacyPrefs != nil {
			prefs := current.PrivacyPrefs
			for k, v := range *in.PrivacyPrefs {
				switch k {
				case "ai_processing":
					// Retired switch: older app builds still send it.
				case "nearby_recommendations":
					prefs.NearbyRecommendations = v
				case "model_training":
					// A change is a new consent record (a withdrawal too); the same answer adds none.
					if v != current.PrivacyPrefs.ModelTraining {
						if v && p.Minor() {
							return minorTraining()
						}
						if _, err := repository.RecordConsent(ctx, tx, p.AccountID, repository.ModelTrainingDocument, modelTrainingVersion, v); err != nil {
							return err
						}
					}
					prefs.ModelTraining = v
				case "share_links":
					prefs.ShareLinks = v
				case "appear_on_guest_lists":
					prefs.AppearOnGuestLists = v
				default:
					return invalid("unknown privacy preference " + k)
				}
			}
			patch.PrivacyPrefs = &prefs
		}
		if in.TemplateSet {
			// A-10: settable and editable, never cleared back to null.
			if in.MeasurementTemplate == nil || (*in.MeasurementTemplate != "women" && *in.MeasurementTemplate != "men") {
				return invalid("measurement_template must be women or men")
			}
			patch.MeasurementTemplate = in.MeasurementTemplate
		}
		if in.BodyChoice != nil {
			if !validBodyChoice(*in.BodyChoice) {
				return invalid("body_choice must be women, men or neutral")
			}
			patch.BodyChoice = in.BodyChoice
		}
		if in.BodyStepSkipped != nil {
			if !*in.BodyStepSkipped {
				return invalid("body_step_skipped can only be true")
			}
			patch.SkipBodyStep = true
		}
		if in.MeasurementUnit != nil {
			unit, err := normalizeUnit(*in.MeasurementUnit)
			if err != nil || *in.MeasurementUnit == "" {
				return invalid("measurement_unit must be cm or in")
			}
			patch.MeasurementUnit = &unit
		}
		if err := repository.UpdateAccount(ctx, tx, p.AccountID, patch); err != nil {
			if errors.Is(err, repository.ErrConflict) {
				return conflict("name_taken", "That username is taken")
			}
			return err
		}
		if in.AvatarSet && s.ownAvatarKey(wore) && !sameKey(wore, *patch.AvatarKey) {
			if err := repository.RetireAvatarMedia(ctx, tx, p.AccountID, *wore); err != nil {
				return err
			}
		}
		out, err = repository.GetAccount(ctx, tx, p.AccountID)
		if err == nil {
			wears = out.AvatarURL
		}
		return err
	})
	if err != nil {
		if photo != nil {
			s.dropUnreferenced(ctx, photo.dst)
		}
		return out, err
	}
	if photo != nil {
		photo.finish(ctx, s)
	}
	s.afterAvatarChange(ctx, p.AccountID, wears, wore)
	return out, nil
}

func (s *Services) Consent(ctx context.Context, p *Principal) ([]model.Consent, error) {
	var out []model.Consent
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		var err error
		out, err = repository.ListConsent(ctx, tx, p.AccountID)
		return err
	})
	if out == nil {
		out = []model.Consent{}
	}
	return out, err
}

// minorTraining refuses the grant of anyone not 18 or over: a parent's
// approval does not cover it (R31, R51), so a minor is never in the training set.
func minorTraining() *Error {
	return forbidden("minor_not_eligible", "Model training is for accounts aged 18 and over")
}

// modelTrainingVersion is the version of the model_training document.
const modelTrainingVersion = "1"

func (s *Services) RecordConsent(ctx context.Context, p *Principal, document, version string) (*model.Consent, error) {
	return s.RecordConsentDecision(ctx, p, document, version, true)
}

// RecordConsentDecision adds a consent record. Only model_training can be
// withdrawn (granted false); terms and privacy are accepted or absent.
func (s *Services) RecordConsentDecision(ctx context.Context, p *Principal, document, version string, granted bool) (*model.Consent, error) {
	if (document != "tos" && document != "privacy" && document != repository.ModelTrainingDocument) || strings.TrimSpace(version) == "" {
		return nil, invalid("document (tos|privacy|model_training) and version are required")
	}
	if !granted && document != repository.ModelTrainingDocument {
		return nil, invalid("only model_training can be withdrawn")
	}
	if document == repository.ModelTrainingDocument && granted && p.Minor() {
		return nil, minorTraining()
	}
	var c *model.Consent
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		var err error
		c, err = repository.RecordConsent(ctx, tx, p.AccountID, document, strings.TrimSpace(version), granted)
		return err
	})
	return c, err
}

// ExportData is "Download my data" (pages.md B7; data-model.md §4).
func (s *Services) ExportData(ctx context.Context, p *Principal) (map[string]any, error) {
	out := map[string]any{}
	var rows, designerRows []*repository.OrderRow
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		account, err := repository.GetAccount(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		sessions, err := repository.ListSessions(ctx, tx, p.SelfCustomerID, 0, 10_000)
		if err != nil {
			return err
		}
		orders, err := repository.ListOrders(ctx, tx, p.AccountID, "customer", 0, 10_000)
		if err != nil {
			return err
		}
		saved, err := repository.SavedPosts(ctx, tx, p.AccountID, 0, 10_000, time.Time{}, nil) // ids only; no image is signed
		if err != nil {
			return err
		}
		savedIDs := make([]string, len(saved))
		for i, post := range saved {
			savedIDs[i] = post.ID
		}
		sessionOut := make([]model.Session, len(sessions))
		for i, ss := range sessions {
			sessionOut[i] = ss.Session
		}
		designerID := ""
		if d, err := repository.DesignerByAccount(ctx, tx, p.AccountID); err == nil {
			designerID = d.ID
		} else if !errors.Is(err, repository.ErrNotFound) {
			return err
		}
		side, err := repository.ExportDesignerSide(ctx, tx, p.AccountID, designerID)
		if err != nil {
			return err
		}
		asDesigner, err := repository.ListOrders(ctx, tx, p.AccountID, "designer", 0, 10_000)
		if err != nil {
			return err
		}
		designerRows = asDesigner
		out["designer_profile"] = side.DesignerProfile
		out["posts"] = side.Posts
		out["earnings"] = side.Earnings
		out["payouts"] = side.Payouts
		out["comments"] = side.Comments
		out["messages"] = side.Messages
		out["follows"] = side.Follows
		out["blocks"] = side.Blocks
		out["reports_filed"] = side.ReportsFiled
		out["account"] = account
		out["sessions"] = sessionOut
		rows = orders
		out["consent"] = account.Consent
		out["saved_post_ids"] = savedIDs
		out["exported_at"] = s.Now().UTC()
		return nil
	})
	if err != nil {
		return out, err
	}
	orderOut := make([]model.Order, len(rows)) // signed after the transaction closes
	for i, o := range rows {
		orderOut[i] = *s.orderOut(ctx, o)
	}
	out["orders"] = orderOut
	designerOut := make([]model.Order, len(designerRows))
	for i, o := range designerRows {
		designerOut[i] = *s.orderOut(ctx, o)
	}
	out["orders_as_designer"] = designerOut
	return out, nil
}

// ── Designer profile (flows/designer.md §1) ─────────────────────────────

func (s *Services) EnableDesigner(ctx context.Context, p *Principal, displayName, bio string) (*model.DesignerProfile, error) {
	displayName = strings.TrimSpace(displayName)
	if displayName == "" {
		return nil, invalid("display_name is required")
	}
	if utf8.RuneCountInString(bio) > 300 {
		return nil, invalid("bio is at most 300 characters")
	}
	if err := active(p); err != nil {
		return nil, err
	}
	if err := s.refuseReviewSignUp(p, reviewSignUpDesigner); err != nil {
		return nil, err
	}
	var out *model.DesignerProfile
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		if err := requireAdultDesigner(ctx, tx, p.AccountID, designerAgeMessage); err != nil {
			return err
		}
		if _, err := repository.EnableDesigner(ctx, tx, p.AccountID, displayName, bio); err != nil {
			return err
		}
		d, err := repository.DesignerByAccount(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		out = &d.DesignerProfile
		return nil
	})
	return out, err
}

// ── Instance requests (APP-002) ─────────────────────────────────────────

func (s *Services) RequestInstance(ctx context.Context, p *Principal, notes string) (*model.InstanceRequest, error) {
	if utf8.RuneCountInString(notes) > 2000 {
		return nil, invalid("notes are at most 2000 characters")
	}
	var out *model.InstanceRequest
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		if err := s.requireConsent(ctx, tx, p); err != nil {
			return err
		}
		var err error
		out, err = repository.InsertInstanceRequest(ctx, tx, p.WorkspaceID, p.AccountID, notes)
		return err
	})
	return out, err
}

func (s *Services) InstanceRequests(ctx context.Context, p *Principal) ([]model.InstanceRequest, error) {
	var out []model.InstanceRequest
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		var err error
		out, err = repository.ListInstanceRequests(ctx, tx, p.WorkspaceID)
		return err
	})
	return out, err
}

// requireDesigner returns the caller's designer id or 403.
// designerAgeMessage and payoutAgeMessage are the refusals of an account under
// 18 (owner ruling of 14 Dec: designers are 18 and over; D72: no age band reads
// as 13 to 17).
const (
	designerAgeMessage = "Designer accounts are for people aged 18 and over"
	payoutAgeMessage   = "Payouts are for designers aged 18 and over"
)

// requireAdultDesigner is the one age gate of the designer role and of every
// payout account path: the account's own band, read fresh, must be 18_plus.
// It answers `403 forbidden` with `details.reason: age_band`, as Live and Ads do.
func requireAdultDesigner(ctx context.Context, tx pgx.Tx, accountID, message string) error {
	band, err := repository.AgeBand(ctx, tx, accountID)
	if err != nil {
		return err
	}
	if band != repository.AgeBand18Plus {
		return forbiddenReason("age_band", message, nil)
	}
	return nil
}

// requireAdultPayouts runs the gate before a payout path calls a provider.
func (s *Services) requireAdultPayouts(ctx context.Context, p *Principal) error {
	return s.as(ctx, p, func(tx pgx.Tx) error {
		return requireAdultDesigner(ctx, tx, p.AccountID, payoutAgeMessage)
	})
}

func requireDesigner(p *Principal, message string) (string, error) {
	if p.DesignerID == nil {
		return "", newErr(http.StatusForbidden, "designer_profile_required", message)
	}
	return *p.DesignerID, nil
}

// cleanProfileLocation is a profile location as the account stores it: the
// country is required and must be a country the API lists, kept as its ISO
// code. A missing country is refused; no country is ever assumed. A country
// alone is a location (payouts need only it); a city or state needs its country.
func cleanProfileLocation(loc model.Location) (model.Location, error) {
	loc.City, loc.State, loc.Country = strings.TrimSpace(loc.City), strings.TrimSpace(loc.State), strings.TrimSpace(loc.Country)
	if loc.Country == "" {
		return loc, invalid("profile_location needs a country")
	}
	c, ok := country(loc.Country)
	if !ok {
		return loc, invalid("profile_location country is not a known country")
	}
	loc.Country = c.Code
	return loc, nil
}
