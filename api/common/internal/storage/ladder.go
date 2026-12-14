package storage

import (
	"context"
	"errors"
	"regexp"
	"strconv"
	"strings"
)

// LadderWidths are the WebP copies api/uploads writes beside a picture's JPEG
// master (api/uploads/src/upload/image-variants.ts): <stem>.w<width>.webp.
// A width at or past the master's own is not written.
var LadderWidths = []int{320, 640, 1080}

var variantName = regexp.MustCompile(`^(.*)\.w(\d+)\.webp$`)

// VariantKey is the key of a master's copy at width.
func VariantKey(master string, width int) string {
	return strings.TrimSuffix(master, ".jpg") + ".w" + strconv.Itoa(width) + ".webp"
}

// MasterOf is the master a ladder copy belongs to; false for any other key.
func MasterOf(key string) (string, bool) {
	m := variantName.FindStringSubmatch(key)
	if m == nil {
		return "", false
	}
	return m[1] + ".jpg", true
}

// Laddered reports whether key names a picture api/uploads cleaned, which may
// carry a ladder: a .jpg under tmp/, review/, media/ or attachments/, never a
// capture's measurement photo, a video's poster, a try-on render or a 3D
// garment preview, which other services write without one.
func Laddered(s Store, key string) bool {
	if !strings.HasSuffix(key, ".jpg") {
		return false
	}
	rest, ok := strings.CutPrefix(key, s.Prefix()+"/")
	if !ok {
		return false
	}
	for _, skip := range []string{"tmp/capture/", "review/capture/", "media/video/", "media/tryon-render/", "media/garment3d/"} {
		if strings.HasPrefix(rest, skip) {
			return false
		}
	}
	for _, area := range []string{"tmp/", "review/", "media/", "attachments/"} {
		if strings.HasPrefix(rest, area) {
			return true
		}
	}
	return false
}

// ladder makes a picture's copies follow its master: Copy copies them (the
// copies first, so a copied master means its ladder arrived) and Delete
// deletes them, at every promotion, purge and sweep without each caller
// knowing. A master stored before the ladder existed has none; its missing
// copies are skipped.
type ladder struct{ Store }

func withLadder(s Store) Store { return &ladder{Store: s} }

func (l *ladder) Copy(ctx context.Context, src, dst string) error {
	if Laddered(l.Store, src) && strings.HasSuffix(dst, ".jpg") {
		for _, w := range LadderWidths {
			err := l.Store.Copy(ctx, VariantKey(src, w), VariantKey(dst, w))
			if err != nil && !errors.Is(err, ErrMissing) {
				return err
			}
		}
	}
	return l.Store.Copy(ctx, src, dst)
}

func (l *ladder) Delete(ctx context.Context, key string) error {
	if err := l.Store.Delete(ctx, key); err != nil {
		return err
	}
	if !Laddered(l.Store, key) {
		return nil
	}
	for _, w := range LadderWidths {
		if err := l.Store.Delete(ctx, VariantKey(key, w)); err != nil {
			return err
		}
	}
	return nil
}
