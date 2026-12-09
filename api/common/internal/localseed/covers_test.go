package localseed

import (
	"bytes"
	"context"
	"image"
	"image/color"
	"image/jpeg"
	"math"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// Every cover slot the app draws is filled with a picture of the aspect the
// card draws it at, read back through the service the screens call.
func TestEverySeededWeekEventAndStreamHasACover(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	store := newStore()
	spec, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	clips := []string{"reel-wanjiru-fitting", "reel-iyabo-loom", "reel-aisha-stitching", "reel-salimata-runway"}
	o := options(writeImages(t, spec), false)
	o.ReelsDir = reelsDir(t, clips...)
	for _, k := range clips {
		var buf bytes.Buffer
		img := image.NewRGBA(image.Rect(0, 0, 72, 128))
		for x := range 72 {
			for y := range 128 {
				img.Set(x, y, color.RGBA{uint8(x * 3), uint8(y), 90, 255})
			}
		}
		if err := jpeg.Encode(&buf, img, nil); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(o.ReelsDir, k, "poster.jpg"), buf.Bytes(), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := Run(ctx, db, store, o); err != nil {
		t.Fatal(err)
	}
	addAccount(t, db, "cover.phone@example.com", "cover.phone")
	var p *service.Principal
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		id, err := repository.AccountByUsername(ctx, tx, "cover.phone")
		if err != nil {
			return err
		}
		p, err = repository.LoadPrincipal(ctx, tx, id)
		return err
	}); err != nil {
		t.Fatal(err)
	}
	s := &service.Services{DB: db, Store: store, Config: &config.Config{}, Now: time.Now}

	hub, err := s.FashionWeeks(ctx, p, service.Paging{Limit: 50})
	if err != nil {
		t.Fatal(err)
	}
	weeks := hub.(struct {
		Items      []model.FashionWeek `json:"items"`
		NextCursor *string             `json:"next_cursor"`
	}).Items
	if len(weeks) != 10 {
		t.Fatalf("the hub holds %d weeks", len(weeks))
	}
	events := 0
	for _, w := range weeks {
		if w.CoverURL == nil || *w.CoverURL == "" {
			t.Errorf("fashion week %s has no cover", w.Slug)
		}
		detail, err := s.FashionWeek(ctx, p, w.Slug)
		if err != nil {
			t.Fatal(err)
		}
		if detail.CoverURL == nil {
			t.Errorf("fashion week %s has no cover on its page", w.Slug)
		}
		for _, e := range detail.Events {
			events++
			if e.CoverURL == nil || *e.CoverURL == "" {
				t.Errorf("event %q of %s has no cover", e.Title, w.Slug)
			}
		}
	}
	if events == 0 {
		t.Fatal("no week lists an event, so no event cover was read")
	}
	live, err := s.LiveList(ctx, p, service.Paging{Limit: 20})
	if err != nil {
		t.Fatal(err)
	}
	for _, l := range append(append([]model.LiveStream{}, live.Now...), live.Upcoming...) {
		if l.CoverURL == nil || *l.CoverURL == "" {
			t.Errorf("stream %q has no cover", l.Title)
		}
	}
	if len(live.Now) != 1 || len(live.Upcoming) != 1 || len(live.Replays) != 2 {
		t.Fatalf("live %d now, %d upcoming, %d replays", len(live.Now), len(live.Upcoming), len(live.Replays))
	}
	for _, rp := range live.Replays {
		if rp.Playback.PosterURL == nil || *rp.Playback.PosterURL == "" {
			t.Errorf("replay %q has no poster", rp.Caption)
		}
	}

	// Every slot has a picture, cut to the aspect its card draws.
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		rows, err := tx.Query(ctx, `SELECT 'week', fw.slug, null::int, null::int FROM fashion_week fw WHERE fw.cover_object_key IS NULL
			UNION ALL SELECT 'event', e.title, m.width, m.height FROM event e LEFT JOIN media m ON m.id = e.cover_media_id WHERE m.id IS NULL OR m.height = 0 OR abs(m.width::float / m.height - $1) > 0.06
			UNION ALL SELECT 'stream', l.title, m.width, m.height FROM live_stream l LEFT JOIN media m ON m.id = l.cover_media_id WHERE m.id IS NULL OR m.height = 0 OR abs(m.width::float / m.height - $2) > 0.06`,
			eventAspect, liveAspect)
		if err != nil {
			return err
		}
		defer rows.Close()
		for rows.Next() {
			var kind, name string
			var w, h *int
			if err := rows.Scan(&kind, &name, &w, &h); err != nil {
				return err
			}
			t.Errorf("%s %q has no cover or one of the wrong aspect (%v x %v)", kind, name, w, h)
		}
		return rows.Err()
	}); err != nil {
		t.Fatal(err)
	}
}

func TestCropCoverKeepsTheAspect(t *testing.T) {
	var buf bytes.Buffer
	if err := jpeg.Encode(&buf, image.NewRGBA(image.Rect(0, 0, 1350, 1688)), nil); err != nil {
		t.Fatal(err)
	}
	for _, aspect := range []float64{weekAspect, eventAspect, liveAspect} {
		_, w, h, err := cropCover(buf.Bytes(), aspect, 0.3)
		if err != nil || math.Abs(float64(w)/float64(h)-aspect) > 0.01 {
			t.Fatalf("aspect %.3f cut to %dx%d (%v)", aspect, w, h, err)
		}
	}
}
