package service

import (
	"context"
	"strings"
	"sync"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

// pictureSigners bounds the signings one response runs at once (each is an
// IAM call on Cloud Run until the signed URL is cached).
const pictureSigners = 8

// cdnDay is how long a CDN-signed picture URL stays the same: every instance
// signs one picture with the same expiry for a whole UTC day, so a browser or
// the app keeps it under one URL, and the URL is good for at least a day more.
const cdnDay = 24 * time.Hour

// signPostMedia signs each post picture's master and the copies its master
// records (storage.Variants: written at upload, or by the backfill once every
// copy exists) in place, a few at a time. Only recorded copies narrower than
// the master are offered, never a width guessed from the naming convention,
// so a picture stored before the ladder offers its master alone. A client
// that still fails to load a copy falls back to the master URL.
func (s *Services) signPostMedia(ctx context.Context, media []*model.PostMedia) {
	sign := s.mediaURL(ctx)
	sem := make(chan struct{}, pictureSigners)
	var wg sync.WaitGroup
	for _, m := range media {
		wg.Add(1)
		sem <- struct{}{}
		go func(m *model.PostMedia) {
			defer func() { <-sem; wg.Done() }()
			key := m.URL
			m.URL = sign(key)
			m.Variants = nil
			if m.URL == "" || m.Width <= 0 || m.Height <= 0 || !storage.Laddered(s.Store, key) {
				return
			}
			widths, err := storage.Variants(ctx, s.Store, key)
			if err != nil {
				return // the master alone; a stat failure never breaks the picture
			}
			for _, w := range widths {
				if w >= m.Width {
					break
				}
				u := s.ladderURL(ctx, key, w, sign)
				if u == "" {
					continue
				}
				m.Variants = append(m.Variants, model.MediaVariant{Width: w, Height: (m.Height*w + m.Width/2) / m.Width, URL: u})
			}
		}(m)
	}
	wg.Wait()
}

// ladderURL is the URL of master's copy at width: from the CDN under the
// master's own prefix signature where pictures are on the CDN, else signed by
// the store.
func (s *Services) ladderURL(_ context.Context, master string, width int, sign func(string) string) string {
	rung := storage.VariantKey(master, width)
	if u, ok := s.cdnPicture(master, rung); ok {
		return u
	}
	return sign(rung)
}

// cdnPicture is key's CDN URL under one signature for master and its ladder
// (the URL prefix "<stem>."), key being master or one of its rungs; false where
// pictures are not on the CDN or master is not under media/.
func (s *Services) cdnPicture(master, key string) (string, bool) {
	if !s.ImageCDN.Enabled() || !strings.HasPrefix(master, s.Store.Prefix()+"/media/") {
		return "", false
	}
	prefix := master
	if stem, ok := strings.CutSuffix(master, ".jpg"); ok {
		prefix = stem + "."
	}
	now := time.Now()
	if s.Now != nil {
		now = s.Now()
	}
	expires := now.UTC().Truncate(cdnDay).Add(2 * cdnDay)
	return s.ImageCDN.URL(key) + "?" + s.ImageCDN.PrefixQuery(s.ImageCDN.URL(prefix), expires), true
}
