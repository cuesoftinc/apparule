package service

import (
	"context"
	"net/http"
	"regexp"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// ── Try On (docs/api.md §2.12) ───────────────────────────────────────────

var (
	tryOnOptionID = regexp.MustCompile(`^[a-z0-9][a-z0-9-]{0,39}$`)
	tryOnTones    = map[string]bool{"indigo": true, "rose": true, "sage": true, "ivory": true}
	tryOnRegions  = map[string]bool{"bust": true, "chest": true, "waist": true, "hips": true}
)

// TryOn is a post's look for the caller: the garment its designer described,
// the made-to-measure terms the post carries and the caller's saved choice.
func (s *Services) TryOn(ctx context.Context, p *Principal, postID string) (*model.TryOnLook, error) {
	var out *model.TryOnLook
	var garment *repository.Garment3DRow
	var render *repository.TryOnRenderRow
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		post, err := repository.GetPost(ctx, tx, p.AccountID, postID, nil)
		if err != nil {
			return err
		}
		facts, err := repository.GetTryOnFacts(ctx, tx, p.AccountID, postID)
		if err != nil {
			return err
		}
		garment = facts.Garment3D
		if render, err = s.currentRender(ctx, tx, p, postID, facts.Render, garment); err != nil {
			return err
		}
		out, err = tryOnLook(ctx, tx, p, post, facts)
		return err
	})
	if out != nil {
		out.Garment3D = s.garment3DView(ctx, garment) // signed once the transaction has closed
		out.Render = s.renderView(ctx, render)
	}
	return out, err
}

// tryOnLook is the look as the caller reads it. The designer's city passes
// the same gate as their profile (publicCity): a stranger reads the city of
// a designer aged 18 and over, and nothing for a 13 to 17 account.
func tryOnLook(ctx context.Context, tx pgx.Tx, p *Principal, post *model.Post, facts *repository.TryOnFacts) (*model.TryOnLook, error) {
	loc := facts.Location
	if facts.DesignerAccountID != p.AccountID {
		adult, err := isAdult(ctx, tx, facts.DesignerAccountID)
		if err != nil {
			return nil, err
		}
		loc = publicCity(loc, adult)
	}
	city := ""
	if loc != nil {
		city = loc.City
	}
	designer, err := repository.DesignerByID(ctx, tx, post.Designer.ID)
	if err != nil {
		return nil, err
	}
	paused, err := repository.DesignerPausedAt(ctx, tx, designer.ID)
	if err != nil {
		return nil, err
	}
	g := model.TryOnGarment{}
	if facts.Garment != nil {
		g = *facts.Garment
	}
	look := &model.TryOnLook{
		PostID:        post.ID,
		Title:         strings.TrimSpace(g.Title),
		Designer:      post.Designer,
		TakesRequests: facts.DesignerAccountID != p.AccountID && designer.PayoutAccount.KYCState == "verified" && paused == nil,
		City:          city,
		Fabrics:       emptyIfNil(g.Fabrics),
		Colours:       emptyIfNil(g.Colours),
		FitPoints:     emptyIfNil(g.FitPoints),
		SizeLabel:     g.SizeLabel,
		SizeNote:      g.SizeNote,
		LeadDays:      post.TurnaroundDays,
		Choice:        facts.Choice,
	}
	if look.Title == "" {
		look.Title = captionTitle(post.Caption)
	}
	if post.BasePriceCents != nil {
		look.Price = &model.TryOnPrice{AmountMinor: *post.BasePriceCents, Currency: post.Currency}
	}
	return look, nil
}

func emptyIfNil[T any](v []T) []T {
	if v == nil {
		return []T{}
	}
	return v
}

// captionTitle is the caption's first line, cut at 80 characters.
func captionTitle(caption string) string {
	line, _, _ := strings.Cut(strings.TrimSpace(caption), "\n")
	line = strings.TrimSpace(line)
	if utf8.RuneCountInString(line) <= 80 {
		return line
	}
	return strings.TrimSpace(string([]rune(line)[:79])) + "…"
}

// SetTryOnGarment stores the garment of the caller's own post and returns
// the look as Try On reads it.
func (s *Services) SetTryOnGarment(ctx context.Context, p *Principal, postID string, in model.TryOnGarment) (*model.TryOnLook, error) {
	designerID, err := requireDesigner(p, "Enable a designer profile first")
	if err != nil {
		return nil, err
	}
	if err := active(p); err != nil {
		return nil, err
	}
	g, err := normalizeGarment(in)
	if err != nil {
		return nil, err
	}
	var out *model.TryOnLook
	var garment *repository.Garment3DRow
	var render *repository.TryOnRenderRow
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		author, err := repository.GetPostAuthor(ctx, tx, p.AccountID, postID)
		if err != nil {
			return err
		}
		if author.DesignerID != designerID {
			return forbidden("not_author", "Only the post's designer can describe its garment")
		}
		if err := repository.SetPostGarment(ctx, tx, postID, g); err != nil {
			return err
		}
		post, err := repository.GetPost(ctx, tx, p.AccountID, postID, nil)
		if err != nil {
			return err
		}
		facts, err := repository.GetTryOnFacts(ctx, tx, p.AccountID, postID)
		if err != nil {
			return err
		}
		garment = facts.Garment3D
		if render, err = s.currentRender(ctx, tx, p, postID, facts.Render, garment); err != nil {
			return err
		}
		out, err = tryOnLook(ctx, tx, p, post, facts)
		return err
	})
	if out != nil {
		out.Garment3D = s.garment3DView(ctx, garment)
		out.Render = s.renderView(ctx, render)
	}
	return out, err
}

func tryOnInvalid(field, message string) *Error {
	return &Error{Status: http.StatusUnprocessableEntity, Code: "validation_failed", Message: message, Details: map[string]any{"field": field}}
}

func normalizeGarment(in model.TryOnGarment) (model.TryOnGarment, error) {
	out := model.TryOnGarment{
		Title:     strings.TrimSpace(in.Title),
		SizeLabel: strings.TrimSpace(in.SizeLabel),
		SizeNote:  strings.TrimSpace(in.SizeNote),
		Fabrics:   []model.TryOnFabric{},
		Colours:   []model.TryOnColour{},
		FitPoints: []model.TryOnFitPoint{},
	}
	switch {
	case utf8.RuneCountInString(out.Title) > 80:
		return out, tryOnInvalid("title", "Keep the title to 80 characters")
	case utf8.RuneCountInString(out.SizeLabel) > 40:
		return out, tryOnInvalid("size_label", "Keep the size to 40 characters")
	case utf8.RuneCountInString(out.SizeNote) > 140:
		return out, tryOnInvalid("size_note", "Keep the size note to 140 characters")
	case len(in.Fabrics) > 12:
		return out, tryOnInvalid("fabrics", "Offer at most 12 fabrics")
	case len(in.Colours) > 12:
		return out, tryOnInvalid("colours", "Offer at most 12 colours")
	case len(in.FitPoints) > 4:
		return out, tryOnInvalid("fit_points", "Give at most one fit point per region")
	}
	seen := map[string]bool{}
	for _, f := range in.Fabrics {
		name := strings.TrimSpace(f.Name)
		if !tryOnOptionID.MatchString(f.ID) || seen["f"+f.ID] || name == "" || utf8.RuneCountInString(name) > 40 {
			return out, tryOnInvalid("fabrics", "Each fabric needs its own id and a name of up to 40 characters")
		}
		seen["f"+f.ID] = true
		out.Fabrics = append(out.Fabrics, model.TryOnFabric{ID: f.ID, Name: name})
	}
	for _, c := range in.Colours {
		name := strings.TrimSpace(c.Name)
		if !tryOnOptionID.MatchString(c.ID) || seen["c"+c.ID] || name == "" || utf8.RuneCountInString(name) > 40 || !tryOnTones[c.Tone] {
			return out, tryOnInvalid("colours", "Each colour needs its own id, a name of up to 40 characters and a tone")
		}
		seen["c"+c.ID] = true
		out.Colours = append(out.Colours, model.TryOnColour{ID: c.ID, Name: name, Tone: c.Tone})
	}
	for _, f := range in.FitPoints {
		if !tryOnRegions[f.Region] || seen["r"+f.Region] || f.GarmentMaxCM < 20 || f.GarmentMaxCM > 300 {
			return out, tryOnInvalid("fit_points", "Each fit point needs its own region and a measure from 20 to 300 cm")
		}
		seen["r"+f.Region] = true
		out.FitPoints = append(out.FitPoints, f)
	}
	return out, nil
}

// SaveTryOnChoice stores the fabric and colour the caller chose for a look;
// each must be one the garment offers, and null where it offers none.
func (s *Services) SaveTryOnChoice(ctx context.Context, p *Principal, postID string, fabricID, colourID *string) (*model.TryOnChoice, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if err := s.take(ctx, p, ratelimit.Rule{Name: "social", Max: int64(s.Config.Limits.SocialPerMin), Window: time.Minute}); err != nil {
		return nil, err
	}
	var out *model.TryOnChoice
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		if _, err := repository.GetPost(ctx, tx, p.AccountID, postID, nil); err != nil {
			return err
		}
		facts, err := repository.GetTryOnFacts(ctx, tx, p.AccountID, postID)
		if err != nil {
			return err
		}
		g := model.TryOnGarment{}
		if facts.Garment != nil {
			g = *facts.Garment
		}
		if fabricID != nil && !offers(g.Fabrics, *fabricID, func(f model.TryOnFabric) string { return f.ID }) {
			return tryOnInvalid("fabric_id", "Pick one of the look's fabrics")
		}
		if colourID != nil && !offers(g.Colours, *colourID, func(c model.TryOnColour) string { return c.ID }) {
			return tryOnInvalid("colour_id", "Pick one of the look's colours")
		}
		out, err = repository.SetTryOnChoice(ctx, tx, p.AccountID, postID, fabricID, colourID)
		return err
	})
	return out, err
}

func offers[T any](options []T, id string, key func(T) string) bool {
	for _, o := range options {
		if key(o) == id {
			return true
		}
	}
	return false
}
