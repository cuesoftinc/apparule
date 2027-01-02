package service

import (
	"context"
	"errors"
	"net/mail"
	"regexp"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/i18n"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// The notice that the Apparule terms change on 25 January 2027: one activity row per account, and a mail to each designer.
const (
	termsNoticeRef = "terms-2027-01-25"
	termsURL       = "https://terms.cuesoft.io/apparule/"
	// mailBatchLimit keeps one run far under the 300 mails a day all products share, with room for sign-in codes.
	mailBatchLimit = 100
)

// SendTermsNotice writes the activity row of every account that has none yet and returns how many. skip leaves out the accounts whose
// address matches it (our own test accounts). It sends no push.
func (s *Services) SendTermsNotice(ctx context.Context, skip string) (int64, error) {
	if err := checkSkip(skip); err != nil {
		return 0, err
	}
	var n int64
	err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		for _, lang := range i18n.Languages {
			added, err := repository.InsertTermsNotices(ctx, tx, repository.TermsNotice{Ref: termsNoticeRef, Language: lang, Default: lang == i18n.Default, Skip: skip,
				Text:   i18n.T(lang, "n.terms_update"),
				Params: map[string]string{"body": i18n.T(lang, "n.terms_update_body"), "link": i18n.T(lang, "n.terms_update_link"), "url": termsURL}})
			if err != nil {
				return err
			}
			n += added
		}
		return nil
	})
	return n, err
}

// MailTermsNotice queues the mail of up to limit designers who have the row and no mail yet, and returns how many, and how many more
// have an address no mail can reach (unreadable, or the placeholder of 0009): they are marked too and get none. Each is marked in the
// transaction that queues it, so a run that is repeated mails nobody twice.
func (s *Services) MailTermsNotice(ctx context.Context, skip string, limit int) (queued, unreachable int, err error) {
	if err := checkSkip(skip); err != nil {
		return 0, 0, err
	}
	if limit < 1 || limit > mailBatchLimit {
		return 0, 0, errors.New("a run mails 1 to 100 designers")
	}
	err = s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		due, err := repository.TakeTermsMails(ctx, tx, termsNoticeRef, skip, limit)
		if err != nil {
			return err
		}
		for _, d := range due {
			if _, err := mail.ParseAddress(d.Email); err != nil || strings.HasSuffix(strings.ToLower(d.Email), "@invalid") {
				unreachable++
				continue
			}
			if err := repository.Enqueue(ctx, tx, kafka.EventNotificationsCreated, d.AccountID, map[string]any{
				"notification_id": d.ID, "account_id": d.AccountID, "kind": repository.TermsUpdateKind, "created_at": d.CreatedAt.UTC().Format(time.RFC3339Nano), "text": d.Text,
				"recipient": map[string]any{"push_tokens": []string{}, "email": d.Email, "display_name": d.DisplayName, "language": i18n.Of(d.Language)},
			}); err != nil {
				return err
			}
			queued++
		}
		return nil
	})
	return queued, unreachable, err
}

func checkSkip(skip string) error {
	if skip == "" {
		return errors.New("name the test accounts to leave out")
	}
	_, err := regexp.Compile(skip)
	return err
}

// forOlderClients shows the terms row to a client that doesn't know its kind as a report decision, the one kind every installed app lists
// that opens Help and Support, where the terms are.
func forOlderClients(list []model.Notification) {
	for i := range list {
		if list[i].Kind == repository.TermsUpdateKind {
			list[i].Kind, list[i].Params = "report_update", map[string]string{}
		}
	}
}
