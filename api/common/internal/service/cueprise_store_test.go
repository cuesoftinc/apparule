package service_test

import (
	"context"
	"errors"
	"strings"
	"testing"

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
