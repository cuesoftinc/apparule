package service

import (
	"context"
	"fmt"
	"log/slog"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

const avatarRefused = "avatar_media_id must be a photo you uploaded for this"

// avatarFolder is where a profile photo lives once it is in use.
func (s *Services) avatarFolder() string { return s.Store.Prefix() + "/media/avatars/" }

// ownAvatarKey reports whether key is a profile photo this service stored; a
// sign-in picture's URL and the seed's shared pictures are never deleted.
func (s *Services) ownAvatarKey(key *string) bool {
	return key != nil && strings.HasPrefix(*key, s.avatarFolder())
}

func sameKey(a, b *string) bool { return (a == nil && b == nil) || (a != nil && b != nil && *a == *b) }

// squareWithin reports whether a picture is square to the nearest percent.
func squareWithin(width, height int) bool {
	long, short := max(width, height), min(width, height)
	return short > 0 && (long-short)*100 <= long
}

// prepareAvatar checks the upload is the caller's one square profile photo
// of kind avatar, still unused and past the gate, then copies the object
// from tmp/ to media/avatars/. unchanged is true when the account already
// wears it, a retry of a save whose answer was lost.
func (s *Services) prepareAvatar(ctx context.Context, p *Principal, mediaID string) (move *coverMove, unchanged bool, err error) {
	if !validUUID(mediaID) {
		return nil, false, invalid(avatarRefused)
	}
	var m *repository.MediaRow
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		rows, err := repository.GetMedia(ctx, tx, []string{mediaID})
		if err != nil {
			return err
		}
		if len(rows) != 1 || rows[0].AccountID != p.AccountID || rows[0].Kind != "avatar" {
			return invalid(avatarRefused)
		}
		m = &rows[0]
		if m.Stage == "confirmed" {
			current, err := repository.GetAccount(ctx, tx, p.AccountID)
			if err != nil {
				return err
			}
			if current.AvatarURL != nil && *current.AvatarURL == m.Key {
				unchanged = true
				return nil
			}
			return invalid(avatarRefused)
		}
		batch, err := repository.GetMediaBatch(ctx, tx, m.BatchID)
		if err != nil {
			return err
		}
		if batch.Status != "ready" {
			return invalid(avatarRefused)
		}
		if !squareWithin(m.Width, m.Height) {
			return invalid("Choose a square photo")
		}
		return nil
	})
	if err != nil || unchanged {
		return nil, unchanged, err
	}
	c := &coverMove{mediaID: mediaID, src: m.Key, dst: fmt.Sprintf("%s%s.jpg", s.avatarFolder(), mediaID), refused: avatarRefused}
	if err := s.Store.Copy(ctx, c.src, c.dst); err != nil {
		return nil, false, err
	}
	return c, false, nil
}

// afterAvatarChange runs once the new photo is saved: notifications written
// earlier carry a copy of the actor's picture, so it follows the account, and
// the replaced photo's object goes unless something still points at it.
func (s *Services) afterAvatarChange(ctx context.Context, accountID string, now, old *string) {
	if sameKey(now, old) {
		return
	}
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) error {
		return repository.RewriteActorAvatar(ctx, tx, accountID, now)
	}); err != nil {
		slog.WarnContext(ctx, "notification avatars not updated", "account", accountID, "error", err)
	}
	if s.ownAvatarKey(old) {
		s.dropUnreferenced(ctx, *old)
	}
}
