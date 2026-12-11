package service

import (
	"context"
	"errors"
	"fmt"
	"path"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

const (
	maxKitImages   = 24
	maxKitLookbook = 40
	kitDownloadTTL = 15 * time.Minute
)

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
	out.Downloadable = canEdit || (hasRole && press != nil && press.Verification.Badge)
	if out.Downloadable {
		c := k.Contact
		out.Contact = &c
	} else {
		out.ContactHeld = k.Contact != (model.PressContact{})
	}
	if out.Images, err = repository.KitImages(ctx, tx, k.ID, "photo"); err != nil {
		return nil, err
	}
	if out.Lookbook, err = repository.KitImages(ctx, tx, k.ID, "lookbook"); err != nil {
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
		for i := range k.Lookbook {
			k.Lookbook[i].URL = s.thumb(ctx, k.Lookbook[i].MediaKey)
		}
	}
	return k
}

// emptyKit is what its owner reads before the first save.
func emptyKit() *model.PressKit {
	return &model.PressKit{Images: []model.PressKitImage{}, Lookbook: []model.PressKitImage{}, CanEdit: true, Downloadable: true, Contact: &model.PressContact{}}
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
	// Kind is photo (the default) or lookbook.
	Kind string `json:"kind"`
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
	kind, limit := in.Kind, maxKitImages
	switch kind {
	case "", "photo":
		kind = "photo"
	case "lookbook":
		limit = maxKitLookbook
	default:
		return nil, invalid("kind must be photo or lookbook")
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
		n, err := repository.CountKitImages(ctx, tx, kitID, kind)
		if err != nil {
			return err
		}
		if n >= limit {
			return conflict("kit_full", fmt.Sprintf("A press kit holds at most %d %s", limit, map[string]string{"photo": "images", "lookbook": "lookbook pages"}[kind]))
		}
		if err := cover.confirm(ctx, tx); err != nil {
			return err
		}
		id, err := repository.InsertKitImage(ctx, tx, kitID, in.MediaID, caption, kind)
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

// signedFile signs one kit file at its original resolution for a short while.
func (s *Services) signedFile(ctx context.Context, kind string, n int, im model.PressKitImage, exp time.Time) (model.PressKitFile, bool) {
	if im.MediaKey == nil || *im.MediaKey == "" {
		return model.PressKitFile{}, false
	}
	url, err := s.Store.SignedURL(ctx, *im.MediaKey, kitDownloadTTL)
	if err != nil {
		return model.PressKitFile{}, false
	}
	ext := path.Ext(*im.MediaKey)
	if ext == "" {
		ext = ".jpg"
	}
	return model.PressKitFile{ID: im.ID, Kind: kind, Caption: im.Caption, Filename: fmt.Sprintf("%s-%02d%s", kind, n, ext), URL: url, ExpiresAt: exp}, true
}

// downloadKit reads a kit the caller may download from. It applies the gates of the kit readers: the blocked pair, a suspended designer, the event's visibility,
// the unpublished kit, and kitOut's decision on who may download. The files are signed after the transaction closes.
func (s *Services) downloadKit(ctx context.Context, p *Principal, kitID string) (*repository.KitRow, []model.PressKitImage, []model.PressKitImage, error) {
	if !validUUID(kitID) {
		return nil, nil, nil, repository.ErrNotFound
	}
	var kit *repository.KitRow
	var out *model.PressKit
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		k, err := repository.KitByID(ctx, tx, kitID)
		if err != nil {
			return err
		}
		own := k.OwnerID == p.AccountID
		switch {
		case k.EventID != nil:
			if _, err := s.loadEvent(ctx, tx, p, *k.EventID, false); err != nil {
				return err
			}
		case k.DesignerID != nil && !own:
			if off, err := repository.DesignerSuspended(ctx, tx, *k.DesignerID); err != nil {
				return err
			} else if off {
				return repository.ErrNotFound
			}
			if err := hidden(repository.Blocked(ctx, tx, p.AccountID, k.OwnerID)); err != nil {
				return err
			}
		}
		if out, err = s.kitOut(ctx, tx, p, k); err != nil {
			return err
		}
		if !out.Downloadable {
			if err := requirePress(ctx, tx, p); err != nil {
				return err
			}
			return forbiddenReason("press_unverified", "Downloads open once staff verify your press account", nil)
		}
		kit = k
		return nil
	})
	if err != nil {
		return nil, nil, nil, err
	}
	return kit, out.Images, out.Lookbook, nil
}

// KitDownloads is GET /press-kits/{id}/downloads: the bio and every photo and lookbook page, signed at original resolution.
func (s *Services) KitDownloads(ctx context.Context, p *Principal, kitID string) (*model.PressKitDownloads, error) {
	kit, photos, pages, err := s.downloadKit(ctx, p, kitID)
	if err != nil {
		return nil, err
	}
	exp := s.Now().Add(kitDownloadTTL)
	out := &model.PressKitDownloads{KitID: kit.ID, Bio: kit.Bio, ExpiresAt: exp, Files: []model.PressKitFile{}}
	for i, im := range photos {
		if f, ok := s.signedFile(ctx, "photo", i+1, im, exp); ok {
			out.Files = append(out.Files, f)
		}
	}
	for i, im := range pages {
		if f, ok := s.signedFile(ctx, "lookbook", i+1, im, exp); ok {
			out.Files = append(out.Files, f)
		}
	}
	return out, nil
}

// KitDownload is GET /press-kits/{id}/downloads/{file_id}: one file.
func (s *Services) KitDownload(ctx context.Context, p *Principal, kitID, fileID string) (*model.PressKitFile, error) {
	all, err := s.KitDownloads(ctx, p, kitID)
	if err != nil {
		return nil, err
	}
	for i := range all.Files {
		if all.Files[i].ID == fileID {
			return &all.Files[i], nil
		}
	}
	return nil, repository.ErrNotFound
}
