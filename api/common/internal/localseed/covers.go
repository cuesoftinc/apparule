package localseed

import (
	"bytes"
	"fmt"
	"image"
	"image/jpeg"
	"os"
	"path/filepath"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

// The cover pictures of the fashion weeks, events and live streams. Each is a
// crop of a seeded look photograph (or a Reel's poster frame when its clip is
// there) to the aspect the app draws it at: the Fashion Week card 353:140,
// the Event card 353:190 and the Live tile 170:260 (Figma 282:2044, 282:1992
// and the Live Tile set).
const (
	weekAspect  = 353.0 / 140
	eventAspect = 353.0 / 190
	liveAspect  = 170.0 / 260
)

// coverSlot names a cover and where its picture comes from: the Reel poster
// when that clip is in ReelsDir, else the look photograph. focus is where the
// crop sits on the picture, from the top (0) to the bottom (1).
type coverSlot struct {
	name   string
	aspect float64
	look   string
	reel   string
	focus  float64
}

var coverSlots = []coverSlot{
	{"week-dakar-fashion-week", weekAspect, "awa-grand-boubou", "", 0.2},
	{"week-africa-fashion-week-nigeria", weekAspect, "iyabo-agbada-royal", "", 0.2},
	{"week-lagos-fashion-week", weekAspect, "adaora-blush-ballgown", "", 0.2},
	{"week-nigeria-fashion-week", weekAspect, "aisha-embroidered-kaftan", "", 0.2},
	{"week-epic-fashion-week", weekAspect, "ifeoma-red-gown", "", 0.2},
	{"week-soweto-fashion-week", weekAspect, "thandi-shweshwe-dress", "", 0.2},
	{"week-the-week-of-fashion-south-africa", weekAspect, "thandi-suit-groom", "", 0.2},
	{"week-accra-fashion-week", weekAspect, "kwabena-kente-dress", "", 0.2},
	{"week-africa-fashion-week-london", weekAspect, "wanjiru-evening-gown", "", 0.2},
	{"week-african-fashion-week-toronto", weekAspect, "kwabena-kente-wedding", "", 0.2},

	{"event-aso-oke-runway", eventAspect, "iyabo-asooke-jacket", "", 0.26},
	{"event-afwn-aso-oke-showcase", eventAspect, "iyabo-sanyan-set", "", 0.26},
	{"event-africa-fashion-week-nigeria", eventAspect, "iyabo-agbada-royal", "", 0.26},
	{"event-dakar-fashion-week", eventAspect, "awa-grand-boubou", "", 0.26},
	{"event-awa-dakar-runway", eventAspect, "awa-robe-soiree", "", 0.26},
	{"event-african-fashion-week-miami", eventAspect, "adaora-velvet-cape", "", 0.26},
	{"event-edo-carnival", eventAspect, "ifeoma-aso-ebi-set", "", 0.26},

	{"live-ankara-fittings-live", liveAspect, "aisha-two-piece", "reel-aisha-stitching", 0.4},
	{"live-aso-oke-runway-live", liveAspect, "iyabo-asooke-jacket", "reel-salimata-runway", 0.4},
	{"live-ankara-fittings-last-week", liveAspect, "aisha-jumpsuit", "reel-wanjiru-fitting", 0.4},
	{"live-aso-oke-weaving-demo", liveAspect, "iyabo-asooke-bag", "reel-iyabo-loom", 0.4},
}

// cover is a finished cover picture and where it is stored.
type cover struct {
	key           string
	data          []byte
	width, height int
}

func (r *run) coverKey(name string) string {
	return fmt.Sprintf("%s/media/covers/seed-%s.jpg", r.prefix, name)
}

// coverSources are the pictures a slot can be cut from, best first: the Reel
// poster when that clip is in ReelsDir, then the look photograph.
func (r *run) coverSources(s coverSlot) [][]byte {
	var out [][]byte
	if s.reel != "" && r.o.ReelsDir != "" && (!r.o.Sandbox || sandboxClip(s.reel)) {
		if data, err := os.ReadFile(filepath.Join(r.o.ReelsDir, s.reel, "poster.jpg")); err == nil {
			out = append(out, data)
		}
	}
	if ph, ok := r.photos[postFile(s.look)]; ok {
		out = append(out, ph.data)
	}
	return out
}

// cropCover cuts the widest (or tallest) piece of a JPEG with the given
// width-to-height ratio, centred across and at focus down.
func cropCover(src []byte, aspect, focus float64) ([]byte, int, int, error) {
	img, err := jpeg.Decode(bytes.NewReader(src))
	if err != nil {
		return nil, 0, 0, err
	}
	b := img.Bounds()
	w, h := b.Dx(), b.Dy()
	cw, ch := w, int(float64(w)/aspect)
	if ch > h {
		cw, ch = int(float64(h)*aspect), h
	}
	x := b.Min.X + (w-cw)/2
	y := b.Min.Y + min(max(int(focus*float64(h))-ch/2, 0), h-ch)
	sub, ok := img.(interface {
		SubImage(image.Rectangle) image.Image
	})
	if !ok {
		return nil, 0, 0, fmt.Errorf("cover source cannot be cropped")
	}
	var buf bytes.Buffer
	if err := jpeg.Encode(&buf, sub.SubImage(image.Rect(x, y, x+cw, y+ch)), &jpeg.Options{Quality: 88}); err != nil {
		return nil, 0, 0, err
	}
	return buf.Bytes(), cw, ch, nil
}

// putCoverObjects builds every cover and stores it before the database changes.
func (r *run) putCoverObjects(store storage.Store) error {
	r.covers = map[string]*cover{}
	for _, s := range coverSlots {
		if r.o.Sandbox && strings.HasPrefix(s.name, "live-") {
			continue // the sandbox has no live streams to cover
		}
		var data []byte
		var w, h int
		var err error
		sources := r.coverSources(s)
		for _, src := range sources {
			if data, w, h, err = cropCover(src, s.aspect, s.focus); err == nil {
				break
			}
		}
		if len(sources) == 0 {
			r.o.Logf("no photograph for the %s cover: it stays without one", s.name)
			continue
		}
		if err != nil {
			return fmt.Errorf("cover %s: %w", s.name, err)
		}
		c := &cover{key: r.coverKey(s.name), data: data, width: w, height: h}
		if err := store.Put(r.ctx, c.key, data, "image/jpeg"); err != nil {
			return fmt.Errorf("store %s: %w", c.key, err)
		}
		r.covers[s.name] = c
	}
	return nil
}

// coverMedia writes the media row an event or live stream points at for its
// cover and returns its id; nil when the cover has no picture.
func (r *run) coverMedia(tx pgx.Tx, name, kind, account string) (any, error) {
	c := r.covers[name]
	if c == nil {
		return nil, nil
	}
	batch, media := seedID("cover-batch", name), seedID("cover-media", name)
	if _, err := tx.Exec(r.ctx, `INSERT INTO media_batch (id, account_id, kind, status) VALUES ($1, $2, $3, 'ready')
		ON CONFLICT (id) DO NOTHING`, batch, account, kind); err != nil {
		return nil, err
	}
	if _, err := tx.Exec(r.ctx, `INSERT INTO media (id, batch_id, account_id, kind, position, object_key, width, height, size_bytes, stage)
		VALUES ($1, $2, $3, $4, 0, $5, $6, $7, $8, 'confirmed')
		ON CONFLICT (id) DO UPDATE SET object_key = EXCLUDED.object_key, width = EXCLUDED.width, height = EXCLUDED.height,
			size_bytes = EXCLUDED.size_bytes`, media, batch, account, kind, c.key, c.width, c.height, len(c.data)); err != nil {
		return nil, err
	}
	return media, nil
}

// weekCoverKey is the object key a fashion week's cover is stored at, or nil.
func (r *run) weekCoverKey(slug string) any {
	if c := r.covers["week-"+slug]; c != nil {
		return c.key
	}
	return nil
}
