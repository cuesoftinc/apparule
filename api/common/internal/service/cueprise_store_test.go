package service_test

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"sync/atomic"
	"testing"

	"github.com/alicebob/miniredis/v2"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

type fakeCueprise struct{ fail bool }

func (f fakeCueprise) Config(_ context.Context, apiURL string) (string, string, error) {
	if f.fail || strings.Contains(apiURL, "nowhere") {
		return "", "", errors.New("no store")
	}
	return "Ayoni Atelier", "https://cdn.example.com/logo.png", nil
}

func (fakeCueprise) Products(context.Context, string, int) ([]service.CuepriseProduct, error) {
	return []service.CuepriseProduct{
		{ID: "p1", Slug: "lace-top", Name: "Lace Top", ImageURL: "https://cdn.example.com/lace.jpg", Price: 1500000, Currency: "NGN"},
		{ID: "p2", Slug: "no-picture", Name: "No Picture"},
	}, nil
}

func TestADesignerConnectsACuepriseStoreAndItsItemsShowOnTheirShop(t *testing.T) {
	g := glueSetup(t)
	g.s.Cueprise = fakeCueprise{}
	ada, viewer := g.maker(t, "ada"), g.person(t, "viewer")

	if st, _ := g.call(t, viewer, "PUT", "/designer/cueprise-store", map[string]any{"api_url": "https://api.shop.example.com"}); st != 403 {
		t.Fatalf("a non-designer connects: %d", st)
	}
	for _, bad := range []string{"http://api.shop.example.com", "https://user:pw@shop.example.com", "https://shop.example.com/x?y=1", "shop"} {
		if st, _ := g.call(t, ada, "PUT", "/designer/cueprise-store", map[string]any{"api_url": bad}); st != 422 {
			t.Fatalf("%q accepted: %d", bad, st)
		}
	}
	if st, body := g.call(t, ada, "PUT", "/designer/cueprise-store", map[string]any{"api_url": "https://nowhere.example.com"}); st != 422 || body["error"] == nil {
		t.Fatalf("an unreachable store connects: %d %v", st, body)
	}
	if st, body := g.call(t, viewer, "GET", "/profiles/"+ada.Username+"/shop", nil); st != 200 || body["connected"] != false {
		t.Fatalf("before connecting: %d %v", st, body)
	}
	st, store := g.call(t, ada, "PUT", "/designer/cueprise-store", map[string]any{"api_url": "https://api.shop.example.com", "storefront_url": "https://shop.example.com"})
	if st != 200 || store["name"] != "Ayoni Atelier" {
		t.Fatalf("connect: %d %v", st, store)
	}
	st, shop := g.call(t, viewer, "GET", "/profiles/"+ada.Username+"/shop", nil)
	items, _ := shop["items"].([]any)
	if st != 200 || shop["connected"] != true || len(items) != 1 {
		t.Fatalf("shop: %d %v", st, shop)
	}
	item := items[0].(map[string]any)
	if item["url"] != "https://shop.example.com/shop/lace-top" || item["name"] != "Lace Top" {
		t.Fatalf("item: %v", item)
	}
	if _, leaked := shop["store"].(map[string]any)["api_url"]; leaked {
		t.Fatalf("the shop leaks the API address: %v", shop["store"])
	}
	if st, _ := g.call(t, ada, "DELETE", "/designer/cueprise-store", nil); st != 204 {
		t.Fatalf("disconnect: %d", st)
	}
	if _, shop := g.call(t, viewer, "GET", "/profiles/"+ada.Username+"/shop", nil); shop["connected"] != false {
		t.Fatalf("after disconnecting: %v", shop)
	}
}

type countingCueprise struct{ calls *atomic.Int32 }

func (countingCueprise) Config(context.Context, string) (string, string, error) {
	return "Counted", "", nil
}

func (c countingCueprise) Products(context.Context, string, int) ([]service.CuepriseProduct, error) {
	c.calls.Add(1)
	return []service.CuepriseProduct{{ID: "p1", Slug: "a", Name: "A", ImageURL: "https://cdn.example.com/a.jpg"}}, nil
}

func TestABlockedViewerCannotSeeAShop(t *testing.T) {
	g := glueSetup(t)
	g.s.Cueprise = fakeCueprise{}
	ada, viewer := g.maker(t, "adab"), g.person(t, "viewerb")
	if st, _ := g.call(t, ada, "PUT", "/designer/cueprise-store", map[string]any{"api_url": "https://api.blocked.example.com"}); st != 200 {
		t.Fatalf("connect: %d", st)
	}
	if st, _ := g.call(t, viewer, "GET", "/profiles/"+ada.Username+"/shop", nil); st != 200 {
		t.Fatalf("before the block: %d", st)
	}
	g.exec(t, `INSERT INTO block (blocker_id, blocked_id) VALUES ($1, $2)`, ada.AccountID, viewer.AccountID)
	if st, body := g.call(t, viewer, "GET", "/profiles/"+ada.Username+"/shop", nil); st != 404 {
		t.Fatalf("a blocked viewer reads the shop: %d %v", st, body)
	}
}

func TestShopReadsAreCachedPerStore(t *testing.T) {
	g := glueSetup(t)
	calls := &atomic.Int32{}
	g.s.Cueprise = countingCueprise{calls: calls}
	ada, viewer := g.maker(t, "adac"), g.person(t, "viewerc")
	if st, _ := g.call(t, ada, "PUT", "/designer/cueprise-store", map[string]any{"api_url": "https://api.cached.example.com"}); st != 200 {
		t.Fatalf("connect: %d", st)
	}
	for i := 0; i < 5; i++ {
		if st, _ := g.call(t, viewer, "GET", "/profiles/"+ada.Username+"/shop", nil); st != 200 {
			t.Fatalf("read %d: %d", i, st)
		}
	}
	if n := calls.Load(); n != 1 {
		t.Fatalf("Cueprise was called %d times for 5 profile views, want 1", n)
	}
}

// limitedGlue gives the service a real limiter on an in-memory Redis.
func limitedGlue(t *testing.T) *glue {
	t.Helper()
	g := glueSetup(t)
	mr := miniredis.RunT(t)
	g.s.Limiter = ratelimit.New(config.Redis{Host: mr.Host(), Port: mr.Port()})
	g.s.Cueprise = fakeCueprise{}
	return g
}

func TestConnectingACuepriseStoreIsLimitedPerAccount(t *testing.T) {
	g := limitedGlue(t)
	ada, bea := g.maker(t, "adal"), g.maker(t, "beal")
	body := map[string]any{"api_url": "https://api.limit.example.com"}
	for i := 1; i <= 6; i++ {
		if st, out := g.call(t, ada, "PUT", "/designer/cueprise-store", body); st != 200 {
			t.Fatalf("connect %d of 6: %d %v", i, st, out)
		}
	}
	st, out := g.call(t, ada, "PUT", "/designer/cueprise-store", body)
	if st != 429 || errCode(out) != "rate_limited" {
		t.Fatalf("the 7th connect in a minute: %d %v", st, out)
	}
	if st, out := g.call(t, bea, "PUT", "/designer/cueprise-store", map[string]any{"api_url": "https://api.other.example.com"}); st != 200 {
		t.Fatalf("another designer shares the limit: %d %v", st, out)
	}
}

func TestOneCuepriseStoreTakesTwentyConnectsAMinuteFromAnyone(t *testing.T) {
	g := limitedGlue(t)
	body := map[string]any{"api_url": "https://api.busy.example.com"}
	for i := 1; i <= 21; i++ {
		designer := g.maker(t, fmt.Sprintf("busy%02d", i))
		st, out := g.call(t, designer, "PUT", "/designer/cueprise-store", body)
		switch {
		case i <= 20 && st != 200:
			t.Fatalf("connect %d to one store: %d %v", i, st, out)
		case i == 21 && st != 429:
			t.Fatalf("the 21st connect to one store in a minute: %d %v", st, out)
		}
	}
}

func TestReadingShopsIsLimitedPerAccount(t *testing.T) {
	g := limitedGlue(t)
	ada, viewer, other := g.maker(t, "adar"), g.person(t, "viewerr"), g.person(t, "otherr")
	if st, _ := g.call(t, ada, "PUT", "/designer/cueprise-store", map[string]any{"api_url": "https://api.reads.example.com"}); st != 200 {
		t.Fatalf("connect: %d", st)
	}
	for i := 1; i <= 120; i++ {
		if st, out := g.call(t, viewer, "GET", "/profiles/"+ada.Username+"/shop", nil); st != 200 {
			t.Fatalf("read %d of 120: %d %v", i, st, out)
		}
	}
	st, out := g.call(t, viewer, "GET", "/profiles/"+ada.Username+"/shop", nil)
	if st != 429 || errCode(out) != "rate_limited" {
		t.Fatalf("the 121st shop read in a minute: %d %v", st, out)
	}
	if st, _ := g.call(t, other, "GET", "/profiles/"+ada.Username+"/shop", nil); st != 200 {
		t.Fatalf("another account shares the limit: %d", st)
	}
}
