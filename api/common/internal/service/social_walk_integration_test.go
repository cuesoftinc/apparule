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
	if _, err := e.s.EnableDesigner(ctx, designer, "Designer", ""); err != nil {
		t.Fatal(err)
	}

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
	if _, err := e.s.EnableDesigner(ctx, designer, "Maker", ""); err != nil {
		t.Fatal(err)
	}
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

	captions := func(band, cur string) map[string]bool {
		t.Helper()
		page, err := e.s.Explore(ctx, viewer, repository.ExploreFilter{PriceBand: band, PriceCurrency: cur}, "", 50)
		if err != nil {
			t.Fatal(err)
		}
		got := map[string]bool{}
		for _, p := range page.Items {
			got[p.Caption] = true
		}
		return got
	}
	for key, want := range map[[2]string][]string{
		{"budget", "NGN"}:  {"ngn-budget"},
		{"mid", "NGN"}:     {"ngn-mid-low", "ngn-mid-high"},
		{"premium", "NGN"}: {"ngn-premium"},
		{"budget", "USD"}:  {"usd-50"},
		{"premium", "USD"}: {"usd-5000"},
		{"budget", "GBP"}:  {"gbp-300"},
		{"mid", "GBP"}:     {},
	} {
		band := key[0]
		got := captions(key[0], key[1])
		if len(got) != len(want) {
			t.Fatalf("band %s: got %v, want %v", band, got, want)
		}
		for _, c := range want {
			if !got[c] {
				t.Fatalf("band %s: got %v, want %v", band, got, want)
			}
		}
	}
	if got := captions("", ""); len(got) != len(items) {
		t.Fatalf("no band returns every post, in every currency: %v", got)
	}
	// A band without a currency, or in one with no bands, assumes none.
	for _, cur := range []string{"", "JPY"} {
		if got := captions("budget", cur); len(got) != len(items) {
			t.Fatalf("band with currency %q filters nothing: %v", cur, got)
		}
	}
}
