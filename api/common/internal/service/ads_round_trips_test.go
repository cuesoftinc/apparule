package service_test

import (
	"context"
	"testing"

	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// The ad slot every feed page and story tray asks for was a transaction of six statements (about 39 ms each in
// production, N250): the viewer's facts and the candidates now come back in one round trip.
func TestAdSlotReadsTheViewerAndTheCandidatesInOneRoundTrip(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	post := a.post(t, d, "Adire shirt", "adire")
	a.running(t, d, campaignBody(post, nil))
	viewer := a.viewer(t)

	cfg := a.s.DB.Pool.Config()
	count := &trips{}
	cfg.ConnConfig.Tracer = count
	pool, err := pgxpool.NewWithConfig(context.Background(), cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	a.s.DB = &repository.DB{Pool: pool}

	a.slot(t, viewer, "feed", 10) // the first call prepares its statements
	count.n.Store(0)
	if got := a.slot(t, viewer, "feed", 10); len(got) != 1 {
		t.Fatalf("served %d ads, want 1", len(got))
	}
	if n := count.n.Load(); n != 1 {
		t.Fatalf("the ad slot made %d round trips, want 1", n)
	}
}
