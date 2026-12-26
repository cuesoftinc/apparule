package service

import (
	"context"
	"crypto/rand"
	"errors"
	"net/url"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// requireRole loads the role from the database, so a role just turned off stops working at once.
func requireRole(ctx context.Context, tx pgx.Tx, p *Principal, role, reason, message string) error {
	ok, err := repository.HasRole(ctx, tx, p.AccountID, role)
	if err != nil {
		return err
	}
	if !ok {
		return forbiddenReason(reason, message, nil)
	}
	return nil
}

func requirePress(ctx context.Context, tx pgx.Tx, p *Principal) error {
	return requireRole(ctx, tx, p, repository.RolePress, "press_required", "Turn on the press role first")
}

func requireBuyer(ctx context.Context, tx pgx.Tx, p *Principal) error {
	return requireRole(ctx, tx, p, repository.RoleBuyer, "buyer_required", "Turn on the buyer role first")
}

// businessRole is the rule of both: the press and buyer roles are for people aged 18 and over.
func businessRole(ctx context.Context, tx pgx.Tx, p *Principal, what string) error {
	band, err := repository.AgeBand(ctx, tx, p.AccountID)
	if err != nil {
		return err
	}
	if band != repository.AgeBand18Plus {
		return forbiddenReason("age_band", what+" accounts are for people aged 18 and over", nil)
	}
	return nil
}

func tidy(s string, max int, what string) (string, error) {
	s = strings.TrimSpace(s)
	if utf8.RuneCountInString(s) > max {
		return s, invalid(what + " is at most " + strconv.Itoa(max) + " characters")
	}
	if hasControl(s, false) {
		return s, invalid(what + " can't hold control characters")
	}
	return s, nil
}

// webURL accepts an empty value or an http(s) address.
func webURL(s, what string) (string, error) {
	s, err := tidy(s, 300, what)
	if err != nil || s == "" {
		return s, err
	}
	u, perr := url.Parse(s)
	if perr != nil || (u.Scheme != "http" && u.Scheme != "https") || u.Host == "" {
		return s, invalid(what + " must be a web address starting with http:// or https://")
	}
	return s, nil
}

// ── Press profile ───────────────────────────────────────────────────────

// PressInput is the body of PUT /me/press-profile: it turns the press role on and replaces the outlet details.
type PressInput struct {
	Outlet    string `json:"outlet"`
	OutletURL string `json:"outlet_url"`
	JobTitle  string `json:"job_title"`
	Country   string `json:"country"`
	Bio       string `json:"bio"`
}

func (in PressInput) write() (w repository.PressWrite, err error) {
	if w.Outlet, err = tidy(in.Outlet, 120, "Outlet"); err != nil {
		return w, err
	}
	if w.Outlet == "" {
		return w, invalid("Outlet is required")
	}
	if w.OutletURL, err = webURL(in.OutletURL, "Outlet address"); err != nil {
		return w, err
	}
	if w.JobTitle, err = tidy(in.JobTitle, 80, "Job title"); err != nil {
		return w, err
	}
	if w.Country, err = tidy(in.Country, 80, "Country"); err != nil {
		return w, err
	}
	if w.Bio = strings.TrimSpace(in.Bio); utf8.RuneCountInString(w.Bio) > 600 || hasControl(w.Bio, true) {
		return w, invalid("Bio is at most 600 characters")
	}
	return w, nil
}

// MyPress is GET /me/press-profile.
func (s *Services) MyPress(ctx context.Context, p *Principal) (*model.PressProfile, error) {
	var out *model.PressProfile
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		if err = requirePress(ctx, tx, p); err != nil {
			return err
		}
		out, err = repository.PressByAccount(ctx, tx, p.AccountID)
		return err
	})
	return out, err
}

// SavePress is PUT /me/press-profile.
func (s *Services) SavePress(ctx context.Context, p *Principal, in PressInput) (*model.PressProfile, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	w, err := in.write()
	if err != nil {
		return nil, err
	}
	var out *model.PressProfile
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		if err := businessRole(ctx, tx, p, "Press"); err != nil {
			return err
		}
		if err := repository.SavePress(ctx, tx, p.AccountID, w); err != nil {
			return err
		}
		if err := repository.SetRole(ctx, tx, p.AccountID, repository.RolePress, true); err != nil {
			return err
		}
		out, err = repository.PressByAccount(ctx, tx, p.AccountID)
		return err
	})
	return out, err
}

// LeavePress is DELETE /me/press-profile: the role goes, the details stay for a return, open requests are withdrawn.
func (s *Services) LeavePress(ctx context.Context, p *Principal) error {
	return s.as(ctx, p, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `UPDATE press_accreditation SET state = 'withdrawn', pass_code = NULL, decided_at = now() WHERE press_id = $1 AND state IN ('requested', 'approved')`,
			p.AccountID); err != nil {
			return err
		}
		return repository.SetRole(ctx, tx, p.AccountID, repository.RolePress, false)
	})
}

// VerificationInput is the body of the verification requests.
type VerificationInput struct {
	EvidenceURL string `json:"evidence_url"`
	Note        string `json:"note"`
}

func (in VerificationInput) clean() (u, note string, err error) {
	if u, err = webURL(in.EvidenceURL, "Evidence address"); err != nil {
		return
	}
	if note = strings.TrimSpace(in.Note); utf8.RuneCountInString(note) > 500 || hasControl(note, true) {
		return u, note, invalid("Note is at most 500 characters")
	}
	if u == "" && note == "" {
		return u, note, invalid("Add a link or a note staff can check")
	}
	return u, note, nil
}

func (s *Services) requestVerification(ctx context.Context, p *Principal, table string, in VerificationInput, check func(pgx.Tx) error) error {
	if err := active(p); err != nil {
		return err
	}
	u, note, err := in.clean()
	if err != nil {
		return err
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		if err := check(tx); err != nil {
			return err
		}
		ok, err := repository.RequestVerification(ctx, tx, table, p.AccountID, u, note)
		if err != nil {
			return err
		}
		if !ok {
			return conflict("verification_not_open", "A verification is already pending or done")
		}
		return nil
	})
}

// RequestPressVerification is POST /me/press-profile/verification.
func (s *Services) RequestPressVerification(ctx context.Context, p *Principal, in VerificationInput) (*model.PressProfile, error) {
	if err := s.requestVerification(ctx, p, repository.TablePress, in, func(tx pgx.Tx) error { return requirePress(ctx, tx, p) }); err != nil {
		return nil, err
	}
	return s.MyPress(ctx, p)
}

// PublicPress is GET /press/{username}: the outlet and the badge, without the evidence.
func (s *Services) PublicPress(ctx context.Context, p *Principal, username string) (*model.PressProfile, error) {
	var out *model.PressProfile
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		id, err := repository.AccountIDByUsername(ctx, tx, strings.TrimPrefix(username, "@"))
		if err != nil {
			return err
		}
		if ok, err := repository.HasRole(ctx, tx, id, repository.RolePress); err != nil {
			return err
		} else if !ok {
			return repository.ErrNotFound
		}
		if err := hidden(repository.Blocked(ctx, tx, p.AccountID, id)); err != nil {
			return err
		}
		out, err = repository.PressByAccount(ctx, tx, id)
		return err
	})
	if out != nil && out.Person.ID != p.AccountID {
		out.Verification.EvidenceURL, out.Verification.EvidenceNote, out.Verification.DecisionNote = "", "", ""
	}
	return out, err
}

// ── Staff: the verification queue ───────────────────────────────────────

// VerificationQueue is GET /staff/verifications?kind=&state=.
func (s *Services) VerificationQueue(ctx context.Context, p *Principal, kind, state string, pg Paging) (any, error) {
	if err := requireStaff(p); err != nil {
		return nil, err
	}
	switch kind {
	case "", "press", "buyer":
	default:
		return nil, invalid("kind must be press or buyer")
	}
	if state == "" {
		state = "pending"
	}
	switch state {
	case "pending", "verified", "rejected", "unverified":
	default:
		return nil, invalid("state must be pending, verified, rejected or unverified")
	}
	var list []model.VerificationItem
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		return repository.Bypass(ctx, tx, func() (err error) {
			list, err = repository.VerificationQueue(ctx, tx, kind, state, pg.Offset, pg.Limit+1)
			return err
		})
	})
	return page(list, pg), err
}

// DecisionInput is the body of POST /staff/verifications/{kind}/{username}.
type DecisionInput struct {
	Decision string `json:"decision"`
	Note     string `json:"note"`
}

// DecideVerification is POST /staff/verifications/{kind}/{username}: staff approves or rejects a pending request.
func (s *Services) DecideVerification(ctx context.Context, p *Principal, kind, username string, in DecisionInput) (*model.VerificationItem, error) {
	if err := requireStaff(p); err != nil {
		return nil, err
	}
	table := map[string]string{"press": repository.TablePress, "buyer": repository.TableBuyer}[kind]
	status := map[string]string{"approve": "verified", "reject": "rejected"}[in.Decision]
	if table == "" || status == "" {
		return nil, invalid("kind must be press or buyer and decision approve or reject")
	}
	why, err := tidy(in.Note, 500, "Note")
	if err != nil {
		return nil, err
	}
	if status == "rejected" && why == "" {
		return nil, invalid("Say why the request was rejected")
	}
	var out *model.VerificationItem
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		return repository.Bypass(ctx, tx, func() error {
			id, err := repository.AccountIDByUsername(ctx, tx, strings.TrimPrefix(username, "@"))
			if err != nil {
				return err
			}
			if err := refuseOwnCase(p, id); err != nil {
				return err
			}
			ok, err := repository.DecideVerification(ctx, tx, table, id, status, why)
			if err != nil {
				return err
			}
			if !ok {
				return conflict("verification_not_pending", "There is no pending request for this account")
			}
			text := say("n." + kind + "_verification_approved")
			if status == "rejected" {
				text = say("n."+kind+"_verification_rejected", "why", why)
			}
			if err := notify(ctx, tx, note{To: id, Kind: kind + "_verification", PayloadRef: id, RefKind: "account", Msg: text, Email: true}); err != nil {
				return err
			}
			items, err := repository.VerificationQueue(ctx, tx, kind, status, 0, 500)
			if err != nil {
				return err
			}
			for i := range items {
				if items[i].Person.ID == id {
					out = &items[i]
				}
			}
			return nil
		})
	})
	return out, err
}

// ── Accreditation ───────────────────────────────────────────────────────

// passCode is a pass number journalists show at the door.
func passCode() string {
	const alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
	b := make([]byte, 8)
	_, _ = rand.Read(b)
	for i := range b {
		b[i] = alphabet[int(b[i])%len(alphabet)]
	}
	return "PRESS-" + string(b[:4]) + "-" + string(b[4:])
}

// openForPress refuses an event that was cancelled or has ended.
func (s *Services) openForPress(e *model.Event) error {
	switch {
	case e.Status == "cancelled":
		return conflict("event_cancelled", "This event was cancelled")
	case e.Status != "published":
		return repository.ErrNotFound
	case !e.EndsAt.After(s.Now()):
		return conflict("event_ended", "This event has ended")
	}
	return nil
}

// AccreditationInput is the body of POST /events/{id}/accreditations.
type AccreditationInput struct {
	Note string `json:"note"`
}

// RequestAccreditation is POST /events/{id}/accreditations: a journalist asks the host for a pass.
func (s *Services) RequestAccreditation(ctx context.Context, p *Principal, eventID string, in AccreditationInput) (*model.Accreditation, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	msg, err := tidy(in.Note, 500, "Note")
	if err != nil {
		return nil, err
	}
	var out *model.Accreditation
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		if err := requirePress(ctx, tx, p); err != nil {
			return err
		}
		e, err := s.loadEvent(ctx, tx, p, eventID, false)
		if err != nil {
			return err
		}
		if ownsEvent(e, p) {
			return invalid("You host this event")
		}
		if err := s.openForPress(e); err != nil {
			return err
		}
		var id string
		cur, err := repository.AccreditationFor(ctx, tx, e.ID, p.AccountID)
		switch {
		case err == nil && (cur.State == "requested" || cur.State == "approved"):
			return conflict("already_requested", "You already asked for accreditation to this event")
		case err == nil:
			id = cur.ID
			err = repository.ReopenAccreditation(ctx, tx, id, msg)
		case errors.Is(err, repository.ErrNotFound):
			id, err = repository.InsertAccreditation(ctx, tx, e.ID, p.AccountID, msg)
		}
		if err != nil {
			return err
		}
		if e.HostAccountID != nil {
			press, err := repository.PressByAccount(ctx, tx, p.AccountID)
			if err != nil {
				return err
			}
			if err := notify(ctx, tx, note{To: *e.HostAccountID, Kind: "press_accreditation_request", PayloadRef: e.ID, RefKind: "event",
				Msg: say("n.accreditation_request", "user", press.Person.Username, "outlet", press.Outlet, "event", e.Title), Actor: &model.Actor{Username: press.Person.Username, AvatarURL: press.Person.AvatarURL, AccountID: p.AccountID}}); err != nil {
				return err
			}
		}
		row, err := repository.AccreditationByID(ctx, tx, id, false)
		if err != nil {
			return err
		}
		out = &row.Accreditation
		return nil
	})
	return out, err
}

// EventAccreditations is GET /events/{id}/accreditations?state=: the host's list with each journalist's outlet and badge.
func (s *Services) EventAccreditations(ctx context.Context, p *Principal, eventID, state string, pg Paging) (any, error) {
	switch state {
	case "", "requested", "approved", "declined", "withdrawn":
	default:
		return nil, invalid("state must be requested, approved, declined or withdrawn")
	}
	var list []model.Accreditation
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		e, err := s.loadEvent(ctx, tx, p, eventID, false)
		if err != nil {
			return err
		}
		if !ownsEvent(e, p) && !p.IsStaff {
			return repository.ErrNotFound
		}
		list, err = repository.AccreditationsOfEvent(ctx, tx, e.ID, state, pg.Offset, pg.Limit+1)
		return err
	})
	return page(list, pg), err
}

// DecideAccreditation is POST /accreditations/{id}/approve and /decline: the event's host answers a request.
func (s *Services) DecideAccreditation(ctx context.Context, p *Principal, id string, approve bool, in DecisionInput) (*model.Accreditation, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if !validUUID(id) {
		return nil, repository.ErrNotFound
	}
	why, err := tidy(in.Note, 500, "Note")
	if err != nil {
		return nil, err
	}
	var out *model.Accreditation
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		return repository.Bypass(ctx, tx, func() error {
			a, err := repository.AccreditationByID(ctx, tx, id, true)
			if err != nil {
				return err
			}
			e, err := s.loadEvent(ctx, tx, p, a.EventID, false)
			if err != nil {
				return err
			}
			if !ownsEvent(e, p) && !p.IsStaff {
				return repository.ErrNotFound
			}
			if a.State != "requested" {
				return conflict("accreditation_not_requested", "This request was already answered")
			}
			state, verb := "declined", "declined"
			var pass *string
			if approve {
				if err := s.openForPress(e); err != nil {
					return err
				}
				state, verb = "approved", "approved"
				for {
					c := passCode()
					if taken, err := repository.PassTaken(ctx, tx, c); err != nil {
						return err
					} else if !taken {
						pass = &c
						break
					}
				}
			}
			if err := repository.DecideAccreditation(ctx, tx, a.ID, state, pass, &p.AccountID, why); err != nil {
				return err
			}
			if err := notify(ctx, tx, note{To: a.PressID, Kind: "press_accreditation_decision", PayloadRef: e.ID, RefKind: "event",
				Msg: say("n.accreditation_"+verb, "event", e.Title), Email: true}); err != nil {
				return err
			}
			row, err := repository.AccreditationByID(ctx, tx, a.ID, false)
			if err != nil {
				return err
			}
			out = &row.Accreditation
			return nil
		})
	})
	return out, err
}

// WithdrawAccreditation is DELETE /accreditations/{id}: the journalist takes back a request or hands back a pass.
func (s *Services) WithdrawAccreditation(ctx context.Context, p *Principal, id string) error {
	if !validUUID(id) {
		return repository.ErrNotFound
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		a, err := repository.AccreditationByID(ctx, tx, id, true)
		if err != nil {
			return err
		}
		if a.PressID != p.AccountID {
			return repository.ErrNotFound
		}
		if a.State != "requested" && a.State != "approved" {
			return conflict("accreditation_closed", "This request is already closed")
		}
		return repository.DecideAccreditation(ctx, tx, a.ID, "withdrawn", nil, nil, "")
	})
}

// MyAccreditations is GET /me/accreditations?state=: the journalist's requests and passes.
func (s *Services) MyAccreditations(ctx context.Context, p *Principal, state string, pg Paging) (any, error) {
	switch state {
	case "", "requested", "approved", "declined", "withdrawn":
	default:
		return nil, invalid("state must be requested, approved, declined or withdrawn")
	}
	var list []model.Accreditation
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		if err := requirePress(ctx, tx, p); err != nil {
			return err
		}
		var err error
		list, err = repository.MyAccreditations(ctx, tx, p.AccountID, state, pg.Offset, pg.Limit+1)
		return err
	})
	for i := range list {
		if list[i].Event != nil {
			list[i].Event.CoverURL = s.thumb(ctx, list[i].Event.CoverKey)
		}
	}
	return page(list, pg), err
}

// ── Press-only early access to replays ──────────────────────────────────

const maxPressEarlyHours = 168

// EarlyAccessInput is the body of PUT /posts/{id}/press-early-access.
type EarlyAccessInput struct {
	Hours int `json:"hours"`
}

// SetPressEarlyAccess is PUT /posts/{id}/press-early-access: the designer holds a replay for verified press, 0 hours releases it.
func (s *Services) SetPressEarlyAccess(ctx context.Context, p *Principal, postID string, in EarlyAccessInput) (map[string]any, error) {
	designerID, err := requireDesigner(p, "Press early access is for designer accounts")
	if err != nil {
		return nil, err
	}
	if !validUUID(postID) {
		return nil, repository.ErrNotFound
	}
	if in.Hours < 0 || in.Hours > maxPressEarlyHours {
		return nil, invalid("hours must be 0-168")
	}
	var until *time.Time
	if in.Hours > 0 {
		t := s.Now().Add(time.Duration(in.Hours) * time.Hour)
		until = &t
	}
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		ok, err := repository.OwnReplayPost(ctx, tx, designerID, postID)
		if err != nil {
			return err
		}
		if !ok {
			return repository.ErrNotFound
		}
		return repository.SetPressUntil(ctx, tx, postID, until)
	})
	return map[string]any{"post_id": postID, "press_until": until}, err
}

// PressReplays is GET /press/replays: the replays held for verified press, for them and for staff.
func (s *Services) PressReplays(ctx context.Context, p *Principal, pg Paging) (any, error) {
	var list []model.ReplayReel
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		if !p.IsStaff {
			if err := requirePress(ctx, tx, p); err != nil {
				return err
			}
			press, err := repository.PressByAccount(ctx, tx, p.AccountID)
			if err != nil {
				return err
			}
			if !press.Verification.Badge {
				return forbiddenReason("press_unverified", "Early access opens once staff verify your press account", nil)
			}
		}
		var err error
		list, err = repository.PressReplays(ctx, tx, p.AccountID, pg.Offset, pg.Limit+1)
		return err
	})
	for i := range list {
		s.replayOut(ctx, &list[i])
	}
	return page(list, pg), err
}
