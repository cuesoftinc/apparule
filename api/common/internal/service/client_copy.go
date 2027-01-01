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
	customer string
	hash     string
	kind, to string
	designer string
	measures []mail.ClientCopyMeasure
	expires  time.Time
}

// errCopyUnavailable is the one answer for a copy that cannot go to an address because it opted out or already got its
// day's copies from every designer: which of the two, and whether anyone else sends there, stays in the server's log.
func errCopyUnavailable() error {
	return conflict("copy_unavailable", "We couldn't send this copy to this contact. Contact your client another way")
}

// SendClientCopy is POST /designer/clients/{id}/copy.
func (s *Services) SendClientCopy(ctx context.Context, p *Principal, clientID string, in ClientCopyInput) (*ClientCopySent, error) {
	if err := bookDesigner(p); err != nil {
		return nil, err
	}
	var job *copyJob
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		row, err := repository.GetClient(ctx, tx, p.WorkspaceID, clientID)
		if err != nil {
			return err
		}
		// A client who was asked for consent gets their copy only once they agreed, and then needs no tick. The check is made
		// under the client's consent lock, before the sessions are read.
		if err := repository.LockClientConsentCustomer(ctx, tx, clientID); err != nil {
			return err
		}
		agreed, err := s.requireClientConsent(ctx, tx, clientID)
		if err != nil {
			return err
		}
		if !agreed && !in.ConsentConfirmed {
			return invalid("Confirm that your client agreed to receive their measurements")
		}
		kind, to, err := copyRecipient(row.Contact, in.Channel)
		if err != nil {
			return err
		}
		if kind == "email" && s.Mailer == nil || kind == "sms" && s.SMS == nil {
			return newErr(http.StatusServiceUnavailable, kind+"_unavailable", "Sending is not available right now")
		}
		hash := s.copyHash(to)
		if err := repository.LockClientCopyActors(ctx, tx, clientID, hash); err != nil {
			return err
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
		if err := s.checkCopyLimits(ctx, tx, p, clientID, hash, now); err != nil {
			return err
		}
		display, err := s.designerLabel(ctx, tx, p)
		if err != nil {
			return err
		}
		job = &copyJob{customer: clientID, hash: hash, kind: kind, to: to, designer: display, expires: now.Add(clientCopyTTL).Truncate(time.Second)}
		for _, m := range latest {
			job.measures = append(job.measures, mail.ClientCopyMeasure{Name: m.Name, ValueCM: m.ValueCM, ToFloor: m.ToFloor, LessCertain: m.LessCertain})
		}
		snapshot := make([]model.Measurement, len(latest))
		for i, m := range latest {
			snapshot[i] = model.Measurement{Name: m.Name, ValueCM: m.ValueCM, ToFloor: m.ToFloor, LessCertain: m.LessCertain}
		}
		raw, err := json.Marshal(snapshot)
		if err != nil {
			return err
		}
		measuredAt := sessions[0].CreatedAt
		job.id, err = repository.InsertClientCopy(ctx, tx, clientID, p.AccountID, kind, hash, raw, &measuredAt, now, job.expires)
		return err
	})
	if err != nil {
		return nil, err
	}
	// The last check and the delivery run in one transaction that holds the client's and the recipient's locks and the
	// copy's row, so a revoke or opt-out committed before it stops the send and one that arrives after waits for it.
	detached := context.WithoutCancel(ctx)
	var refused error
	err = s.DB.AsSystem(detached, func(tx pgx.Tx) error {
		// The consent lock first, the order every other path takes it in, then the answer is read again: a withdrawal that
		// committed since the ask stops the send.
		if err := repository.LockClientConsentCustomer(detached, tx, job.customer); err != nil {
			return err
		}
		if err := repository.LockClientCopyActors(detached, tx, job.customer, job.hash); err != nil {
			return err
		}
		closed, err := repository.ClientCopyClosed(detached, tx, job.id)
		if err != nil {
			return err
		}
		if _, err := s.requireClientConsent(detached, tx, job.customer); err != nil {
			// Not agreed any more: nothing goes out, and the ask is removed.
			if derr := repository.DeleteClientCopy(detached, tx, job.id); derr != nil {
				return derr
			}
			refused = err
			return nil
		}
		if closed {
			slog.InfoContext(ctx, "client copy refused", "step", "client_copy", "reason", "closed_before_send")
			refused = errCopyUnavailable()
		} else {
			refused = s.deliverCopy(detached, job)
		}
		if refused != nil {
			return repository.DeleteClientCopy(detached, tx, job.id)
		}
		return repository.MarkClientCopySent(detached, tx, job.id, s.Now())
	})
	if err != nil {
		return nil, err
	}
	if refused != nil {
		return nil, refused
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
			slog.InfoContext(ctx, "client copy refused", "step", "client_copy", "reason", "opted_out", "client_id", clientID)
			return errCopyUnavailable()
		}
		n, err := repository.ClientCopiesTo(ctx, tx, hash, now.Add(-24*time.Hour))
		if err != nil {
			return err
		}
		if n >= clientCopyPerRecipient {
			slog.InfoContext(ctx, "client copy refused", "step", "client_copy", "reason", "recipient_limit", "client_id", clientID)
			return errCopyUnavailable()
		}
		return nil
	})
}

// RevokeClientCopies is DELETE /designer/clients/{id}/copy: every link already sent for this client stops showing
// their measurements. The client can be sent a new copy.
func (s *Services) RevokeClientCopies(ctx context.Context, p *Principal, clientID string) error {
	if err := bookDesigner(p); err != nil {
		return err
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		if _, err := repository.GetClient(ctx, tx, p.WorkspaceID, clientID); err != nil {
			return err
		}
		// The copies other members of the workspace sent are the caller's to stop too, but not theirs to read.
		return repository.Bypass(ctx, tx, func() error { return repository.RevokeClientCopies(ctx, tx, clientID, s.Now()) })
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
			// An opt-out reads stopped; a designer's revoke or a changed contact reads like an expired link.
			out.State = "expired"
			var stopped bool
			if err := repository.Bypass(ctx, tx, func() (err error) {
				stopped, err = repository.ClientCopyOptedOut(ctx, tx, row.RecipientHash)
				return err
			}); err != nil {
				return err
			}
			if stopped {
				out.State = "stopped"
			}
			return nil
		case !row.ExpiresAt.After(now):
			out.State = "expired"
			return nil
		}
		// Only what the copy was sent with: values taken later never show through an old link.
		if err := json.Unmarshal(row.Measurements, &out.Measurements); err != nil {
			return err
		}
		out.MeasuredAt = row.MeasuredAt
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
