package service_test

import (
	"context"
	"encoding/json"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func followerItems(t *testing.T, out any, err error) []map[string]any {
	t.Helper()
	if err != nil {
		t.Fatalf("followers: %v", err)
	}
	raw, _ := json.Marshal(out)
	var got struct {
		Items []map[string]any `json:"items"`
	}
	if err := json.Unmarshal(raw, &got); err != nil || got.Items == nil {
		t.Fatalf("followers must be an empty list, not null: %s %v", raw, err)
	}
	return got.Items
}

func TestFollowersOfAUserWithNoFollowersIsAnEmptyList(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	shopper := e.signIn(t, "uid-shopper", "shopper@example.com")
	other := e.signIn(t, "uid-other", "other@example.com")
	designer := e.signIn(t, "uid-designer", "designer@example.com")
	if _, err := enableAdultDesigner(e.s, ctx, designer, "Designer", ""); err != nil {
		t.Fatal(err)
	}
	everyoneAnswered18(t, e)

	out, err := e.s.Followers(ctx, shopper, shopper.Username, service.Paging{Limit: 20})
	if items := followerItems(t, out, err); len(items) != 0 {
		t.Fatalf("a regular user has no followers: %v", items)
	}
	out, err = e.s.Followers(ctx, shopper, other.Username, service.Paging{Limit: 20})
	if items := followerItems(t, out, err); len(items) != 0 {
		t.Fatalf("another regular user has no followers: %v", items)
	}
	out, err = e.s.Followers(ctx, shopper, designer.Username, service.Paging{Limit: 20})
	if items := followerItems(t, out, err); len(items) != 0 {
		t.Fatalf("a designer nobody follows has no followers: %v", items)
	}

	if err := e.s.SetFollow(ctx, shopper, designer.Username, true); err != nil {
		t.Fatal(err)
	}
	out, err = e.s.Followers(ctx, other, designer.Username, service.Paging{Limit: 20})
	if items := followerItems(t, out, err); len(items) != 1 || items[0]["username"] != shopper.Username {
		t.Fatalf("a designer's followers: %v", items)
	}

	if _, err := e.s.Followers(ctx, shopper, "no-such-handle", service.Paging{Limit: 20}); code(err) != "not_found" {
		t.Fatalf("a missing profile is not_found: %v", err)
	}
	if err := e.s.SetBlock(ctx, other, shopper.Username, true); err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.Followers(ctx, other, shopper.Username, service.Paging{Limit: 20}); code(err) != "not_found" {
		t.Fatalf("a blocked regular user is not visible: %v", err)
	}
	if err := e.s.SetBlock(ctx, other, designer.Username, true); err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.Followers(ctx, other, designer.Username, service.Paging{Limit: 20}); code(err) != "not_found" {
		t.Fatalf("a blocked designer is not visible: %v", err)
	}
}

func TestExplorePriceBandsStayInTheirOwnCurrency(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	viewer := e.signIn(t, "uid-viewer", "viewer@example.com")
	designer := e.signIn(t, "uid-maker", "maker@example.com")
	if _, err := enableAdultDesigner(e.s, ctx, designer, "Maker", ""); err != nil {
		t.Fatal(err)
	}
	everyoneAnswered18(t, e)
	designer = e.refresh(t, designer)

	type item struct {
		caption  string
		currency string
		minor    int64
	}
	items := []item{
		{"ngn-budget", "NGN", 2_200_000},
		{"ngn-mid-low", "NGN", 2_500_000},
		{"ngn-mid-high", "NGN", 10_000_000},
		{"ngn-premium", "NGN", 10_000_001},
		{"usd-50", "USD", 5_000},
		{"usd-5000", "USD", 500_000},
		{"gbp-300", "GBP", 30_000},
		{"jpy-8000", "JPY", 8_000},
	}
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		for _, it := range items {
			price := it.minor
			id, err := repository.InsertPost(ctx, tx, repository.NewPost{DesignerID: *designer.DesignerID, Caption: it.caption, BasePriceCents: &price, Currency: it.currency, TurnaroundDays: 7}, nil)
			if err != nil {
				return err
			}
			if _, err := tx.Exec(ctx, `UPDATE post SET currency = $2 WHERE id = $1`, id, it.currency); err != nil {
				return err
			}
		}
		return nil
	})

	captions := func(band string) map[string]bool {
		t.Helper()
		page, err := e.s.Explore(ctx, viewer, repository.ExploreFilter{PriceBand: band}, "", 50)
		if err != nil {
			t.Fatal(err)
		}
		got := map[string]bool{}
		for _, p := range page.Items {
			got[p.Caption] = true
		}
		return got
	}
	for band, want := range map[string][]string{
		"budget":  {"ngn-budget"},
		"mid":     {"ngn-mid-low", "ngn-mid-high"},
		"premium": {"ngn-premium"},
	} {
		got := captions(band)
		if len(got) != len(want) {
			t.Fatalf("band %s: got %v, want %v", band, got, want)
		}
		for _, c := range want {
			if !got[c] {
				t.Fatalf("band %s: got %v, want %v", band, got, want)
			}
		}
	}
	if got := captions(""); len(got) != len(items) {
		t.Fatalf("no band returns every post, in every currency: %v", got)
	}
}

// everyoneAnswered18 sets every account in the test database to 18 or older,
// so the D72 discovery rule leaves the walk's lists as they are.
func everyoneAnswered18(t *testing.T, e *env) {
	t.Helper()
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET age_band = '18_plus'`)
		return err
	})
}
