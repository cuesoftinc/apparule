package service

import (
	"context"
	"net/http"
	"slices"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// The 3D body is built from the customer's template (a male body for men, a female body for women, a neutral one when neither is set)
// and the look they chose. These lists are the ones api/segmentation's body3d builds.
var (
	bodyHairStyles  = []string{"afro", "twists", "locs", "braids", "low_cut", "fade", "bald", "straight", "wavy", "bob", "side_part", "crop", "hijab", "head_wrap"}
	bodyWraps       = []string{"hijab", "head_wrap"}
	bodyHairColours = []string{"black", "dark_brown", "brown", "auburn", "burgundy", "blonde", "grey", "white"}
	bodyWrapColours = []string{"ivory", "black", "navy", "sage", "terracotta", "dusty_rose"}
	bodySkinTones   = []string{"very_light", "light", "light_medium", "medium", "medium_deep", "deep", "very_deep", "ebony"}
)

// bodyChoices are the bodies an account can choose: Woman, Man and the unisex body.
var bodyChoices = []string{"women", "men", "neutral"}

func validBodyChoice(choice string) bool { return slices.Contains(bodyChoices, choice) }

// bodySexOf is the body's sex: the account's choice, else the customer's template, else the template of the session the body is built from, else neutral.
func bodySexOf(choice, template, sessionTemplate *string) string {
	if choice != nil && validBodyChoice(*choice) {
		return *choice
	}
	for _, t := range []*string{template, sessionTemplate} {
		if t != nil && (*t == "women" || *t == "men") {
			return *t
		}
	}
	return "neutral"
}

// defaultHair is the style a body wears until its owner picks one.
func defaultHair(sex string) string {
	switch sex {
	case "women":
		return "bob"
	case "men":
		return "low_cut"
	}
	return "crop"
}

func isWrap(hair string) bool { return slices.Contains(bodyWraps, hair) }

// bodyLookOf resolves what is chosen against the defaults of the sex: a colour that does not suit the style (a hair colour for a wrap, or the other way round) falls back to the style's own default.
func bodyLookOf(sex string, row repository.BodyLookRow) model.BodyLook {
	out := model.BodyLook{Hair: defaultHair(sex), HairColour: "black", SkinTone: "medium"}
	if row.Hair != nil {
		out.Hair = *row.Hair
	}
	colours := bodyHairColours
	if isWrap(out.Hair) {
		out.HairColour = "ivory"
		colours = bodyWrapColours
	}
	if row.HairColour != nil && slices.Contains(colours, *row.HairColour) {
		out.HairColour = *row.HairColour
	}
	// The tone the customer picked wins; else the one read from their own photo, so the 3D body agrees with it; else the default.
	out.SkinToneSource = "default"
	if row.SkinFromPhoto != nil && slices.Contains(bodySkinTones, *row.SkinFromPhoto) {
		out.SkinTone, out.SkinToneSource = *row.SkinFromPhoto, "photo"
	}
	out.SkinToneChosen = row.SkinTone != nil
	if row.SkinTone != nil {
		out.SkinTone, out.SkinToneSource = *row.SkinTone, "chosen"
	}
	return out
}

func validBodyLook(in model.BodyLookInput) error {
	for _, c := range []struct {
		name  string
		value *string
		list  []string
	}{
		{"hair", in.Hair, bodyHairStyles},
		{"hair_colour", in.HairColour, append(slices.Clone(bodyHairColours), bodyWrapColours...)},
		{"skin_tone", in.SkinTone, bodySkinTones},
	} {
		if c.value != nil && !slices.Contains(c.list, *c.value) {
			return newErr(http.StatusUnprocessableEntity, "validation_failed", "Invalid "+c.name)
		}
	}
	return nil
}

// BodyLook is GET /me/body/look: the look the caller's 3D body wears, resolved as GET /me/body resolves it, with no
// build started and no body read (the look pickers read it without spending the body's limits).
func (s *Services) BodyLook(ctx context.Context, p *Principal) (*model.BodyLook, error) {
	var out model.BodyLook
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		template, row, err := repository.CustomerBodyLook(ctx, tx, p.SelfCustomerID)
		if err != nil {
			return err
		}
		sess, _, err := bodySession(ctx, tx, p.SelfCustomerID, false)
		if err != nil {
			return err
		}
		var sessionTemplate *string
		if sess != nil {
			sessionTemplate = sess.Template
		}
		out = bodyLookOf(bodySexOf(row.Choice, template, sessionTemplate), row)
		return nil
	})
	if err != nil {
		return nil, err
	}
	return &out, nil
}

// SetBodyLook is PUT /me/body/look: the fields sent replace the stored choices, the others stay; the next read of the body builds it again.
func (s *Services) SetBodyLook(ctx context.Context, p *Principal, in model.BodyLookInput) (*model.BodyLook, error) {
	if err := validBodyLook(in); err != nil {
		return nil, err
	}
	var out model.BodyLook
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		template, row, err := repository.CustomerBodyLook(ctx, tx, p.SelfCustomerID)
		if err != nil {
			return err
		}
		if in.Hair != nil {
			row.Hair = in.Hair
		}
		if in.HairColour != nil {
			row.HairColour = in.HairColour
		}
		if in.SkinTone != nil {
			row.SkinTone = in.SkinTone
		}
		if err := repository.SetCustomerBodyLook(ctx, tx, p.SelfCustomerID, row); err != nil {
			return err
		}
		out = bodyLookOf(bodySexOf(row.Choice, template, nil), row)
		return nil
	})
	if err != nil {
		return nil, err
	}
	return &out, nil
}
