package service

import (
	"context"
	"errors"
	"strings"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

const maxKitImages = 24

// KitInput is the body of the press kit PUTs: it replaces the text and the published switch.
type KitInput struct {
	Bio          string `json:"bio"`
	ContactName  string `json:"contact_name"`
	ContactEmail string `json:"contact_email"`
	ContactPhone string `json:"contact_phone"`
	Published    bool   `json:"published"`
}

func (in KitInput) write() (w repository.KitWrite, err error) {
	if w.Bio = strings.TrimSpace(in.Bio); utf8.RuneCountInString(w.Bio) > 1500 || hasControl(w.Bio, true) {
		return w, invalid("Bio is at most 1500 characters")
	}
	if w.Contact.Name, err = tidy(in.ContactName, 80, "Contact name"); err != nil {
		return w, err
	}
	if w.Contact.Email, err = tidy(in.ContactEmail, 200, "Contact email"); err != nil {
		return w, err
	}
	if w.Contact.Email != "" && (!strings.Contains(w.Contact.Email, "@") || strings.ContainsAny(w.Contact.Email, " <>")) {
		return w, invalid("Contact email must be an email address")
	}
	if w.Contact.Phone, err = tidy(in.ContactPhone, 40, "Contact phone"); err != nil {
		return w, err
	}
	w.Published = in.Published
	return w, nil
}

// kitOut shapes a kit for a reader: the owner and staff see everything, a verified journalist sees the contacts, everyone else the bio and images of a published kit.
func (s *Services) kitOut(ctx context.Context, tx pgx.Tx, p *Principal, k *repository.KitRow) (*model.PressKit, error) {
	canEdit := k.OwnerID == p.AccountID || p.IsStaff
	if !k.Published && !canEdit {
		return nil, repository.ErrNotFound
	}
	out := &model.PressKit{ID: k.ID, Published: k.Published, Bio: k.Bio, CanEdit: canEdit, UpdatedAt: &k.UpdatedAt}
	press, err := repository.PressByAccount(ctx, tx, p.AccountID)
	if err != nil && !errors.Is(err, repository.ErrNotFound) {
		return nil, err
	}
	hasRole, err := repository.HasRole(ctx, tx, p.AccountID, repository.RolePress)
	if err != nil {
		return nil, err
	}
	if canEdit || (hasRole && press != nil && press.Verification.Badge) {
		c := k.Contact
		out.Contact = &c
	} else {
		out.ContactHeld = k.Contact != (model.PressContact{})
	}
	if out.Images, err = repository.KitImages(ctx, tx, k.ID); err != nil {
		return nil, err
	}
	return out, nil
}

// signKit signs a kit's picture addresses; storage is not read while a transaction is open.
func (s *Services) signKit(ctx context.Context, k *model.PressKit) *model.PressKit {
	if k != nil {
		for i := range k.Images {
			k.Images[i].URL = s.thumb(ctx, k.Images[i].MediaKey)
		}
	}
	return k
}

// emptyKit is what its owner reads before the first save.
func emptyKit() *model.PressKit {
	return &model.PressKit{Images: []model.PressKitImage{}, CanEdit: true, Contact: &model.PressContact{}}
}

// DesignerPressKit is GET /designers/{username}/press-kit.
func (s *Services) DesignerPressKit(ctx context.Context, p *Principal, username string) (*model.PressKit, error) {
	var out *model.PressKit
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		d, err := repository.DesignerByUsername(ctx, tx, strings.TrimPrefix(username, "@"))
		if err != nil {
			return err
		}
		if err := hidden(repository.Blocked(ctx, tx, p.AccountID, d.AccountID)); err != nil {
			return err
		}
		k, err := repository.KitOf(ctx, tx, d.ID, "")
		if errors.Is(err, repository.ErrNotFound) && d.AccountID == p.AccountID {
			out = emptyKit()
			return nil
		}
		if err != nil {
			return err
		}
		out, err = s.kitOut(ctx, tx, p, k)
		return err
	})
	return s.signKit(ctx, out), err
}

// SaveDesignerPressKit is PUT /me/press-kit.
func (s *Services) SaveDesignerPressKit(ctx context.Context, p *Principal, in KitInput) (*model.PressKit, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	designerID, err := requireDesigner(p, "Press kits are for designer accounts")
	if err != nil {
		return nil, err
	}
	w, err := in.write()
	if err != nil {
		return nil, err
	}
	return s.saveKit(ctx, p, &designerID, nil, w)
}

func (s *Services) saveKit(ctx context.Context, p *Principal, designerID, eventID *string, w repository.KitWrite) (*model.PressKit, error) {
	var out *model.PressKit
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		if _, err := repository.SaveKit(ctx, tx, p.AccountID, designerID, eventID, w); err != nil {
			return err
		}
		k, err := repository.KitOf(ctx, tx, strOrEmpty(designerID), strOrEmpty(eventID))
		if err != nil {
			return err
		}
		out, err = s.kitOut(ctx, tx, p, k)
		return err
	})
	return s.signKit(ctx, out), err
}

func strOrEmpty(s *string) string {
	if s == nil {
		return ""
	}
	return *s
}

// EventPressKit is GET /events/{id}/press-kit.
func (s *Services) EventPressKit(ctx context.Context, p *Principal, eventID string) (*model.PressKit, error) {
	var out *model.PressKit
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		e, err := s.loadEvent(ctx, tx, p, eventID, false)
		if err != nil {
			return err
		}
		k, err := repository.KitOf(ctx, tx, "", e.ID)
		if errors.Is(err, repository.ErrNotFound) && ownsEvent(e, p) {
			out = emptyKit()
			return nil
		}
		if err != nil {
			return err
		}
		out, err = s.kitOut(ctx, tx, p, k)
		return err
	})
	return s.signKit(ctx, out), err
}

// SaveEventPressKit is PUT /events/{id}/press-kit: the event's host controls its kit.
func (s *Services) SaveEventPressKit(ctx context.Context, p *Principal, eventID string, in KitInput) (*model.PressKit, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	w, err := in.write()
	if err != nil {
		return nil, err
	}
	var out *model.PressKit
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		e, err := s.loadEvent(ctx, tx, p, eventID, false)
		if err != nil {
			return err
		}
		if !ownsEvent(e, p) {
			return repository.ErrNotFound
		}
		if _, err := repository.SaveKit(ctx, tx, p.AccountID, nil, &e.ID, w); err != nil {
			return err
		}
		k, err := repository.KitOf(ctx, tx, "", e.ID)
		if err != nil {
			return err
		}
		out, err = s.kitOut(ctx, tx, p, k)
		return err
	})
	return s.signKit(ctx, out), err
}

// KitImageInput is the body of POST /press-kits/{id}/images.
type KitImageInput struct {
	MediaID string `json:"media_id"`
	Caption string `json:"caption"`
}

// AddKitImage is POST /press-kits/{id}/images: the owner approves an uploaded picture for press use.
func (s *Services) AddKitImage(ctx context.Context, p *Principal, kitID string, in KitImageInput) (*model.PressKitImage, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if !validUUID(kitID) {
		return nil, repository.ErrNotFound
	}
	if !validUUID(in.MediaID) {
		return nil, invalid("media_id must be an image you uploaded for this")
	}
	caption, err := tidy(in.Caption, 200, "Caption")
	if err != nil {
		return nil, err
	}
	cover, err := s.prepareCover(ctx, p, in.MediaID, "event_cover")
	if err != nil {
		return nil, err
	}
	var out *model.PressKitImage
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		var owner string
		if err := tx.QueryRow(ctx, `SELECT owner_id FROM press_kit WHERE id = $1 FOR UPDATE`, kitID).Scan(&owner); err != nil {
			return repository.ErrNotFound
		}
		if owner != p.AccountID {
			return repository.ErrNotFound
		}
		n, err := repository.CountKitImages(ctx, tx, kitID)
		if err != nil {
			return err
		}
		if n >= maxKitImages {
			return conflict("kit_full", "A press kit holds at most 24 images")
		}
		if err := cover.confirm(ctx, tx); err != nil {
			return err
		}
		id, err := repository.InsertKitImage(ctx, tx, kitID, in.MediaID, caption)
		if err != nil {
			return err
		}
		out = &model.PressKitImage{ID: id, Caption: caption, MediaKey: &cover.dst}
		return nil
	})
	if err != nil {
		s.dropUnreferenced(ctx, cover.dst)
		return nil, err
	}
	cover.finish(ctx, s)
	out.URL = s.thumb(ctx, out.MediaKey)
	return out, nil
}

// DeleteKitImage is DELETE /press-kits/{id}/images/{image}.
func (s *Services) DeleteKitImage(ctx context.Context, p *Principal, kitID, imageID string) error {
	if !validUUID(kitID) || !validUUID(imageID) {
		return repository.ErrNotFound
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		var owner string
		if err := tx.QueryRow(ctx, `SELECT owner_id FROM press_kit WHERE id = $1`, kitID).Scan(&owner); err != nil || owner != p.AccountID {
			return repository.ErrNotFound
		}
		ok, err := repository.DeleteKitImage(ctx, tx, kitID, imageID)
		if err == nil && !ok {
			return repository.ErrNotFound
		}
		return err
	})
}
