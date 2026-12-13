package service

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"regexp"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/contract/email"
	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/mail"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// AgeBandInput is PUT /me/age-band: the band from the Age and Parent Consent
// screen. The date of birth is never sent or stored (D72). A 13 to 17 answer
// carries the parent or guardian's name and the address the approval link is
// emailed to. Under 13 is refused and nothing is stored.
type AgeBandInput struct {
	Band          string `json:"band"`
	ParentConsent bool   `json:"parent_consent"`
	ParentEmail   string `json:"parent_email"`
	ParentName    string `json:"parent_name"`
}

// ParentConsentInput is POST /me/parent-consent: send the link again, to the
// same or a corrected address and name.
type ParentConsentInput struct {
	ParentEmail string `json:"parent_email"`
	ParentName  string `json:"parent_name"`
}

// AgeBandUnder13 is the band a person under 13 answers: Apparule refuses it.
const AgeBandUnder13 = "under_13"

// The parent consent clocks (flows/trust-safety.md §3): a link lives a week,
// one reminder goes after three days, and a new link can be asked every ten
// minutes, five a day per account and three a day from one account to any
// one address. The address of a link that was replaced or ran out is
// forgotten after 30 days.
const (
	ParentConsentTTL        = 7 * 24 * time.Hour
	ParentConsentReminder   = 3 * 24 * time.Hour
	ParentConsentForget     = 30 * 24 * time.Hour
	parentConsentGap        = 10 * time.Minute
	parentConsentPerDay     = 5
	parentConsentPerAddress = 3
)

// SetAgeBand records the account's band. 13_17 needs a parent's consent and can
// never be raised to 18_plus by the account itself; the other direction and a
// repeat are allowed, so a mistake is always safe to correct. A 13 to 17
// account waits for the parent or guardian at parent_email to approve it from
// an emailed link; until then it is held: it reaches only its Parent Approval
// screen and nothing of it is shown to anyone (AwaitingParent).
func (s *Services) SetAgeBand(ctx context.Context, p *Principal, in AgeBandInput) (*model.Account, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if in.Band == AgeBandUnder13 {
		return nil, newErr(http.StatusUnprocessableEntity, "under_13", "Apparule is for people 13 and over")
	}
	if in.Band != repository.AgeBand13to17 && in.Band != repository.AgeBand18Plus {
		return nil, invalid("band must be 13_17, 18_plus or under_13")
	}
	teen := in.Band == repository.AgeBand13to17
	parent := auth.NormalizeEmail(in.ParentEmail)
	name := strings.TrimSpace(in.ParentName)
	if teen {
		if !in.ParentConsent {
			return nil, newErr(422, "parent_consent_required", "An account of 13 to 17 needs a parent's consent")
		}
		if err := checkParentEmail(p, parent); err != nil {
			return nil, err
		}
		if err := checkParentName(name); err != nil {
			return nil, err
		}
	}
	var send *consentMail
	var out *model.Account
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		current, err := repository.AgeBandOf(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		if current == repository.AgeBand13to17 && in.Band == repository.AgeBand18Plus {
			return conflict("age_band_locked", "This band can't be raised from the account; contact support")
		}
		if err := repository.SetAgeBand(ctx, tx, p.AccountID, in.Band); err != nil {
			return err
		}
		return repository.Bypass(ctx, tx, func() error {
			if !teen {
				if err := repository.SetParentConsentState(ctx, tx, p.AccountID, ""); err != nil {
					return err
				}
				return repository.CloseOpenConsentRequests(ctx, tx, p.AccountID, s.Now())
			}
			send, err = s.queueParentConsent(ctx, tx, p.AccountID, parent, name, true)
			if err != nil {
				return err
			}
			return repository.EndSharesOfHeldClient(ctx, tx, p.AccountID)
		})
	})
	if err != nil {
		return nil, err
	}
	if err := s.sendParentConsent(ctx, send); err != nil {
		return nil, err
	}
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		out, err = repository.GetAccount(ctx, tx, p.AccountID)
		return err
	})
	return out, err
}

// RequestParentConsent sends the approval link again (POST /me/parent-consent).
func (s *Services) RequestParentConsent(ctx context.Context, p *Principal, in ParentConsentInput) (*model.Account, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	parent := auth.NormalizeEmail(in.ParentEmail)
	name := strings.TrimSpace(in.ParentName)
	if err := checkParentEmail(p, parent); err != nil {
		return nil, err
	}
	if err := checkParentName(name); err != nil {
		return nil, err
	}
	var send *consentMail
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		band, err := repository.AgeBandOf(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		if band != repository.AgeBand13to17 {
			return conflict("parent_consent_not_needed", "Only an account of 13 to 17 needs a parent's approval")
		}
		return repository.Bypass(ctx, tx, func() error {
			send, err = s.queueParentConsent(ctx, tx, p.AccountID, parent, name, false)
			return err
		})
	})
	if err != nil {
		return nil, err
	}
	if err := s.sendParentConsent(ctx, send); err != nil {
		return nil, err
	}
	var out *model.Account
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		out, err = repository.GetAccount(ctx, tx, p.AccountID)
		return err
	})
	return out, err
}

func checkParentEmail(p *Principal, parent string) error {
	switch {
	case parent == "":
		return newErr(http.StatusUnprocessableEntity, "parent_email_required", "Enter your parent or guardian's email")
	case !auth.ValidEmail(parent):
		return invalid("A valid parent or guardian email is required")
	case p.Email != "" && auth.NormalizeEmail(p.Email) == parent:
		return newErr(http.StatusUnprocessableEntity, "parent_email_own", "Use your parent or guardian's email, not your own")
	}
	return nil
}

// parentNameDomainLike is a dot between two letters, as in a web address.
var parentNameDomainLike = regexp.MustCompile(`\p{L}\.\p{L}`)

// checkParentName accepts a trimmed name of 2 to 80 characters made of
// letters, spaces, apostrophes, hyphens and dots, with no dot between two
// letters, so it reads as a name in the email and never as an address or link.
func checkParentName(name string) error {
	n := utf8.RuneCountInString(name)
	if n < 2 || n > 80 {
		return invalid("Enter your parent or guardian's name, 2 to 80 characters")
	}
	for _, r := range name {
		if !unicode.IsLetter(r) && !unicode.IsMark(r) && !strings.ContainsRune(" '’-.", r) {
			return invalid("Use letters, spaces, apostrophes and hyphens in your parent or guardian's name")
		}
	}
	if parentNameDomainLike.MatchString(name) {
		return invalid("Use letters, spaces, apostrophes and hyphens in your parent or guardian's name")
	}
	return nil
}

// consentMail is a link to email once the transaction that stored it commits.
type consentMail struct {
	requestID, accountID, to, name, link string
	expires                              time.Time
	reminder                             bool
	// declinedOn is set when this parent declined before and is asked again.
	declinedOn *time.Time
}

// queueParentConsent stores a new request with its link, unless a parent
// already approved the account. A repeat of the newest open request to the
// same address inside the resend gap sends nothing (a retried call);
// idempotent says the age step is answering, not a resend button. Once a
// parent declined, a new link goes only to that parent, and says it is asked
// again; another address needs support. The account's state and the earlier
// links change only once the email is accepted (sendParentConsent).
func (s *Services) queueParentConsent(ctx context.Context, tx pgx.Tx, accountID, parent, parentName string, idempotent bool) (*consentMail, error) {
	state, err := repository.ParentConsentStateOf(ctx, tx, accountID)
	if err != nil {
		return nil, err
	}
	if state == repository.ParentConsentApproved {
		if idempotent {
			return nil, nil
		}
		return nil, conflict("parent_consent_not_needed", "A parent or guardian already approved this account")
	}
	if state == "" {
		// The first answer: held from now, even if the email fails.
		if err := repository.SetParentConsentState(ctx, tx, accountID, repository.ParentConsentPending); err != nil {
			return nil, err
		}
	}
	declinedBy, err := repository.DeclinedConsentEmail(ctx, tx, accountID)
	if err != nil {
		return nil, err
	}
	if declinedBy != "" && declinedBy != parent {
		return nil, declinedOnly(declinedBy)
	}
	now := s.Now()
	latest, err := repository.LatestConsentRequest(ctx, tx, accountID)
	switch {
	case errors.Is(err, repository.ErrNotFound):
	case err != nil:
		return nil, err
	default:
		recent := now.Sub(latest.CreatedAt) < parentConsentGap
		if recent && idempotent && latest.DecidedAt == nil && latest.ParentEmail == parent {
			return nil, nil
		}
		if recent {
			return nil, rateLimited(parentConsentGap-now.Sub(latest.CreatedAt), "Wait a few minutes before sending another link")
		}
	}
	n, err := repository.ConsentRequestsSince(ctx, tx, accountID, now.Add(-24*time.Hour))
	if err != nil {
		return nil, err
	}
	if n >= parentConsentPerDay {
		e := rateLimited(time.Hour, "Too many links sent today. Try again tomorrow")
		e.Details = map[string]any{"reason": "parent_consent_daily_limit"}
		return nil, e
	}
	if n, err = repository.ConsentRequestsTo(ctx, tx, accountID, parent, now.Add(-24*time.Hour)); err != nil {
		return nil, err
	}
	if n >= parentConsentPerAddress {
		e := rateLimited(time.Hour, "Too many links sent today. Try again tomorrow")
		e.Details = map[string]any{"reason": "parent_consent_daily_limit"}
		return nil, e
	}
	expires := now.Add(ParentConsentTTL).Truncate(time.Second)
	id, err := repository.InsertConsentRequest(ctx, tx, accountID, parent, parentName, now, expires)
	if err != nil {
		return nil, err
	}
	req, err := repository.LockConsentRequest(ctx, tx, id)
	if err != nil {
		return nil, err
	}
	m, err := s.consentMailFor(req, false)
	if err != nil {
		return nil, err
	}
	if declinedBy != "" {
		on, err := repository.DeclinedConsentAt(ctx, tx, accountID)
		if err != nil {
			return nil, err
		}
		m.declinedOn = &on
	}
	return m, nil
}

func (s *Services) consentMailFor(req *repository.ConsentRequest, reminder bool) (*consentMail, error) {
	token, err := auth.SignConsentLink(s.Config.Auth.SessionSecret, req.ID, req.ExpiresAt)
	if err != nil {
		return nil, err
	}
	// The token rides in the fragment, which a browser never sends, so no
	// server or load balancer log records it; the page posts it in a body.
	return &consentMail{requestID: req.ID, accountID: req.AccountID, to: req.ParentEmail, name: req.ParentName,
		link: s.Config.WebURL + "/parent-consent#" + token, expires: req.ExpiresAt, reminder: reminder}, nil
}

// sendParentConsent emails a queued link. Only once the email is accepted
// does the request count as sent: the account waits again (a declined one
// too) and every earlier sent link is replaced. A link that cannot be sent is
// removed and every earlier link keeps working. The account's state is read
// again, under its lock, before the link counts: a parent who approved or
// declined an earlier link while this email went out wins, a request closed
// meanwhile stays closed, and the new link is removed (a decline still lets
// only that parent be asked again). Of two links sent at once, the one whose
// email is accepted last works.
func (s *Services) sendParentConsent(ctx context.Context, m *consentMail) error {
	if m == nil {
		return nil
	}
	if s.Mailer == nil {
		s.dropConsentRequest(ctx, m.requestID)
		return newErr(http.StatusServiceUnavailable, "email_unavailable", "Email is not available right now")
	}
	if err := s.Mailer.Send(ctx, parentConsentMessage(m)); err != nil {
		slog.ErrorContext(ctx, "parent consent link not sent", "error", err)
		s.dropConsentRequest(ctx, m.requestID)
		return newErr(http.StatusServiceUnavailable, "email_unavailable", "We couldn't send the email. Please try again")
	}
	detached := context.WithoutCancel(ctx)
	var refused error
	err := s.DB.AsSystem(detached, func(tx pgx.Tx) error {
		state, err := repository.LockParentConsentState(detached, tx, m.accountID)
		if err != nil {
			return err
		}
		declinedBy, err := repository.DeclinedConsentEmail(detached, tx, m.accountID)
		if err != nil {
			return err
		}
		switch {
		case state == repository.ParentConsentApproved:
			refused = conflict("parent_consent_not_needed", "A parent or guardian already approved this account")
		case declinedBy != "" && declinedBy != m.to:
			refused = declinedOnly(declinedBy)
		}
		if refused == nil {
			_, err := repository.MarkConsentSent(detached, tx, m.requestID, s.Now())
			switch {
			case errors.Is(err, repository.ErrNotFound):
				// Closed while its email went out (the band changed): it decides nothing.
				refused = conflict("parent_consent_not_needed", "This account no longer needs a parent's approval")
			case err != nil:
				return err
			}
		}
		if refused != nil {
			return repository.DeleteConsentRequest(detached, tx, m.requestID)
		}
		return repository.SetParentConsentState(detached, tx, m.accountID, repository.ParentConsentPending)
	})
	if err != nil {
		return err
	}
	return refused
}

// declinedOnly refuses a new link to anyone but the parent who declined.
func declinedOnly(declinedBy string) error {
	e := conflict("parent_consent_declined", "Your parent or guardian declined. Only they can be asked again; to ask someone else, contact support")
	e.Details = map[string]any{"declined_by": declinedBy}
	return e
}

func (s *Services) dropConsentRequest(ctx context.Context, id string) {
	detached := context.WithoutCancel(ctx)
	if err := s.DB.AsSystem(detached, func(tx pgx.Tx) error { return repository.DeleteConsentRequest(detached, tx, id) }); err != nil {
		slog.ErrorContext(ctx, "unsent parent consent request not removed", "error", err)
	}
}

// parentConsentSlots is the email to the parent or guardian: what Apparule
// is, what approving allows, and the one link that decides it. It greets the
// parent by the name the child gave for them; nothing else the child typed
// (their own name or username) is in it, and the page behind the link says
// who asked.
func parentConsentSlots(m *consentMail) email.Slots {
	title := "Approve an Apparule account for someone in your care"
	paragraphs := []string{
		"Someone aged 13 to 17 gave this address as their parent or guardian when they joined Apparule, the fashion social app by Cuesoft. The page behind the button shows who asked.",
		"Apparule lets people follow designers, post looks, message each other, measure their body with the phone camera and order clothes made to their measurements.",
		"Until you approve, they cannot use Apparule, and nothing of theirs is shown to anyone.",
	}
	eyebrow := "Parent Approval"
	if m.declinedOn != nil {
		title = "Asked again: " + title
		paragraphs = append(paragraphs[:1], append([]string{fmt.Sprintf("You declined this account on %s. They asked you again; you can approve now, decline again or ignore this email.", consentDate(*m.declinedOn))}, paragraphs[1:]...)...)
	}
	if m.name != "" {
		paragraphs = append([]string{"Hello " + m.name + ","}, paragraphs...)
	}
	if m.reminder {
		title = "Reminder: " + title
		eyebrow = "Parent Approval Reminder"
	}
	return email.Slots{
		Title:      title,
		Preheader:  "Someone in your care asked to use Apparule. Approve or decline with one link.",
		Eyebrow:    eyebrow,
		Headline:   "Approve an account for someone in your care",
		Paragraphs: paragraphs,
		Button:     &email.Button{Label: "Approve or Decline", Href: m.link},
		Notes:      []string{fmt.Sprintf("You can answer once, and the link expires on %s. If you approve, you can withdraw your approval at any time from the same link. If you do not know who asked, decline or ignore this email.", consentDate(m.expires))},
		Reason:     "You get this email because someone gave this address as their parent or guardian on Apparule.",
	}
}

// parentConsentMessage draws parentConsentSlots; its subject is the slots' title.
func parentConsentMessage(m *consentMail) mail.Message {
	s := parentConsentSlots(m)
	return mail.Designed(m.to, s.Title, s)
}

// consentDate is how the email and the parent's page write a day: 13
// December 2026, in UTC.
func consentDate(t time.Time) string { return t.UTC().Format("2 January 2006") }

// ConsentLink is what the parent's page shows (POST /parent-consent/open).
type ConsentLink struct {
	// State is pending, approved, declined, expired or replaced (a newer link
	// was sent, so this one no longer decides anything).
	State     string       `json:"state"`
	Child     ConsentChild `json:"child"`
	ExpiresAt time.Time    `json:"expires_at"`
	DecidedAt *time.Time   `json:"decided_at"`
	// Allows is what approving lets the child do; until then they cannot use
	// Apparule. An approval can be withdrawn from the same link at any time.
	Allows  []string       `json:"allows"`
	Product ConsentProduct `json:"product"`
}

type ConsentChild struct {
	DisplayName string `json:"display_name"`
	Username    string `json:"username"`
}

type ConsentProduct struct {
	Name  string `json:"name"`
	Maker string `json:"maker"`
}

// ConsentDecision is the body of POST /parent-consent/open (the token) and
// POST /parent-consent/decision (the token and approve, decline or withdraw).
type ConsentDecision struct {
	Token    string `json:"token"`
	Decision string `json:"decision"`
}

var consentAllows = []string{"See looks, designers and events", "Post looks, stories and comments", "Message other people", "Measure their body with the phone camera", "Order clothes from designers"}

func (s *Services) consentView(req *repository.ConsentRequest, now time.Time) *ConsentLink {
	v := &ConsentLink{State: "pending", Child: ConsentChild{DisplayName: req.DisplayName, Username: req.Username},
		ExpiresAt: req.ExpiresAt, DecidedAt: req.DecidedAt, Allows: consentAllows,
		Product: ConsentProduct{Name: "Apparule", Maker: "Cuesoft"}}
	switch {
	case req.Decision != nil:
		v.State = *req.Decision
	case !req.ExpiresAt.After(now):
		v.State = "expired"
	}
	return v
}

// openConsentLink checks the link's signature, then reads its request. A link
// this server did not sign, or whose request is gone, is 404 alike.
func (s *Services) openConsentLink(ctx context.Context, tx pgx.Tx, token string) (*repository.ConsentRequest, error) {
	id, expires, err := auth.OpenConsentLink(s.Config.Auth.SessionSecret, token)
	if err != nil {
		return nil, ErrNotFound
	}
	req, err := repository.LockConsentRequest(ctx, tx, id)
	if errors.Is(err, repository.ErrNotFound) {
		return nil, ErrNotFound
	}
	if err != nil {
		return nil, err
	}
	if !req.ExpiresAt.Equal(expires) || req.SentAt == nil {
		return nil, ErrNotFound
	}
	return req, nil
}

// ParentConsentLink reads a link for the parent's page; no session is needed.
func (s *Services) ParentConsentLink(ctx context.Context, viewer *Principal, token string) (*ConsentLink, error) {
	var out *ConsentLink
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		req, err := s.openConsentLink(ctx, tx, token)
		if err != nil {
			return err
		}
		if viewer != nil && viewer.AccountID == req.AccountID {
			return forbidden("consent_self", "Only your parent or guardian can open this link")
		}
		out = s.consentView(req, s.Now())
		return nil
	})
	return out, err
}

// DecideParentConsent records the parent or guardian's answer from the link.
// The link decides once: a used, replaced or expired link changes nothing, and
// the child's own session can never answer for them. The one exception is
// the approving link: it can withdraw that approval at any time, which holds
// the account again as declined (only that parent can be asked again).
func (s *Services) DecideParentConsent(ctx context.Context, viewer *Principal, token string, in ConsentDecision) (*ConsentLink, error) {
	if in.Decision == "withdraw" {
		return s.withdrawParentConsent(ctx, viewer, token)
	}
	decision := map[string]string{"approve": repository.ParentConsentApproved, "decline": repository.ParentConsentDeclined}[in.Decision]
	if decision == "" {
		return nil, invalid("decision must be approve, decline or withdraw")
	}
	var out *ConsentLink
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		req, err := s.lockConsentLink(ctx, tx, viewer, token)
		if err != nil {
			return err
		}
		now := s.Now()
		view := s.consentView(req, now)
		switch view.State {
		case "approved", "declined":
			e := conflict("consent_already_decided", "This link has already been used")
			e.Details = map[string]any{"state": view.State}
			return e
		case "replaced":
			return newErr(http.StatusGone, "consent_link_replaced", "A newer link was sent; use the newest email")
		case "expired":
			return newErr(http.StatusGone, "consent_link_expired", "This link has expired")
		}
		band, err := repository.AgeBandOf(ctx, tx, req.AccountID)
		if err != nil {
			return err
		}
		if band != repository.AgeBand13to17 {
			return newErr(http.StatusGone, "consent_link_replaced", "This link no longer applies")
		}
		if err := repository.DecideConsentRequest(ctx, tx, req.ID, decision, now); err != nil {
			return err
		}
		if err := repository.SetParentConsentState(ctx, tx, req.AccountID, decision); err != nil {
			return err
		}
		if decision == repository.ParentConsentDeclined {
			if err := repository.EndSharesOfClient(ctx, tx, req.AccountID); err != nil {
				return err
			}
		}
		if decision == repository.ParentConsentApproved {
			held, err := repository.PendingDesignerRequests(ctx, tx, req.AccountID)
			if err != nil {
				return err
			}
			for _, h := range held {
				if err := notify(ctx, tx, note{To: req.AccountID, Kind: kindShareRequest, PayloadRef: h.DesignerUsername, RefKind: "account",
					Msg: say("n.share_request", "user", h.DesignerUsername)}); err != nil {
					return err
				}
			}
		}
		text := say("n.parent_approved")
		if decision == repository.ParentConsentDeclined {
			text = say("n.parent_declined")
		}
		if err := notify(ctx, tx, note{To: req.AccountID, Kind: "parent_consent_" + decision, PayloadRef: req.Username,
			RefKind: "account", Msg: text}); err != nil {
			return err
		}
		req.Decision, req.DecidedAt = &decision, &now
		out = s.consentView(req, now)
		return nil
	})
	return out, err
}

// withdrawParentConsent takes back the approval its link gave: the request
// reads declined, the account is held again, and the child is told.
func (s *Services) withdrawParentConsent(ctx context.Context, viewer *Principal, token string) (*ConsentLink, error) {
	var out *ConsentLink
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		req, err := s.lockConsentLink(ctx, tx, viewer, token)
		if err != nil {
			return err
		}
		if req.Decision == nil || *req.Decision != repository.ParentConsentApproved || req.State != repository.ParentConsentApproved {
			e := conflict("consent_not_approved", "Only an approval given from this link can be withdrawn")
			e.Details = map[string]any{"state": s.consentView(req, s.Now()).State}
			return e
		}
		now := s.Now()
		if err := repository.WithdrawConsentRequest(ctx, tx, req.ID, now); err != nil {
			return err
		}
		if err := repository.SetParentConsentState(ctx, tx, req.AccountID, repository.ParentConsentDeclined); err != nil {
			return err
		}
		if err := repository.EndSharesOfClient(ctx, tx, req.AccountID); err != nil {
			return err
		}
		if err := notify(ctx, tx, note{To: req.AccountID, Kind: "parent_consent_declined", PayloadRef: req.Username, RefKind: "account",
			Msg: say("n.parent_withdrew")}); err != nil {
			return err
		}
		declined := repository.ParentConsentDeclined
		req.Decision, req.DecidedAt = &declined, &now
		out = s.consentView(req, now)
		return nil
	})
	return out, err
}

// lockConsentLink opens a link to answer it: the account's state is locked
// before the request, in the order sendParentConsent takes them, so an answer
// and a new link being sent never interleave. The child's own session is
// refused.
func (s *Services) lockConsentLink(ctx context.Context, tx pgx.Tx, viewer *Principal, token string) (*repository.ConsentRequest, error) {
	id, _, err := auth.OpenConsentLink(s.Config.Auth.SessionSecret, token)
	if err != nil {
		return nil, ErrNotFound
	}
	accountID, err := repository.ConsentRequestAccount(ctx, tx, id)
	if errors.Is(err, repository.ErrNotFound) {
		return nil, ErrNotFound
	}
	if err != nil {
		return nil, err
	}
	if _, err := repository.LockParentConsentState(ctx, tx, accountID); err != nil {
		return nil, err
	}
	req, err := s.openConsentLink(ctx, tx, token)
	if err != nil {
		return nil, err
	}
	if viewer != nil && viewer.AccountID == req.AccountID {
		return nil, forbidden("consent_self", "Only your parent or guardian can answer this link")
	}
	return req, nil
}

// ParentConsentSweep runs hourly: one reminder for a link three days old (a
// reminder that could not be sent is tried again next hour), an expired link
// closed with a notice to the child, and old addresses forgotten.
func (s *Services) ParentConsentSweep(ctx context.Context) error {
	now := s.Now()
	var reminders []*consentMail
	expired := 0
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		due, err := repository.DueConsentReminders(ctx, tx, now.Add(-ParentConsentReminder), now)
		if err != nil {
			return err
		}
		for _, req := range due {
			m, err := s.consentMailFor(req, true)
			if err != nil {
				return err
			}
			if err := repository.MarkConsentReminded(ctx, tx, req.ID, now); err != nil {
				return err
			}
			reminders = append(reminders, m)
		}
		gone, err := repository.ExpiredConsentRequests(ctx, tx, now)
		if err != nil {
			return err
		}
		for _, req := range gone {
			if err := repository.DecideConsentRequest(ctx, tx, req.ID, "expired", now); err != nil {
				return err
			}
			if err := repository.EndSharesOfHeldClient(ctx, tx, req.AccountID); err != nil {
				return err
			}
			if err := notify(ctx, tx, note{To: req.AccountID, Kind: "parent_consent_expired", PayloadRef: req.Username, RefKind: "account",
				Msg: say("n.parent_expired")}); err != nil {
				return err
			}
			expired++
		}
		return nil
	})
	if err != nil {
		return err
	}
	sent := 0
	for _, m := range reminders {
		err := errors.New("email is not available")
		if s.Mailer != nil {
			err = s.Mailer.Send(ctx, parentConsentMessage(m))
		}
		if err != nil {
			slog.WarnContext(ctx, "parent consent reminder not sent", "error", err)
			if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error { return repository.UnmarkConsentReminded(ctx, tx, m.requestID) }); err != nil {
				return err
			}
			continue
		}
		sent++
	}
	var forgotten int64
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		forgotten, err = repository.ForgetConsentAddresses(ctx, tx, now.Add(-ParentConsentForget))
		return err
	}); err != nil {
		return err
	}
	slog.InfoContext(ctx, "parent consent swept", "step", "sweep", "reminded", sent, "expired", expired, "forgotten", forgotten)
	return nil
}

// AwaitingParent refuses a held account (13 to 17, not approved) everything
// but its Parent Approval screen (router.parentOpen), with one reason.
func AwaitingParent(p *Principal) error {
	if p != nil && p.AwaitingParent() {
		return forbidden("parent_consent_pending", "Your parent or guardian needs to approve your account first")
	}
	return nil
}
