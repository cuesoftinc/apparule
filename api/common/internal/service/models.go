package service

import (
	"context"
	"errors"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

const maxPortfolioItems = 100

func modelRequired() *Error {
	return forbiddenReason("model_required", "Turn on the model role first", nil)
}

// requireModel loads the caller's model role from the database, so a role just turned off stops working at once.
func requireModel(ctx context.Context, tx pgx.Tx, p *Principal) error {
	roles, err := repository.RolesOf(ctx, tx, p.AccountID)
	if err != nil {
		return err
	}
	for _, r := range roles {
		if r == repository.RoleModel {
			return nil
		}
	}
	return modelRequired()
}

// ModelProfileInput is the body of PUT /me/model-profile: it replaces the profile.
type ModelProfileInput struct {
	Headline string           `json:"headline"`
	Bio      string           `json:"bio"`
	HeightCm *int             `json:"height_cm"`
	Sizes    model.ModelSizes `json:"sizes"`
	City     string           `json:"city"`
	Bookable *bool            `json:"bookable"`
	RateNote string           `json:"rate_note"`
}

func within(v *int, lo, hi int, what string) error {
	if v != nil && (*v < lo || *v > hi) {
		return invalid(what + " must be " + strconv.Itoa(lo) + "-" + strconv.Itoa(hi))
	}
	return nil
}

func (in ModelProfileInput) write() (repository.ModelWrite, error) {
	w := repository.ModelWrite{Headline: strings.TrimSpace(in.Headline), Bio: strings.TrimSpace(in.Bio), HeightCm: in.HeightCm, Sizes: in.Sizes,
		City: strings.TrimSpace(in.City), Bookable: in.Bookable == nil || *in.Bookable, RateNote: strings.TrimSpace(in.RateNote)}
	w.Sizes.Dress = strings.TrimSpace(w.Sizes.Dress)
	switch {
	case utf8.RuneCountInString(w.Headline) > 80:
		return w, invalid("Headline is at most 80 characters")
	case utf8.RuneCountInString(w.Bio) > 600:
		return w, invalid("Bio is at most 600 characters")
	case utf8.RuneCountInString(w.City) > 80:
		return w, invalid("City is at most 80 characters")
	case utf8.RuneCountInString(w.RateNote) > 200:
		return w, invalid("Rate note is at most 200 characters")
	case utf8.RuneCountInString(w.Sizes.Dress) > 10:
		return w, invalid("Dress size is at most 10 characters")
	case hasControl(w.Headline, false) || hasControl(w.City, false) || hasControl(w.RateNote, false) || hasControl(w.Bio, true) || hasControl(w.Sizes.Dress, false):
		return w, invalid("Text can't hold control characters")
	}
	for _, c := range []struct {
		v      *int
		lo, hi int
		what   string
	}{{w.HeightCm, 120, 230, "height_cm"}, {w.Sizes.BustCm, 40, 200, "sizes.bust_cm"}, {w.Sizes.WaistCm, 40, 200, "sizes.waist_cm"},
		{w.Sizes.HipCm, 40, 200, "sizes.hip_cm"}, {w.Sizes.ShoeEU, 30, 55, "sizes.shoe_eu"}} {
		if err := within(c.v, c.lo, c.hi, c.what); err != nil {
			return w, err
		}
	}
	return w, nil
}

// modelOut fills the portfolio's pictures and the viewer-dependent flags.
func (s *Services) modelOut(ctx context.Context, tx pgx.Tx, p *Principal, m *repository.ModelRow) (*model.ModelProfile, error) {
	items, err := repository.PortfolioOf(ctx, tx, m.AccountID)
	if err != nil {
		return nil, err
	}
	out := m.ModelProfile
	out.Portfolio = items
	out.MyBookingOpen = canBook(p) && m.Bookable && m.AgeBand == repository.AgeBand18Plus && m.AccountID != p.AccountID
	return &out, nil
}

func (s *Services) signModel(ctx context.Context, m *model.ModelProfile) *model.ModelProfile {
	for i := range m.Portfolio {
		m.Portfolio[i].MediaURL = s.thumb(ctx, m.Portfolio[i].MediaKey)
	}
	return m
}

// canBook is whether the caller may book models: a designer or organiser aged 18 and over.
func canBook(p *Principal) bool {
	return (p.DesignerID != nil || p.IsOrganiser()) && !p.Minor()
}

// MyModelProfile is GET /me/model-profile: an empty profile until the model fills it in.
func (s *Services) MyModelProfile(ctx context.Context, p *Principal) (*model.ModelProfile, error) {
	var out *model.ModelProfile
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		if err := requireModel(ctx, tx, p); err != nil {
			return err
		}
		m, err := repository.ModelByAccount(ctx, tx, p.AccountID)
		if errors.Is(err, repository.ErrNotFound) {
			person, err := repository.PersonByID(ctx, tx, p.AccountID)
			if err != nil {
				return err
			}
			m = &repository.ModelRow{AccountID: p.AccountID, AgeBand: p.AgeBand}
			m.Person, m.Bookable, m.Portfolio, m.UpdatedAt = *person, true, []model.PortfolioItem{}, s.Now()
		} else if err != nil {
			return err
		}
		out, err = s.modelOut(ctx, tx, p, m)
		return err
	})
	if err != nil {
		return nil, err
	}
	return s.signModel(ctx, out), nil
}

// SaveModelProfile is PUT /me/model-profile.
func (s *Services) SaveModelProfile(ctx context.Context, p *Principal, in ModelProfileInput) (*model.ModelProfile, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	w, err := in.write()
	if err != nil {
		return nil, err
	}
	var out *model.ModelProfile
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		if err := requireModel(ctx, tx, p); err != nil {
			return err
		}
		if err := repository.EnsureModelProfile(ctx, tx, p.AccountID); err != nil {
			return err
		}
		if err := repository.SaveModelProfile(ctx, tx, p.AccountID, w); err != nil {
			return err
		}
		m, err := repository.ModelByAccount(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		out, err = s.modelOut(ctx, tx, p, m)
		return err
	})
	if err != nil {
		return nil, err
	}
	return s.signModel(ctx, out), nil
}

// PortfolioInput is the body of POST /me/model-profile/portfolio; media_id is an event_cover upload of the caller's.
type PortfolioInput struct {
	Kind       string  `json:"kind"`
	Title      string  `json:"title"`
	OccurredOn string  `json:"occurred_on"`
	EventID    *string `json:"event_id"`
	MediaID    *string `json:"media_id"`
}

func (s *Services) AddPortfolioItem(ctx context.Context, p *Principal, in PortfolioInput) (*model.PortfolioItem, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	title := strings.TrimSpace(in.Title)
	if in.Kind != "walk" && in.Kind != "shoot" {
		return nil, invalid("kind must be walk or shoot")
	}
	if n := utf8.RuneCountInString(title); n < 1 || n > 120 || hasControl(title, false) {
		return nil, invalid("Title must be 1-120 characters")
	}
	day, err := time.Parse("2006-01-02", in.OccurredOn)
	if err != nil {
		return nil, invalid("occurred_on must be a date such as 2026-12-12")
	}
	if in.EventID != nil && !validUUID(*in.EventID) {
		return nil, invalid("event_id must be an event")
	}
	var cover *coverMove
	if in.MediaID != nil {
		if !validUUID(*in.MediaID) {
			return nil, invalid("media_id must be an image you uploaded for this")
		}
		if cover, err = s.prepareCover(ctx, p, *in.MediaID, "event_cover"); err != nil {
			return nil, err
		}
	}
	var out *model.PortfolioItem
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		if err := requireModel(ctx, tx, p); err != nil {
			return err
		}
		if in.EventID != nil {
			if _, err := s.loadEvent(ctx, tx, p, *in.EventID, false); errors.Is(err, repository.ErrNotFound) {
				return invalid("event_id must be an event")
			} else if err != nil {
				return err
			}
		}
		if err := repository.EnsureModelProfile(ctx, tx, p.AccountID); err != nil {
			return err
		}
		n, err := repository.CountPortfolio(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		if n >= maxPortfolioItems {
			return conflict("portfolio_full", "A portfolio holds at most 100 items")
		}
		if cover != nil {
			if err := cover.confirm(ctx, tx); err != nil {
				return err
			}
		}
		out, err = repository.InsertPortfolio(ctx, tx, p.AccountID, repository.PortfolioWrite{Kind: in.Kind, Title: title, OccurredOn: day, EventID: in.EventID, MediaID: in.MediaID})
		return err
	})
	if err != nil {
		if cover != nil {
			s.dropUnreferenced(ctx, cover.dst)
		}
		return nil, err
	}
	if cover != nil {
		cover.finish(ctx, s)
		out.MediaKey = &cover.dst
	}
	out.MediaURL = s.thumb(ctx, out.MediaKey)
	return out, nil
}

func (s *Services) DeletePortfolioItem(ctx context.Context, p *Principal, id string) error {
	if !validUUID(id) {
		return repository.ErrNotFound
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		ok, err := repository.DeletePortfolio(ctx, tx, p.AccountID, id)
		if err == nil && !ok {
			return repository.ErrNotFound
		}
		return err
	})
}

// modelShown refuses a model profile the caller may not see: one that is not a model's, a minor's (never
// shown to anyone else), a suspended one or a blocked pair's.
func (s *Services) modelShown(ctx context.Context, tx pgx.Tx, p *Principal, accountID string) error {
	m, err := repository.ModelByAccount(ctx, tx, accountID)
	if errors.Is(err, repository.ErrNotFound) {
		return repository.ErrNotFound
	}
	if err != nil {
		return err
	}
	return s.shownModel(ctx, tx, p, m)
}

func (s *Services) shownModel(ctx context.Context, tx pgx.Tx, p *Principal, m *repository.ModelRow) error {
	if m.AccountID == p.AccountID {
		return nil
	}
	if m.AgeBand != repository.AgeBand18Plus || m.Held {
		return repository.ErrNotFound
	}
	return hidden(repository.Blocked(ctx, tx, p.AccountID, m.AccountID))
}

// Models is GET /models?city=&q=.
func (s *Services) Models(ctx context.Context, p *Principal, city, q string, pg Paging) (any, error) {
	var list []model.ModelCard
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		list, err = repository.ModelList(ctx, tx, p.AccountID, strings.TrimSpace(city), strings.TrimSpace(q), pg.Offset, pg.Limit+1)
		return err
	})
	return page(list, pg), err
}

// ModelPage is GET /models/{username}.
func (s *Services) ModelPage(ctx context.Context, p *Principal, username string) (*model.ModelProfile, error) {
	var out *model.ModelProfile
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		m, err := repository.ModelByUsername(ctx, tx, strings.TrimPrefix(username, "@"))
		if err != nil {
			return err
		}
		if err := s.shownModel(ctx, tx, p, m); err != nil {
			return err
		}
		out, err = s.modelOut(ctx, tx, p, m)
		return err
	})
	if err != nil {
		return nil, err
	}
	return s.signModel(ctx, out), nil
}
