package service

import (
	"context"
	"errors"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/currency"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

const maxBookingDays = 30

// BookingInput is the body of POST /models/{username}/bookings.
type BookingInput struct {
	StartsOn       string  `json:"starts_on"`
	EndsOn         string  `json:"ends_on"`
	EventID        *string `json:"event_id"`
	Note           string  `json:"note"`
	RateOfferMinor *int64  `json:"rate_offer_minor"`
	Currency       *string `json:"currency"`
}

func dateTaken() *Error {
	return conflict("date_taken", "This model is already booked for those dates")
}

func (s *Services) BookModel(ctx context.Context, p *Principal, username, key string, in BookingInput) (*model.Booking, error) {
	return Idempotent(ctx, s, p, "models.book:"+strings.ToLower(username), key, in, func() (*model.Booking, error) { return s.bookModel(ctx, p, username, in) })
}

func (s *Services) bookModel(ctx context.Context, p *Principal, username string, in BookingInput) (*model.Booking, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if p.DesignerID == nil && !p.IsOrganiser() {
		return nil, forbiddenReason("booker_required", "Booking models is for designer and organiser accounts", nil)
	}
	if p.Minor() {
		return nil, forbiddenReason("age_band", "Booking models is for accounts aged 18 and over", nil)
	}
	from, err := time.Parse("2006-01-02", in.StartsOn)
	if err != nil {
		return nil, invalid("starts_on must be a date such as 2026-12-12")
	}
	to := from
	if in.EndsOn != "" {
		if to, err = time.Parse("2006-01-02", in.EndsOn); err != nil {
			return nil, invalid("ends_on must be a date such as 2026-12-12")
		}
	}
	today := s.Now().UTC().Truncate(24 * time.Hour)
	switch {
	case from.Before(today):
		return nil, invalid("Pick dates from today on")
	case to.Before(from):
		return nil, invalid("ends_on can't be before starts_on")
	case to.Sub(from) > maxBookingDays*24*time.Hour:
		return nil, invalid("A booking spans at most 30 days")
	}
	note := strings.TrimSpace(in.Note)
	if utf8.RuneCountInString(note) > 500 || hasControl(note, true) {
		return nil, invalid("Note is at most 500 characters")
	}
	var cur *string
	if (in.RateOfferMinor == nil) != (in.Currency == nil) {
		return nil, invalid("A rate offer needs an amount and a currency")
	}
	if in.RateOfferMinor != nil {
		code := strings.ToUpper(strings.TrimSpace(*in.Currency))
		if *in.RateOfferMinor < 0 || !currency.Known(code) {
			return nil, invalid("rate_offer_minor must be an amount in a supported currency")
		}
		cur = &code
	}
	if in.EventID != nil && !validUUID(*in.EventID) {
		return nil, invalid("event_id must be one of your events")
	}
	var out *model.Booking
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		m, err := repository.ModelByUsername(ctx, tx, strings.TrimPrefix(username, "@"))
		if err != nil {
			return err
		}
		if err := s.shownModel(ctx, tx, p, m); err != nil {
			return err
		}
		if m.AccountID == p.AccountID {
			return invalid("You can't book yourself")
		}
		if !m.Bookable {
			return conflict("not_bookable", "This model isn't taking bookings")
		}
		if in.EventID != nil {
			e, err := s.loadEvent(ctx, tx, p, *in.EventID, false)
			if errors.Is(err, repository.ErrNotFound) || err == nil && !ownsEvent(e, p) {
				return invalid("event_id must be one of your events")
			}
			if err != nil {
				return err
			}
		}
		if err := repository.LockModelProfile(ctx, tx, m.AccountID); err != nil {
			return err
		}
		if dup, err := repository.PendingBookingExists(ctx, tx, m.AccountID, p.AccountID, from, to); err != nil {
			return err
		} else if dup {
			return conflict("already_requested", "You already asked for those dates")
		}
		if taken, err := repository.BookedOverlap(ctx, tx, m.AccountID, from, to, ""); err != nil {
			return err
		} else if taken {
			return dateTaken()
		}
		id, err := repository.InsertBooking(ctx, tx, repository.BookingWrite{ModelID: m.AccountID, RequesterID: p.AccountID, EventID: in.EventID,
			StartsOn: from, EndsOn: to, Note: note, RateOfferMinor: in.RateOfferMinor, Currency: cur})
		if err != nil {
			return err
		}
		actor, err := actorOf(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		if err := notify(ctx, tx, bookingNote(m.AccountID, "booking_request", say("n.booking_request", "user", actor.Username, "date", in.StartsOn), actor)); err != nil {
			return err
		}
		b, err := repository.BookingByID(ctx, tx, id, false)
		if err != nil {
			return err
		}
		out = &b.Booking
		return nil
	})
	if err != nil {
		return nil, err
	}
	return s.bookingOut(ctx, out), nil
}

// bookingNote is a booking notice: the other party's account is the reference.
func bookingNote(to, kind string, text func(string) string, actor *model.Actor) note {
	return note{To: to, Kind: kind, PayloadRef: actor.AccountID, RefKind: "account", Msg: text, Actor: actor}
}

func (s *Services) bookingOut(ctx context.Context, b *model.Booking) *model.Booking {
	if b.Event != nil {
		b.Event.CoverURL = s.thumb(ctx, b.Event.CoverKey)
	}
	return b
}

// MyBookings is GET /me/bookings?as=model|requester&state=.
func (s *Services) MyBookings(ctx context.Context, p *Principal, as, state string, pg Paging) (any, error) {
	if as != "" && as != "model" && as != "requester" {
		return nil, invalid("as must be model or requester")
	}
	if state != "" && state != "pending" && state != "accepted" && state != "declined" && state != "cancelled" {
		return nil, invalid("state must be pending, accepted, declined or cancelled")
	}
	var rows []repository.BookingRow
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		rows, err = repository.BookingsOf(ctx, tx, p.AccountID, as, state, pg.Offset, pg.Limit+1)
		return err
	})
	list := make([]model.Booking, len(rows))
	for i := range rows {
		list[i] = *s.bookingOut(ctx, &rows[i].Booking)
	}
	return page(list, pg), err
}

// RespondBooking is POST /bookings/{id}/accept, /decline and /cancel.
func (s *Services) RespondBooking(ctx context.Context, p *Principal, id, action string) (*model.Booking, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if !validUUID(id) {
		return nil, repository.ErrNotFound
	}
	var out *model.Booking
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		b, err := repository.BookingByID(ctx, tx, id, true)
		if err != nil {
			return err
		}
		isModel, isRequester := b.ModelID == p.AccountID, b.RequesterID == p.AccountID
		if !isModel && !isRequester {
			return repository.ErrNotFound
		}
		var state string
		switch action {
		case "accept", "decline":
			if !isModel {
				return repository.ErrNotFound
			}
			if b.State != "pending" {
				return conflict("booking_not_pending", "This booking is not pending")
			}
			state = map[string]string{"accept": "accepted", "decline": "declined"}[action]
		case "cancel":
			if b.State != "pending" && b.State != "accepted" {
				return conflict("booking_not_open", "This booking can't be cancelled")
			}
			state = "cancelled"
		}
		if state == "accepted" {
			from, _ := time.Parse("2006-01-02", b.StartsOn)
			to, _ := time.Parse("2006-01-02", b.EndsOn)
			if err := repository.LockModelProfile(ctx, tx, b.ModelID); err != nil {
				return err
			}
			if taken, err := repository.BookedOverlap(ctx, tx, b.ModelID, from, to, b.ID); err != nil {
				return err
			} else if taken {
				return dateTaken()
			}
		}
		if err := repository.SetBookingState(ctx, tx, b.ID, state); err != nil {
			return err
		}
		other := b.RequesterID
		if isRequester {
			other = b.ModelID
		}
		actor, err := actorOf(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		if err := notify(ctx, tx, bookingNote(other, "booking_update", say("n.booking_"+state, "user", actor.Username, "date", b.StartsOn), actor)); err != nil {
			return err
		}
		fresh, err := repository.BookingByID(ctx, tx, b.ID, false)
		if err != nil {
			return err
		}
		out = &fresh.Booking
		return nil
	})
	if err != nil {
		return nil, err
	}
	return s.bookingOut(ctx, out), nil
}
