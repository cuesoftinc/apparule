package service

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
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

// ── Sending a client their copy (R21) ───────────────────────────────────
//
// A client with no Apparule account gets their measurements as an email or a
// text to the contact on their entry, with a signed link that shows them for
// a fortnight and needs no account. The designer confirms the client agreed
// to receive it; the recipient can stop copies from every designer from the
// link. The limits follow the parent approval link's: a gap per client, a day's
// count per designer and per address.

const (
	clientCopyTTL          = 14 * 24 * time.Hour
	clientCopyGap          = 2 * time.Minute
	clientCopyPerDay       = 40
	clientCopyPerRecipient = 3
)

// ClientCopyInput is the body of POST /designer/clients/{id}/copy. Channel is
// email or text; empty takes the kind of contact on the entry.
type ClientCopyInput struct {
	Channel          string `json:"channel"`
	ConsentConfirmed bool   `json:"consent_confirmed"`
}

// ClientCopySent is what the designer is told once the copy is on its way.
type ClientCopySent struct {
	Channel   string    `json:"channel"`
	SentTo    string    `json:"sent_to"`
	ExpiresAt time.Time `json:"expires_at"`
}

// ClientCopyView is what the link's page shows (POST /client-copy/open).
type ClientCopyView struct {
	// State is open, expired or stopped (the recipient opted out).
	State        string              `json:"state"`
	ClientName   string              `json:"client_name"`
	Designer     ClientCopyDesigner  `json:"designer"`
	ExpiresAt    time.Time           `json:"expires_at"`
	MeasuredAt   *time.Time          `json:"measured_at"`
	Measurements []model.Measurement `json:"measurements"`
}

type ClientCopyDesigner struct {
	Username    string `json:"username"`
	DisplayName string `json:"display_name"`
}

// ClientCopyToken is the body of POST /client-copy/open and /client-copy/opt-out.
type ClientCopyToken struct {
	Token string `json:"token"`
}

// copyRecipient reads the contact of an entry as the address a copy goes to: an
// email address, or a phone number with its country code. Anything else is none.
func copyRecipient(contact, channel string) (kind, to string, err error) {
	contact = strings.TrimSpace(contact)
	if contact == "" {
		return "", "", invalid("Save an email address or a phone number with its country code for this client first")
	}
	if email := auth.NormalizeEmail(contact); auth.ValidEmail(email) {
		kind, to = "email", email
	} else if phone, ok := sms.NormalizePhone(contact); ok {
		kind, to = "sms", phone
	} else {
		return "", "", invalid("The contact must be an email address or a phone number with its country code")
	}
	if channel != "" && channel != kind && !(channel == "text" && kind == "sms") {
		return "", "", invalid("This client's contact is " + map[string]string{"email": "an email address", "sms": "a phone number"}[kind])
	}
	return kind, to, nil
}

// copyHash is the keyed hash a recipient is kept as: one address is one hash
// whichever designer sent to it, and the address itself is not stored.
func (s *Services) copyHash(to string) string {
	m := hmac.New(sha256.New, []byte(s.Config.Auth.SessionSecret))
	m.Write([]byte("client-copy-recipient\x00" + to))
	return hex.EncodeToString(m.Sum(nil))
}

// maskContact shows enough of a contact to recognise it: "a***@example.com" or "+234 *** 678".
func maskContact(kind, to string) string {
	if kind == "email" {
		at := strings.LastIndexByte(to, '@')
		return to[:1] + "***" + to[at:]
	}
	return to[:min(4, len(to))] + " *** " + to[max(len(to)-3, 0):]
}

type copyJob struct {
	id       string
	kind, to string
	designer string
	measures []mail.ClientCopyMeasure
	expires  time.Time
}

// SendClientCopy is POST /designer/clients/{id}/copy.
func (s *Services) SendClientCopy(ctx context.Context, p *Principal, clientID string, in ClientCopyInput) (*ClientCopySent, error) {
	if err := bookDesigner(p); err != nil {
		return nil, err
	}
	if !in.ConsentConfirmed {
		return nil, invalid("Confirm that your client agreed to receive their measurements")
	}
	var job *copyJob
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := repository.GetClient(ctx, tx, p.WorkspaceID, clientID)
		if err != nil {
			return err
		}
		kind, to, err := copyRecipient(row.Contact, in.Channel)
		if err != nil {
			return err
		}
		if kind == "email" && s.Mailer == nil || kind == "sms" && s.SMS == nil {
			return newErr(http.StatusServiceUnavailable, kind+"_unavailable", "Sending is not available right now")
		}
		own, err := repository.ListSessions(ctx, tx, clientID, 0, 200)
		if err != nil {
			return err
		}
		sessions := make([]model.ClientSession, len(own))
		for i, r := range own {
			sessions[i] = clientSession(r, "tailor")
		}
		latest := latestOf(sessions)
		if len(latest) == 0 {
			return conflict("nothing_to_send", "Take measurements for this client before sending their copy")
		}
		now := s.Now()
		hash := s.copyHash(to)
		if err := s.checkCopyLimits(ctx, tx, p, clientID, hash, now); err != nil {
			return err
		}
		_, display, err := repository.AccountNames(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		if display == "" {
			display = p.Username
		}
		job = &copyJob{kind: kind, to: to, designer: display, expires: now.Add(clientCopyTTL).Truncate(time.Second)}
		for _, m := range latest {
			job.measures = append(job.measures, mail.ClientCopyMeasure{Name: m.Name, ValueCM: m.ValueCM})
		}
		job.id, err = repository.InsertClientCopy(ctx, tx, clientID, p.AccountID, kind, hash, now, job.expires)
		return err
	})
	if err != nil {
		return nil, err
	}
	if err := s.deliverCopy(ctx, job); err != nil {
		s.dropClientCopy(ctx, job.id)
		return nil, err
	}
	detached := context.WithoutCancel(ctx)
	if err := s.DB.AsSystem(detached, func(tx pgx.Tx) error {
		return repository.MarkClientCopySent(detached, tx, job.id, s.Now())
	}); err != nil {
		return nil, err
	}
	return &ClientCopySent{Channel: job.kind, SentTo: maskContact(job.kind, job.to), ExpiresAt: job.expires}, nil
}

// checkCopyLimits refuses a copy that comes too soon after the last one to this client, past a designer's
// day count, past an address's, or to an address that opted out.
func (s *Services) checkCopyLimits(ctx context.Context, tx pgx.Tx, p *Principal, clientID, hash string, now time.Time) error {
	last, err := repository.LastClientCopyAt(ctx, tx, clientID)
	if err != nil {
		return err
	}
	if last != nil && now.Sub(*last) < clientCopyGap {
		return rateLimited(clientCopyGap-now.Sub(*last), "Wait a few minutes before sending this client another copy")
	}
	n, err := repository.ClientCopiesBy(ctx, tx, p.AccountID, now.Add(-24*time.Hour))
	if err != nil {
		return err
	}
	if n >= clientCopyPerDay {
		e := rateLimited(time.Hour, "Too many copies sent today. Try again tomorrow")
		e.Details = map[string]any{"reason": "client_copy_daily_limit"}
		return e
	}
	return repository.Bypass(ctx, tx, func() error {
		if out, err := repository.ClientCopyOptedOut(ctx, tx, hash); err != nil {
			return err
		} else if out {
			return conflict("copy_opted_out", "This person asked not to receive copies of their measurements")
		}
		n, err := repository.ClientCopiesTo(ctx, tx, hash, now.Add(-24*time.Hour))
		if err != nil {
			return err
		}
		if n >= clientCopyPerRecipient {
			e := rateLimited(time.Hour, "This contact got enough copies today. Try again tomorrow")
			e.Details = map[string]any{"reason": "client_copy_recipient_limit"}
			return e
		}
		return nil
	})
}

func (s *Services) deliverCopy(ctx context.Context, job *copyJob) error {
	token, err := auth.SignCopyLink(s.Config.Auth.SessionSecret, job.id, job.expires)
	if err != nil {
		return err
	}
	// The token rides in the fragment, which a browser never sends, so no log records it.
	link := s.Config.WebURL + "/client-copy#" + token
	lang := i18n.FromContext(ctx)
	if job.kind == "email" {
		if err := s.Mailer.Send(ctx, mail.ClientCopy(job.to, lang, job.designer, link, job.measures)); err != nil {
			slog.ErrorContext(ctx, "client copy not sent", "step", "client_copy", "channel", "email", "error", err)
			return newErr(http.StatusServiceUnavailable, "email_unavailable", "We couldn't send the email. Please try again")
		}
		return nil
	}
	text := i18n.T(lang, "sms.client_copy", "designer", job.designer, "link", link, "date", consentDate(job.expires))
	if err := s.SMS.Send(ctx, job.to, text); err != nil {
		slog.ErrorContext(ctx, "client copy not sent", "step", "client_copy", "channel", "sms", "error", err)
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

func (s *Services) dropClientCopy(ctx context.Context, id string) {
	detached := context.WithoutCancel(ctx)
	if err := s.DB.AsSystem(detached, func(tx pgx.Tx) error { return repository.DeleteClientCopy(detached, tx, id) }); err != nil {
		slog.ErrorContext(ctx, "unsent client copy not removed", "step", "client_copy", "error", err)
	}
}

// lockCopyLink checks a link's signature, then reads its copy. A link this server did not sign, one whose copy is
// gone and one whose message never went out are 404 alike.
func (s *Services) lockCopyLink(ctx context.Context, tx pgx.Tx, token string) (*repository.ClientCopyRow, error) {
	id, expires, err := auth.OpenCopyLink(s.Config.Auth.SessionSecret, token)
	if err != nil {
		return nil, ErrNotFound
	}
	row, err := repository.LockClientCopy(ctx, tx, id)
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

// OpenClientCopy is POST /client-copy/open: the client's page behind the link; no session is needed.
func (s *Services) OpenClientCopy(ctx context.Context, token string) (*ClientCopyView, error) {
	var out *ClientCopyView
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		row, err := s.lockCopyLink(ctx, tx, token)
		if err != nil {
			return err
		}
		now := s.Now()
		out = &ClientCopyView{State: "open", ClientName: row.ClientName, ExpiresAt: row.ExpiresAt,
			Designer: ClientCopyDesigner{Username: row.DesignerUser, DisplayName: row.DesignerName}, Measurements: []model.Measurement{}}
		switch {
		case row.RevokedAt != nil:
			out.State = "stopped"
			return nil
		case !row.ExpiresAt.After(now):
			out.State = "expired"
			return nil
		}
		own, err := repository.ListSessions(ctx, tx, row.CustomerID, 0, 200)
		if err != nil {
			return err
		}
		sessions := make([]model.ClientSession, len(own))
		for i, r := range own {
			sessions[i] = clientSession(r, "tailor")
		}
		out.Measurements = latestOf(sessions)
		if len(sessions) > 0 {
			out.MeasuredAt = &sessions[0].CreatedAt
		}
		return repository.MarkClientCopyOpened(ctx, tx, row.ID, now)
	})
	return out, err
}

// OptOutOfClientCopies is POST /client-copy/opt-out: the recipient stops copies from every designer. It works on
// an expired link too, and a second call changes nothing.
func (s *Services) OptOutOfClientCopies(ctx context.Context, token string) (*ClientCopyView, error) {
	var out *ClientCopyView
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		row, err := s.lockCopyLink(ctx, tx, token)
		if err != nil {
			return err
		}
		if err := repository.OptOutOfClientCopies(ctx, tx, row.RecipientHash, s.Now()); err != nil {
			return err
		}
		out = &ClientCopyView{State: "stopped", ClientName: row.ClientName, ExpiresAt: row.ExpiresAt, Measurements: []model.Measurement{},
			Designer: ClientCopyDesigner{Username: row.DesignerUser, DisplayName: row.DesignerName}}
		return nil
	})
	return out, err
}
