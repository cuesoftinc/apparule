package service

import (
	"context"
	"strconv"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/ads"
	"github.com/cuesoftinc/apparule/api/common/internal/capability"
	"github.com/cuesoftinc/apparule/api/common/internal/i18n"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// prefFor maps a notification kind to the toggle that gates it (pages.md
// B7). Kinds without a toggle always go out.
func prefFor(kind string, p model.NotificationPrefs) bool {
	switch kind {
	case "quote":
		return p.Quotes
	case "status_change":
		return p.OrderStatus
	case "like":
		return p.Social && p.Likes
	case "comment":
		return p.Social && p.Comments
	case "follow":
		return p.Social && p.NewFollowers
	case "payout", kindPayoutsActive:
		return p.Payouts
	case "live_started":
		return p.LiveStarted
	case "event_reminder":
		return p.EventReminders
	case "message", "message_request", "story_reply":
		return p.Messages
	}
	return true
}

// delivers reports whether the recipient's switches let n through.
func delivers(n note, p model.NotificationPrefs) bool {
	return prefFor(n.Kind, p) && (!n.NewRequest || p.NewRequests)
}

type note struct {
	To         string // account id
	Kind       string
	PayloadRef string
	RefKind    string // request | post | session | account
	// Msg writes the line the recipient reads, in their language (say).
	Msg func(lang string) string
	// Params ride on the row for the client to lay it out from (an event reminder's event and day).
	Params   map[string]string
	Actor    *model.Actor
	ThumbKey *string
	Money    *money
	// Email marks money events, which commerce mirrors by email (§6.5).
	Email bool
	// NewRequest marks a designer's new order request, which the New
	// Requests switch also gates.
	NewRequest bool
}

// withFeeNote ends a refund note for a Paystack payment with the rule that the
// customer's processing fee is not refunded (owner, 15 Dec 2026): a refund
// returns the item price only.
func withFeeNote(msg func(string) string, provider string) func(string) string {
	if provider != "paystack" {
		return msg
	}
	return func(lang string) string { return msg(lang) + ". " + i18n.T(lang, "n.paystack_fee_not_refunded") }
}

// say is a note's text from the catalog: key and the name and value pairs its placeholders take.
func say(key string, args ...string) func(string) string {
	return func(lang string) string { return i18n.T(lang, key, args...) }
}

// shortDate is a day and its short month name in lang: "2 Jan".
func shortDate(lang string, t time.Time) string {
	return strconv.Itoa(t.Day()) + " " + i18n.T(lang, "month.short."+strconv.Itoa(int(t.Month())))
}

// textFor is the line the recipient reads, in their language.
func (n note) textFor(lang string) string { return n.Msg(i18n.Of(lang)) }

type money struct {
	Amount   int64  `json:"amount"`
	Currency string `json:"currency"`
}

// notify writes the NOTIFICATION row (the source of truth, data-model.md
// §6.4) in the caller's transaction, and queues its delivery for commerce.
// A disabled preference drops the event for that recipient, as in the mock.
func notify(ctx context.Context, tx pgx.Tx, n note) error {
	// Row-level security is lifted, and the recipient and their device tokens are read, in one round trip; the note
	// and the restore that closes it are one more each.
	to, err := repository.BeginNotify(ctx, tx, n.To)
	if err != nil {
		return err
	}
	if !delivers(n, to.Account.Prefs) {
		return to.Skip(ctx, tx)
	}
	text := n.textFor(to.Account.Language)
	id, at, err := repository.InsertNotification(ctx, tx, repository.NewNotification{
		AccountID: n.To, Kind: n.Kind, PayloadRef: n.PayloadRef, Text: text, Params: n.Params, Actor: n.Actor, ThumbKey: n.ThumbKey,
	})
	if err != nil {
		return err
	}
	tokens := to.Tokens
	if tokens == nil {
		tokens = []string{}
	}
	recipient := map[string]any{"push_tokens": tokens, "display_name": to.Account.DisplayName, "language": i18n.Of(to.Account.Language)}
	if n.Email && to.Account.Email != "" {
		recipient["email"] = to.Account.Email
	}
	msg := map[string]any{
		"notification_id": id, "account_id": n.To, "kind": n.Kind, "created_at": at.UTC().Format(time.RFC3339Nano),
		"ref": map[string]string{"kind": n.RefKind, "id": n.PayloadRef}, "text": text, "recipient": recipient,
	}
	if n.Money != nil {
		msg["money"] = n.Money
	}
	// A push lands on the store builds too: never a prompt to pay for
	// promotion or an ad amount there; the email keeps the full line.
	if push := ads.StoreText(n.Kind, text); push != text {
		msg["push_text"] = push
	}
	return to.Finish(ctx, tx, kafka.EventNotificationsCreated, n.To, msg)
}

// Notifications is the activity sheet (C10/B-activity) as the client asking
// reads it: handles is its capability.HandlesHeader, store its capability.StoreHeader, and a client that may not buy
// promotion is never told to pay for it or shown an ad amount. A held account
// (13 to 17, no parent's approval) lists only its parent approval notices,
// which its Parent Approval screen shows.
func (s *Services) Notifications(ctx context.Context, p *Principal, pg Paging, store, handles string) (any, error) {
	kinds := repository.VisibleKinds
	if p != nil && p.AwaitingParent() {
		kinds = repository.ParentConsentKinds
	}
	var list []model.Notification
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		var err error
		list, err = repository.ListNotifications(ctx, tx, p.AccountID, kinds, pg.Offset, pg.Limit+1, pg.Anchor, stripLinks)
		return err
	})
	if !capability.Handles(handles, capability.AnswerTermsUpdate) {
		forOlderClients(list)
	}
	buy := s.CapabilityReportFor(store).Has(capability.BuyPromotion)
	for i := range list {
		list[i].ThumbURL = s.thumb(ctx, list[i].ThumbKey)
		if !buy {
			list[i].Text = ads.StoreText(list[i].Kind, list[i].Text)
		}
	}
	return page(list, pg), err
}

func (s *Services) MarkNotificationsRead(ctx context.Context, p *Principal, ids []string) error {
	return s.as(ctx, p, func(tx pgx.Tx) error { return repository.MarkRead(ctx, tx, p.AccountID, ids) })
}

// DismissNotification deletes the caller's own notification; idempotent.
func (s *Services) DismissNotification(ctx context.Context, p *Principal, id string) error {
	return s.as(ctx, p, func(tx pgx.Tx) error { return repository.DeleteNotification(ctx, tx, p.AccountID, id) })
}

func (s *Services) SetDevice(ctx context.Context, p *Principal, token, platform string) error {
	if token == "" || (platform != "android" && platform != "ios" && platform != "web") {
		return invalid("token and platform (android|ios|web) are required")
	}
	return s.as(ctx, p, func(tx pgx.Tx) error { return repository.SetDeviceToken(ctx, tx, p.AccountID, token, platform) })
}

func (s *Services) RemoveDevice(ctx context.Context, p *Principal, token string) error {
	return s.as(ctx, p, func(tx pgx.Tx) error { return repository.DeleteDeviceToken(ctx, tx, p.AccountID, token) })
}

// paidProvider is the provider that took an order's payment, "" when none is recorded.
func paidProvider(o *repository.OrderRow) string {
	if o == nil || o.Payment == nil {
		return ""
	}
	return o.Payment.Provider
}
