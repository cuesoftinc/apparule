package service

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/i18n"
	"github.com/cuesoftinc/apparule/api/common/internal/mail"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/sms"
)

// ── Consent by link for shop customers (#404, #406; flows/designer.md section 7) ──
//
// A client-book entry with no Apparule account agrees, or declines, from a signed link sent to its contact. The link is
// the parent approval link's design (a signed single-purpose token in the fragment, decide once, withdraw from the same
// link) and the client copy link's sender and limits. Once a client has been asked, the latest answer decides whether
// the designer may measure them or send their copy.

const (
	clientConsentTTL          = 7 * 24 * time.Hour
	clientConsentGap          = 2 * time.Minute
	clientConsentPerDay       = 20
	clientConsentPerRecipient = 3
	clientConsentCoolingOff   = 7 * 24 * time.Hour
	clientConsentMaxMeasures  = 40
	// ClientConsentTextVersion is the version of the text the link's page shows. Bump it whenever the purposes or their
	// wording change: an answer made on an older text is refused, and every answer records the version it saw.
	ClientConsentTextVersion = "1"
)

// clientConsentPurposes are the three things a customer agrees to, in the order the page lists them: keep the
// measurements in the designer's client book, use them to make and fit garments, send the customer a copy.
var clientConsentPurposes = []string{"keep", "make", "copy"}

// ClientConsentInput is the body of POST /designer/clients/{id}/consent. Measures are the names the page will list;
// empty takes the names of the client's saved measurements.
type ClientConsentInput struct {
	Channel  string   `json:"channel"`
	Measures []string `json:"measures"`
}

// ClientConsentSent is what the designer is told once the link is on its way.
type ClientConsentSent struct {
	Channel   string    `json:"channel"`
	SentTo    string    `json:"sent_to"`
	ExpiresAt time.Time `json:"expires_at"`
}

// ClientConsentView is what the link's page shows (POST /client-consent/open and /decision). State is open,
// granted, declined, withdrawn or expired (which also reads a link a newer one replaced and one the designer
// cancelled); measures and purposes are empty unless the link can still be answered or was agreed.
type ClientConsentView struct {
	State       string             `json:"state"`
	ClientName  string             `json:"client_name"`
	Designer    ClientCopyDesigner `json:"designer"`
	Measures    []string           `json:"measures"`
	Purposes    []string           `json:"purposes"`
	TextVersion string             `json:"text_version"`
	ExpiresAt   time.Time          `json:"expires_at"`
	DecidedAt   *time.Time         `json:"decided_at"`
	AnsweredBy  *string            `json:"answered_by"`
	// WithdrawnAt is set on a replaced agreement the person has already withdrawn.
	WithdrawnAt *time.Time `json:"withdrawn_at"`
}

// ClientConsentToken is the body of POST /client-consent/open.
type ClientConsentToken struct {
	Token string `json:"token"`
}

// ClientConsentDecision is the body of POST /client-consent/decision: agree, decline or withdraw, with the version of
// the text the customer saw and, for agree and decline, the age they gave and who is answering.
type ClientConsentDecision struct {
	Token       string `json:"token"`
	Decision    string `json:"decision"`
	TextVersion string `json:"text_version"`
	AgeBand     string `json:"age_band"`
	AnsweredBy  string `json:"answered_by"`
}

// consentHash is the keyed hash an address is kept as for the per-address limit; the address itself is not stored.
func (s *Services) consentHash(to string) string {
	m := hmac.New(sha256.New, []byte(s.Config.Auth.SessionSecret))
	m.Write([]byte("client-consent-recipient\x00" + to))
	return hex.EncodeToString(m.Sum(nil))
}

// errConsentUnavailable is the one answer for a link that cannot go to an address that already got its day's links from
// every designer: whether anyone else sends there stays in the server's log.
func errConsentUnavailable() error {
	return conflict("consent_unavailable", "We couldn't send this request to this contact. Contact your client another way")
}

// consentRowState is the state of an ask at now: revoked reads withdrawn, a granted or declined answer stands, an
// unanswered one is pending until its link runs out, and a replaced or cancelled one is expired.
func consentRowState(r *repository.ClientConsentRow, now time.Time) string {
	switch {
	case r.SupersededAt != nil && r.Decision != nil && *r.Decision == repository.ConsentGranted:
		return "replaced"
	case r.RevokedAt != nil:
		return "withdrawn"
	case r.Decision != nil && *r.Decision == repository.ConsentGranted && r.SuspendedAt != nil && r.SuspensionResolvedAt == nil:
		return "suspended"
	case r.Decision != nil && *r.Decision == repository.ConsentGranted:
		return "granted"
	case r.Decision != nil && *r.Decision == repository.ConsentDeclined:
		return "declined"
	case r.Decision != nil, !r.ExpiresAt.After(now):
		return "expired"
	}
	return "pending"
}

func consentMeasures(raw []byte) []string {
	var out []string
	if err := json.Unmarshal(raw, &out); err != nil || out == nil {
		return []string{}
	}
	return out
}

// contactCurrent reports whether an ask went to the contact the client entry holds now. An agreement counts only
// while it does: after the designer changes the contact it is superseded, kept for history, and the designer needs a
// new agreement from the new contact.
func (s *Services) contactCurrent(r *repository.ClientConsentRow) bool {
	_, to, err := copyRecipient(r.ClientContact, r.Channel)
	return err == nil && s.consentHash(to) == r.RecipientHash
}

// consentState is the state the designer and the gate read: consentRowState, except that an agreement given to a
// contact that has since been replaced reads expired, so asking again is offered and measuring waits for it.
func (s *Services) consentState(r *repository.ClientConsentRow, now time.Time) string {
	state := consentRowState(r, now)
	if state == "replaced" || state == "granted" && !s.contactCurrent(r) {
		return "expired"
	}
	return state
}

// coolingOffEnd is when asking again becomes possible after a no or a withdrawal, nil when it already is.
func coolingOffEnd(r *repository.ClientConsentRow, state string, now time.Time) *time.Time {
	var ended *time.Time
	switch state {
	case "declined":
		ended = r.DecidedAt
	case "withdrawn":
		ended = r.RevokedAt
	}
	if ended == nil {
		return nil
	}
	until := ended.Add(clientConsentCoolingOff)
	if !until.After(now) {
		return nil
	}
	return &until
}

func (s *Services) clientConsentModel(r *repository.ClientConsentRow, now time.Time) *model.ClientConsent {
	c := &model.ClientConsent{State: s.consentState(r, now), Channel: r.Channel, Measures: consentMeasures(r.Measures),
		TextVersion: r.TextVersion, AnsweredBy: r.AnsweredBy, RequestedAt: r.CreatedAt, ExpiresAt: r.ExpiresAt, DecidedAt: r.DecidedAt, WithdrawnAt: r.RevokedAt}
	c.AskAgainAfter = coolingOffEnd(r, c.State, now)
	return c
}

// attachConsents adds each entry's consent state. It reads every member's asks, so the entries are the caller's own.
func (s *Services) attachConsents(ctx context.Context, tx pgx.Tx, ids []string, set func(id string, c *model.ClientConsent)) error {
	var latest map[string]*repository.ClientConsentRow
	if err := repository.Bypass(ctx, tx, func() (err error) {
		latest, err = repository.LatestClientConsents(ctx, tx, ids)
		return err
	}); err != nil {
		return err
	}
	now := s.Now()
	for id, r := range latest {
		set(id, s.clientConsentModel(r, now))
	}
	// An entry nobody asked yet takes the answer given for its contact in the workspace (a deleted and re-made client).
	var bare []string
	for _, id := range ids {
		if _, ok := latest[id]; !ok {
			bare = append(bare, id)
		}
	}
	inherited, err := s.inheritedConsentRows(ctx, tx, bare)
	if err != nil {
		return err
	}
	for id, row := range inherited {
		c := s.clientConsentModel(row, now)
		c.State, c.Inherited = inheritedState(row, now), true
		c.AskAgainAfter = coolingOffEnd(row, c.State, now)
		set(id, c)
	}
	return nil
}

// inheritedConsentRows is inheritedConsentRow for a page of entries in two queries, however many there are.
func (s *Services) inheritedConsentRows(ctx context.Context, tx pgx.Tx, ids []string) (map[string]*repository.ClientConsentRow, error) {
	if len(ids) == 0 {
		return nil, nil
	}
	contacts, err := repository.ClientContacts(ctx, tx, ids)
	if err != nil {
		return nil, err
	}
	hashes := map[string]string{}
	for id, contact := range contacts {
		if contact == "" {
			continue
		}
		if _, to, err := copyRecipient(contact, ""); err == nil {
			hashes[id] = s.consentHash(to)
		}
	}
	var rows map[string]*repository.ClientConsentRow
	err = repository.Bypass(ctx, tx, func() (err error) {
		rows, err = repository.LatestConsentsToRecipients(ctx, tx, hashes)
		return err
	})
	return rows, err
}

// clientConsentState is the state of the client's latest ask, "" when it was never asked.
func (s *Services) clientConsentState(ctx context.Context, tx pgx.Tx, customerID string) (string, error) {
	var latest map[string]*repository.ClientConsentRow
	if err := repository.Bypass(ctx, tx, func() (err error) {
		latest, err = repository.LatestClientConsents(ctx, tx, []string{customerID})
		return err
	}); err != nil {
		return "", err
	}
	if r := latest[customerID]; r != nil {
		return s.consentState(r, s.Now()), nil
	}
	return s.inheritedConsentState(ctx, tx, customerID)
}

// inheritedConsentState gates an entry nobody asked yet when its contact was already asked in the workspace, for a deleted
// entry or another one: deleting a client and making it again does not undo a no, or a pending ask. Whatever the earlier
// answer was, the new entry needs its own agreement, so an earlier agreement reads expired. The state is "" when the
// contact was never asked about.
func (s *Services) inheritedConsentState(ctx context.Context, tx pgx.Tx, customerID string) (string, error) {
	row, err := s.inheritedConsentRow(ctx, tx, customerID)
	if err != nil || row == nil {
		return "", err
	}
	return inheritedState(row, s.Now()), nil
}

// inheritedConsentRow is the newest ask, in the workspace, to the entry's contact made for another entry or a deleted one.
func (s *Services) inheritedConsentRow(ctx context.Context, tx pgx.Tx, customerID string) (*repository.ClientConsentRow, error) {
	contact, err := repository.ClientContact(ctx, tx, customerID)
	if err != nil || contact == "" {
		return nil, err
	}
	_, to, err := copyRecipient(contact, "")
	if err != nil {
		return nil, nil
	}
	var row *repository.ClientConsentRow
	err = repository.Bypass(ctx, tx, func() (err error) {
		row, err = repository.LatestConsentToRecipient(ctx, tx, customerID, s.consentHash(to))
		return err
	})
	return row, err
}

// inheritedState maps the earlier answer to what the new entry reads: a no, a withdrawal or a pending ask stand; an
// agreement does not carry over, so the entry needs a new one.
func inheritedState(row *repository.ClientConsentRow, now time.Time) string {
	switch state := consentRowState(row, now); state {
	case "granted", "suspended", "replaced":
		return "needs_agreement"
	default:
		return state
	}
}

// requireClientConsent refuses measuring a client or sending their copy once they were asked and have not agreed.
// A client who was never asked, or whose unanswered link the designer cancelled, works as before.
func (s *Services) requireClientConsent(ctx context.Context, tx pgx.Tx, customerID string) (granted bool, err error) {
	state, err := s.clientConsentState(ctx, tx, customerID)
	if err != nil {
		return false, err
	}
	switch state {
	case "":
		return false, nil
	case "granted":
		return true, nil
	}
	e := conflict("client_consent_required", "This client has not agreed yet. They can agree from the link you sent")
	e.Details = map[string]any{"state": state}
	return false, e
}

// holdClientConsent takes the client's consent lock, the one an answer and a withdrawal take, and refuses unless the client
// may be measured. The caller keeps the lock to the end of its transaction, so a withdrawal cannot land between this check
// and the write it guards. A client who was never asked, and the caller's own vault, pass.
func (s *Services) holdClientConsent(ctx context.Context, tx pgx.Tx, customerID string) error {
	if err := repository.LockClientConsentCustomer(ctx, tx, customerID); err != nil {
		return err
	}
	_, err := s.requireClientConsent(ctx, tx, customerID)
	return err
}

// holdClientSession is holdClientConsent for a write or a read-out of one session: the caller's own vault passes, a shop
// client's session needs the client's current agreement when they were asked. Every service path that changes, sends or
// exports a client's sessions calls it inside the transaction that does the work (TestClientDataRoutesAreGatedByConsent).
func (s *Services) holdClientSession(ctx context.Context, tx pgx.Tx, p *Principal, customerID string) error {
	if customerID == p.SelfCustomerID {
		return nil
	}
	return s.holdClientConsent(ctx, tx, customerID)
}

func cleanMeasures(in []string) ([]string, error) {
	seen := map[string]bool{}
	out := []string{}
	for _, n := range in {
		n = strings.TrimSpace(n)
		if !nameRe.MatchString(n) {
			return nil, invalid("Measurement names are snake_case")
		}
		if !seen[n] {
			seen[n] = true
			out = append(out, n)
		}
	}
	if len(out) > clientConsentMaxMeasures {
		return nil, invalid("Choose up to 40 measurements")
	}
	return out, nil
}

// designerLabel is the name a message to a client carries for the designer: the brand name, else the display name.
func (s *Services) designerLabel(ctx context.Context, tx pgx.Tx, p *Principal) (string, error) {
	_, display, err := repository.AccountNames(ctx, tx, p.AccountID)
	if err != nil {
		return "", err
	}
	brand, err := repository.DesignerBrandName(ctx, tx, p.AccountID)
	if err != nil {
		return "", err
	}
	if brand != "" {
		display = brand
	}
	if display == "" {
		display = p.Username
	}
	return display, nil
}

type consentJob struct {
	id, customer, hash, copyHash string
	kind, to                     string
	designer                     string
	measures                     []string
	expires                      time.Time
}

// AskClientConsent is POST /designer/clients/{id}/consent.
func (s *Services) AskClientConsent(ctx context.Context, p *Principal, clientID string, in ClientConsentInput) (*ClientConsentSent, error) {
	if err := bookDesigner(p); err != nil {
		return nil, err
	}
	measures, err := cleanMeasures(in.Measures)
	if err != nil {
		return nil, err
	}
	var job *consentJob
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := repository.GetClient(ctx, tx, p.WorkspaceID, clientID)
		if err != nil {
			return err
		}
		if row.LinkedAccountID != "" {
			return conflict("client_has_account", "This client shares from their own Apparule account, so no link is needed")
		}
		kind, to, err := copyRecipient(row.Contact, in.Channel)
		if err != nil {
			return err
		}
		if kind == "email" && s.Mailer == nil || kind == "sms" && s.SMS == nil {
			return newErr(http.StatusServiceUnavailable, kind+"_unavailable", "Sending is not available right now")
		}
		hash := s.consentHash(to)
		if err := repository.LockClientConsentCustomer(ctx, tx, clientID); err != nil {
			return err
		}
		if err := repository.LockClientConsentRecipient(ctx, tx, hash); err != nil {
			return err
		}
		if len(measures) == 0 {
			own, err := repository.ListSessions(ctx, tx, clientID, 0, 200)
			if err != nil {
				return err
			}
			sessions := make([]model.ClientSession, len(own))
			for i, r := range own {
				sessions[i] = clientSession(r, "tailor")
			}
			for _, m := range latestOf(sessions) {
				measures = append(measures, m.Name)
			}
			if len(measures) > clientConsentMaxMeasures {
				measures = measures[:clientConsentMaxMeasures]
			}
		}
		if len(measures) == 0 {
			return invalid("Choose which measurements to ask about")
		}
		now := s.Now()
		if err := s.checkConsentLimits(ctx, tx, p, clientID, hash, now); err != nil {
			return err
		}
		display, err := s.designerLabel(ctx, tx, p)
		if err != nil {
			return err
		}
		raw, err := json.Marshal(measures)
		if err != nil {
			return err
		}
		job = &consentJob{customer: clientID, hash: hash, copyHash: s.copyHash(to), kind: kind, to: to, designer: display, measures: measures,
			expires: now.Add(clientConsentTTL).Truncate(time.Second)}
		job.id, err = repository.InsertClientConsent(ctx, tx, clientID, p.AccountID, p.WorkspaceID, kind, hash, job.copyHash, raw, now, job.expires)
		return err
	})
	if err != nil {
		return nil, err
	}
	// The last check and the delivery run in one transaction that holds the client's lock and the ask's row, so a
	// cancel committed before it stops the send and one that arrives after waits for it.
	detached := context.WithoutCancel(ctx)
	var refused error
	err = s.DB.AsSystem(detached, func(tx pgx.Tx) error {
		if err := repository.LockClientConsentCustomer(detached, tx, job.customer); err != nil {
			return err
		}
		closed, err := repository.ClientConsentClosed(detached, tx, job.id)
		if err != nil {
			return err
		}
		if closed {
			slog.InfoContext(ctx, "client consent refused", "step", "client_consent", "reason", "closed_before_send")
			refused = errConsentUnavailable()
		} else {
			refused = s.deliverConsent(detached, job)
		}
		if refused != nil {
			return repository.DeleteClientConsent(detached, tx, job.id)
		}
		return repository.MarkClientConsentSent(detached, tx, job.id, s.Now())
	})
	if err != nil {
		return nil, err
	}
	if refused != nil {
		return nil, refused
	}
	slog.InfoContext(ctx, "client consent asked", "step", "client_consent", "request_id", job.id, "channel", job.kind)
	return &ClientConsentSent{Channel: job.kind, SentTo: maskContact(job.kind, job.to), ExpiresAt: job.expires}, nil
}

// checkConsentLimits refuses an ask to a client who already agreed or who declined or withdrew within a week, one that
// comes too soon after the last, and one past a designer's day count or an address's.
func (s *Services) checkConsentLimits(ctx context.Context, tx pgx.Tx, p *Principal, clientID, hash string, now time.Time) error {
	// An agreement given to an earlier contact does not stand in for the new one: the designer sends a new link there.
	var latest map[string]*repository.ClientConsentRow
	if err := repository.Bypass(ctx, tx, func() (err error) {
		latest, err = repository.LatestClientConsents(ctx, tx, []string{clientID})
		return err
	}); err != nil {
		return err
	}
	if r := latest[clientID]; r != nil && s.consentState(r, now) == "granted" {
		return conflict("consent_already_granted", "This client already agreed")
	} else if r != nil && consentRowState(r, now) == "suspended" {
		// Asking again would replace an agreement staff are reviewing.
		return conflict("consent_under_review", "This client's agreement is being reviewed by Apparule")
	}
	var ended, last *time.Time
	if err := repository.Bypass(ctx, tx, func() (err error) {
		if ended, err = repository.LastClientConsentEndAt(ctx, tx, clientID, p.AccountID, p.WorkspaceID, hash); err != nil {
			return err
		}
		last, err = repository.LastClientConsentAt(ctx, tx, clientID, p.AccountID, p.WorkspaceID, hash)
		return err
	}); err != nil {
		return err
	}
	if ended != nil && now.Sub(*ended) < clientConsentCoolingOff {
		e := conflict("consent_cooling_off", "This client said no recently. Wait a week before asking again")
		e.Details = map[string]any{"until": ended.Add(clientConsentCoolingOff)}
		return e
	}
	if last != nil && now.Sub(*last) < clientConsentGap {
		return rateLimited(clientConsentGap-now.Sub(*last), "Wait a few minutes before asking this client again")
	}
	n, err := repository.ClientConsentsBy(ctx, tx, p.AccountID, now.Add(-24*time.Hour))
	if err != nil {
		return err
	}
	if n >= clientConsentPerDay {
		e := rateLimited(time.Hour, "Too many requests sent today. Try again tomorrow")
		e.Details = map[string]any{"reason": "client_consent_daily_limit"}
		return e
	}
	return repository.Bypass(ctx, tx, func() error {
		n, err := repository.ClientConsentsTo(ctx, tx, hash, now.Add(-24*time.Hour))
		if err != nil {
			return err
		}
		if n >= clientConsentPerRecipient {
			slog.InfoContext(ctx, "client consent refused", "step", "client_consent", "reason", "recipient_limit", "client_id", clientID)
			return errConsentUnavailable()
		}
		return nil
	})
}

func (s *Services) deliverConsent(ctx context.Context, job *consentJob) error {
	token, err := auth.SignClientConsentLink(s.Config.Auth.SessionSecret, job.id, job.expires)
	if err != nil {
		return err
	}
	// The token rides in the fragment, which a browser never sends, so no log records it.
	link := s.Config.WebURL + "/client-consent#" + token
	lang := i18n.FromContext(ctx)
	if job.kind == "email" {
		if err := s.Mailer.Send(ctx, mail.ClientConsent(job.to, lang, job.designer, link, job.measures)); err != nil {
			slog.ErrorContext(ctx, "client consent not sent", "step", "client_consent", "channel", "email", "error", err)
			return newErr(http.StatusServiceUnavailable, "email_unavailable", "We couldn't send the email. Please try again")
		}
		return nil
	}
	text := i18n.T(lang, "sms.client_consent", "designer", job.designer, "link", link, "date", consentDate(job.expires))
	if err := s.SMS.Send(ctx, job.to, text); err != nil {
		slog.ErrorContext(ctx, "client consent not sent", "step", "client_consent", "channel", "sms", "error", err)
		switch {
		case sms.IsCode(err, sms.CodeBadRequest):
			return newErr(http.StatusUnprocessableEntity, "phone_rejected", "That number can't receive a text. Check it and try again")
		case sms.IsCode(err, sms.CodeRateLimited):
			return rateLimited(time.Minute, "Too many texts right now. Please try again in a minute")
		}
		return newErr(http.StatusServiceUnavailable, "sms_unavailable", "We couldn't send the text. Please try again")
	}
	return nil
}

// CancelClientConsent is DELETE /designer/clients/{id}/consent: the link that nobody answered stops working and the
// entry reads as never asked. An answer, a decline or a withdrawal is the customer's and stays.
func (s *Services) CancelClientConsent(ctx context.Context, p *Principal, clientID string) error {
	if err := bookDesigner(p); err != nil {
		return err
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		if _, err := repository.GetClient(ctx, tx, p.WorkspaceID, clientID); err != nil {
			return err
		}
		return repository.Bypass(ctx, tx, func() error {
			if err := repository.LockClientConsentCustomer(ctx, tx, clientID); err != nil {
				return err
			}
			return repository.CancelClientConsents(ctx, tx, clientID, s.Now())
		})
	})
}

// lockClientConsentLink checks a link's signature, then reads its ask. A link this server did not sign (or signed for another
// purpose), one whose ask is gone and one whose message never went out are 404 alike. The client's lock is taken first,
// the order the send takes it in, so an answer and a new link never interleave.
func (s *Services) lockClientConsentLink(ctx context.Context, tx pgx.Tx, token string) (*repository.ClientConsentRow, error) {
	id, expires, err := auth.OpenClientConsentLink(s.Config.Auth.SessionSecret, token)
	if err != nil {
		return nil, ErrNotFound
	}
	customerID, err := repository.ClientConsentCustomer(ctx, tx, id)
	if errors.Is(err, repository.ErrNotFound) {
		return nil, ErrNotFound
	}
	if err != nil {
		return nil, err
	}
	if err := repository.LockClientConsentCustomer(ctx, tx, customerID); err != nil {
		return nil, err
	}
	row, err := repository.LockClientConsent(ctx, tx, id)
	if errors.Is(err, repository.ErrNotFound) {
		return nil, ErrNotFound
	}
	if err != nil {
		return nil, err
	}
	if !row.ExpiresAt.Equal(expires) || row.SentAt == nil {
		return nil, ErrNotFound
	}
	return row, nil
}

// clientConsentView is what the link's page shows. A link to a contact the designer has since replaced shows nothing of
// the client or the designer: an agreement still in the record reads granted, so the page offers Withdraw and nothing
// else, and any other state reads expired.
func (s *Services) clientConsentView(r *repository.ClientConsentRow, now time.Time) *ClientConsentView {
	state := consentRowState(r, now)
	if state == "suspended" {
		state = "granted" // the person who agreed sees their agreement; the hold is between staff and the designer
	}
	if state == "replaced" || !s.contactCurrent(r) {
		if state != "granted" && state != "withdrawn" && state != "replaced" {
			state = "expired"
		}
		return &ClientConsentView{State: state, Measures: []string{}, Purposes: []string{}, TextVersion: ClientConsentTextVersion, ExpiresAt: r.ExpiresAt, DecidedAt: r.DecidedAt, WithdrawnAt: r.RevokedAt}
	}
	v := &ClientConsentView{State: state, ClientName: r.ClientName, Designer: ClientCopyDesigner{Username: r.DesignerUser, DisplayName: r.DesignerName},
		Measures: []string{}, Purposes: []string{}, TextVersion: ClientConsentTextVersion, ExpiresAt: r.ExpiresAt, DecidedAt: r.DecidedAt, AnsweredBy: r.AnsweredBy}
	if state == "pending" || state == "granted" {
		v.Measures, v.Purposes = consentMeasures(r.Measures), clientConsentPurposes
	}
	if state == "pending" {
		v.State = "open"
	}
	return v
}

// OpenClientConsent is POST /client-consent/open: the customer's page behind the link; no session is needed.
func (s *Services) OpenClientConsent(ctx context.Context, token string) (*ClientConsentView, error) {
	var out *ClientConsentView
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		row, err := s.lockClientConsentLink(ctx, tx, token)
		if err != nil {
			return err
		}
		now := s.Now()
		out = s.clientConsentView(row, now)
		if out.State == "open" {
			return repository.MarkClientConsentOpened(ctx, tx, row.ID, now)
		}
		return nil
	})
	return out, err
}

// DecideClientConsent is POST /client-consent/decision. The link decides once: a second answer, a replay and an
// answer on an expired or replaced link change nothing. A customer who agreed can withdraw from the same link at
// any time. Declining or withdrawing deletes what the designer holds for the client.
func (s *Services) DecideClientConsent(ctx context.Context, in ClientConsentDecision) (*ClientConsentView, error) {
	switch in.Decision {
	case "agree", "decline", "withdraw":
	default:
		return nil, invalid("decision must be agree, decline or withdraw")
	}
	var out *ClientConsentView
	var keys []string
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		row, err := s.lockClientConsentLink(ctx, tx, in.Token)
		if err != nil {
			return err
		}
		now := s.Now()
		state := consentRowState(row, now)
		if state == "suspended" {
			state = "granted"
		}
		// Withdrawing works on any agreement, whatever the contact is now: the designer cannot switch it off by editing the
		// contact. Nothing else is taken from a link to a replaced contact.
		if in.Decision != "withdraw" && !s.contactCurrent(row) {
			return ErrNotFound
		}
		if in.Decision == "withdraw" && state == "replaced" {
			// A later agreement replaced this one, so it no longer stands and nothing is deleted for it; the withdrawal is
			// recorded on it and the page says so.
			if row.RevokedAt != nil {
				out = s.clientConsentView(row, now)
				return nil
			}
			if err := repository.RevokeClientConsent(ctx, tx, row.ID, now); err != nil {
				return err
			}
			row.RevokedAt = &now
			out = s.clientConsentView(row, now)
			if row.DecidedAt == nil {
				return nil
			}
			// The same person agreed again: nothing more. A later agreement to another recipient means the designer
			// changed the contact and the new contact agreed. The withdrawal then deletes exactly what this agreement
			// covered: what was recorded from its answer up to that later agreement, and the copy links of the same
			// period. The current contact's agreement and what it covers are not touched. Staff are told, and the
			// person is told their data from that period was removed.
			conflict, err := repository.FirstConflictingConsent(ctx, tx, row.CustomerID, *row.DecidedAt, row.RecipientHash)
			if err != nil || conflict == nil {
				return err
			}
			start, err := repository.RunStart(ctx, tx, row.CustomerID, *row.DecidedAt, row.RecipientHash)
			if err != nil {
				return err
			}
			if keys, err = s.eraseClientDataBetween(ctx, tx, row.CustomerID, start, *conflict.DecidedAt, row.CopyHash, now); err != nil {
				return err
			}
			// The current agreement is not touched, but nothing is processed under it until staff have looked: it is
			// suspended, and staff uphold it (restored) or void it (withdrawn, with its data erased).
			standing, err := repository.StandingConsent(ctx, tx, row.CustomerID)
			if err != nil {
				return err
			}
			var held string
			if standing != nil {
				if err := repository.SuspendClientConsent(ctx, tx, standing.ID, now); err != nil {
					return err
				}
				held = " Consent id: " + standing.ID
			}
			if err := repository.LiveInsertSystemReport(ctx, tx, "account", row.DesignerID, "other",
				"Consent conflict: an agreement was withdrawn from an old link after the client's contact was changed and agreed from another address or number. The data recorded under the withdrawn agreement was erased and the current agreement is suspended for review: uphold restores it, void withdraws it and erases its data. Please review for steering. Client entry "+row.CustomerID+"."+held,
				row.DesignerUser); err != nil {
				return err
			}
			slog.InfoContext(ctx, "client consent conflict", "step", "client_consent", "request_id", row.ID, "decision", "withdrawn_conflict")
			withdrawn := *row
			withdrawn.SupersededAt, withdrawn.RevokedAt = nil, &now
			out = s.clientConsentView(&withdrawn, now)
			return s.tellDesigner(ctx, tx, row, "n.client_consent_withdrawn")
		}
		if in.Decision == "withdraw" {
			if state != "granted" {
				e := conflict("consent_not_granted", "Only an agreement given from this link can be withdrawn")
				e.Details = map[string]any{"state": state}
				return e
			}
			if err := repository.RevokeClientConsent(ctx, tx, row.ID, now); err != nil {
				return err
			}
			row.RevokedAt = &now
			if keys, err = s.eraseClientData(ctx, tx, row.CustomerID, now); err != nil {
				return err
			}
			slog.InfoContext(ctx, "client consent recorded", "step", "client_consent", "request_id", row.ID, "decision", "withdrawn")
			out = s.clientConsentView(row, now)
			return s.tellDesigner(ctx, tx, row, "n.client_consent_withdrawn")
		}
		switch state {
		case "granted", "declined", "withdrawn":
			e := conflict("consent_already_decided", "This link has already been used")
			e.Details = map[string]any{"state": state}
			return e
		case "expired", "replaced":
			return newErr(http.StatusGone, "consent_link_expired", "This link is no longer active. Ask for a new one")
		}
		if in.TextVersion != ClientConsentTextVersion {
			return conflict("consent_text_changed", "The text you saw has changed. Reload the page and read it again")
		}
		if err := checkConsentAnswerer(in); err != nil {
			return err
		}
		decision, note := repository.ConsentGranted, "n.client_consent_granted"
		if in.Decision == "decline" {
			decision, note = repository.ConsentDeclined, "n.client_consent_declined"
		}
		if err := repository.DecideClientConsent(ctx, tx, row.ID, decision, in.TextVersion, in.AgeBand, in.AnsweredBy, now); err != nil {
			return err
		}
		if decision == repository.ConsentGranted {
			if err := repository.SupersedeClientConsents(ctx, tx, row.CustomerID, row.ID, now); err != nil {
				return err
			}
		}
		row.Decision, row.DecidedAt, row.TextVersion, row.AgeBand, row.AnsweredBy = &decision, &now, &in.TextVersion, &in.AgeBand, &in.AnsweredBy
		if decision == repository.ConsentDeclined {
			if keys, err = s.eraseClientData(ctx, tx, row.CustomerID, now); err != nil {
				return err
			}
		}
		slog.InfoContext(ctx, "client consent recorded", "step", "client_consent", "request_id", row.ID, "decision", decision, "age_band", in.AgeBand, "answered_by", in.AnsweredBy)
		out = s.clientConsentView(row, now)
		return s.tellDesigner(ctx, tx, row, note)
	})
	if err != nil {
		return nil, err
	}
	// The stored photos go after the commit: storage is never called while a transaction holds a connection.
	for _, k := range keys {
		_ = s.Store.Delete(ctx, k)
	}
	return out, nil
}

// checkConsentAnswerer holds the age rules: an adult answers for themselves, a 13 to 17 customer is answered for by a
// parent or guardian, and under 13 nothing is kept, so only a decline is taken.
func checkConsentAnswerer(in ClientConsentDecision) error {
	switch in.AgeBand {
	case "18_plus":
		if in.AnsweredBy != "self" {
			return invalid("An adult answers for themselves")
		}
	case "13_17":
		if in.AnsweredBy != "parent" {
			return invalid("A parent or guardian answers for a customer under 18")
		}
	case "under_13":
		if in.Decision == "agree" {
			return newErr(http.StatusUnprocessableEntity, "consent_age_not_allowed", "Apparule does not keep measurements for anyone under 13")
		}
		if in.AnsweredBy != "self" && in.AnsweredBy != "parent" {
			return invalid("answered_by must be self or parent")
		}
	default:
		return invalid("age_band must be 18_plus, 13_17 or under_13")
	}
	return nil
}

// eraseClientData deletes what the designer holds for a client who said no or took it back: every measurement session
// with its photos, exports and training copies, and every copy link already sent. It returns the stored objects to
// delete once the transaction commits.
func (s *Services) eraseClientData(ctx context.Context, tx pgx.Tx, customerID string, now time.Time) ([]string, error) {
	keys, err := repository.ClientCaptureKeys(ctx, tx, customerID)
	if err != nil {
		return nil, err
	}
	trainKeys, err := s.dropTraining(ctx, tx, func() ([]string, error) {
		return repository.DeleteTrainingForCustomer(ctx, tx, customerID)
	})
	if err != nil {
		return nil, err
	}
	if err := repository.DeleteClientSessions(ctx, tx, customerID); err != nil {
		return nil, err
	}
	if err := repository.RevokeClientCopies(ctx, tx, customerID, now); err != nil {
		return nil, err
	}
	return append(keys, trainKeys...), nil
}

// eraseClientDataBetween is eraseClientData for what one agreement covered: the sessions recorded from the start of the unbroken run of agreements to its recipient up to
// the next agreement given to another recipient, and every copy whose measurements fall in that window or that went to the recipient. It returns the stored objects to
// delete once the transaction commits.
func (s *Services) eraseClientDataBetween(ctx context.Context, tx pgx.Tx, customerID string, from, to time.Time, copyHash string, now time.Time) ([]string, error) {
	sessions, err := repository.ClientSessionsBetween(ctx, tx, customerID, from, to)
	if err != nil {
		return nil, err
	}
	var keys []string
	if len(sessions) > 0 {
		if keys, err = repository.SessionObjectKeys(ctx, tx, sessions); err != nil {
			return nil, err
		}
		trainKeys, err := s.dropTraining(ctx, tx, func() ([]string, error) {
			return repository.DeleteTrainingForSessions(ctx, tx, sessions)
		})
		if err != nil {
			return nil, err
		}
		keys = append(keys, trainKeys...)
		if err := repository.DeleteSessionsByID(ctx, tx, sessions); err != nil {
			return nil, err
		}
	}
	if err := repository.RevokeClientCopiesCovering(ctx, tx, customerID, from, to, copyHash, now); err != nil {
		return nil, err
	}
	return keys, nil
}

// tellDesigner writes the activity row that tells the designer the customer's answer.
func (s *Services) tellDesigner(ctx context.Context, tx pgx.Tx, row *repository.ClientConsentRow, key string) error {
	return notify(ctx, tx, note{To: row.DesignerID, Kind: kindClientConsent, PayloadRef: row.CustomerID, RefKind: "customer",
		Msg: say(key, "client", row.ClientName)})
}

// ClientConsentReview is what the staff routes answer: the agreement and where staff left it.
type ClientConsentReview struct {
	ID      string `json:"id"`
	Outcome string `json:"outcome"`
}

// UpholdClientConsent is POST /moderation/consents/{id}/uphold: staff looked at a suspended agreement and found it
// genuine. It counts again. The report that raised it is closed and an audit line names the staff account.
func (s *Services) UpholdClientConsent(ctx context.Context, p *Principal, id string) (*ClientConsentReview, error) {
	return s.reviewClientConsent(ctx, p, id, "upheld")
}

// VoidClientConsent is POST /moderation/consents/{id}/void: staff found the agreement was not the client's. It is
// withdrawn and what it covers is erased: every session recorded from its answer, and the copies of that data or sent to
// its recipient. The designer needs a fresh yes.
func (s *Services) VoidClientConsent(ctx context.Context, p *Principal, id string) (*ClientConsentReview, error) {
	return s.reviewClientConsent(ctx, p, id, "voided")
}

func (s *Services) reviewClientConsent(ctx context.Context, p *Principal, id, outcome string) (*ClientConsentReview, error) {
	if err := requireStaff(p); err != nil {
		return nil, err
	}
	var keys []string
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		customerID, err := repository.ClientConsentCustomer(ctx, tx, id)
		if err != nil {
			return ErrNotFound
		}
		if err := repository.LockClientConsentCustomer(ctx, tx, customerID); err != nil {
			return err
		}
		row, err := repository.LockClientConsent(ctx, tx, id)
		if err != nil {
			return ErrNotFound
		}
		if err := refuseOwnCase(p, row.DesignerID); err != nil { // DesignerID is the designer's account
			return err
		}
		if consentRowState(row, s.Now()) != "suspended" {
			return conflict("consent_not_suspended", "This agreement is not waiting for review")
		}
		now := s.Now()
		if err := repository.ResolveClientConsentSuspension(ctx, tx, id, outcome, now); err != nil {
			return err
		}
		if outcome == "voided" {
			if keys, err = s.eraseClientDataBetween(ctx, tx, customerID, *row.DecidedAt, now.Add(24*365*time.Hour), row.CopyHash, now); err != nil {
				return err
			}
			if err := s.tellDesigner(ctx, tx, row, "n.client_consent_withdrawn"); err != nil {
				return err
			}
		}
		if err := repository.CloseConsentConflictReport(ctx, tx, id, p.AccountID, now); err != nil {
			return err
		}
		slog.InfoContext(ctx, "client consent reviewed", "step", "client_consent_review", "request_id", id, "decision", outcome, "staff_id", p.AccountID)
		return nil
	})
	if err != nil {
		return nil, err
	}
	for _, k := range keys {
		_ = s.Store.Delete(ctx, k)
	}
	return &ClientConsentReview{ID: id, Outcome: outcome}, nil
}

// holdClientRead refuses showing what is held for a client whose agreement is suspended for staff review.
func (s *Services) holdClientRead(ctx context.Context, tx pgx.Tx, p *Principal, customerID string) error {
	if customerID == p.SelfCustomerID {
		return nil
	}
	state, err := s.clientConsentState(ctx, tx, customerID)
	if err != nil {
		return err
	}
	if state == "suspended" {
		e := conflict("client_consent_required", "This client's agreement is under review")
		e.Details = map[string]any{"state": state}
		return e
	}
	return nil
}
