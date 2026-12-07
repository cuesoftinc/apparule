package localseed

import (
	"context"
	"encoding/json"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func principalOf(t *testing.T, db *repository.DB, username string) *service.Principal {
	t.Helper()
	var p *service.Principal
	err := db.AsSystem(context.Background(), func(tx pgx.Tx) error {
		id, err := repository.AccountByUsername(context.Background(), tx, username)
		if err != nil {
			return err
		}
		p, err = repository.LoadPrincipal(context.Background(), tx, id)
		return err
	})
	if err != nil {
		t.Fatal(err)
	}
	return p
}

func TestSocialGlueSeedReadsBackThroughTheFeedAndTheQueue(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	store := newStore()
	spec, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	if _, err := Run(ctx, db, store, options(writeImages(t, spec), false)); err != nil {
		t.Fatal(err)
	}
	svc := &service.Services{DB: db, Store: store, Config: &config.Config{}, Now: time.Now}

	// Every seeded account has answered the age screen; the named minor is held to its rules.
	if n := count(t, db, `SELECT count(*) FROM account WHERE email LIKE '%@'||$1 AND age_band IS NULL`, EmailDomain); n != 0 {
		t.Fatalf("%d seeded accounts have no age band", n)
	}
	if !principalOf(t, db, glueMinors[0]).Minor() || principalOf(t, db, "maisonadaora").Minor() || principalOf(t, db, walker.Username).Minor() {
		t.Fatal("age bands: the minor is held to the 13_17 rules and the others are adults")
	}

	// A repost's count is its rows, and the two designer reposts of one look are one card on Following with "others: 1".
	if n := count(t, db, `SELECT count(*) FROM post p WHERE p.repost_count <> (SELECT count(*) FROM repost r WHERE r.post_id = p.id)`); n != 0 {
		t.Fatalf("%d posts whose repost_count differs from their repost rows", n)
	}
	me := principalOf(t, db, walker.Username)
	feed, err := svc.Feed(ctx, me, "following", "", 100)
	if err != nil {
		t.Fatal(err)
	}
	var attributed, hero int
	for _, it := range feed.Items {
		if it.RepostedBy != nil {
			attributed++
		}
		if it.ID == seedID("post", "aiko-haori") {
			hero++
			if it.RepostedBy == nil || it.RepostedBy.Others != 1 || it.RepostCount < 2 {
				t.Fatalf("aiko-haori on Following: %+v", it.RepostedBy)
			}
		}
	}
	if hero != 1 || attributed < 4 {
		t.Fatalf("Following shows each reposted look once with its attribution: %d of aiko-haori, %d attributed", hero, attributed)
	}
	fy, err := svc.Feed(ctx, me, "for_you", "", 100)
	if err != nil {
		t.Fatal(err)
	}
	for _, it := range fy.Items {
		if it.RepostedBy != nil {
			t.Fatal("For You carries a repost attribution")
		}
	}
	tab, err := svc.Reposts(ctx, me, "temi.adeyemi", "", 50)
	if err != nil || len(tab.Items) != 1 || tab.Items[0].ID != seedID("post", "adaora-ivory-mermaid") {
		t.Fatalf("a shopper's Reposts tab: %v %+v", err, tab.Items)
	}

	// The block hides each from the other.
	blocker := principalOf(t, db, "chloe.mr")
	if _, err := svc.Profile(ctx, blocker, "jonas.vogel"); err == nil {
		t.Fatal("the blocker sees the blocked account's profile")
	}

	// The queue holds the user reports, collapsed by subject, and the system flag with no reporter.
	staff := &service.Principal{AccountID: me.AccountID, IsStaff: true}
	q, err := svc.ModerationQueueOf(ctx, staff, "", service.Paging{Limit: 50})
	if err != nil {
		t.Fatal(err)
	}
	type row = struct {
		Items []struct {
			SubjectKind string `json:"subject_kind"`
			Source      string `json:"source"`
			ReportCount int    `json:"report_count"`
		} `json:"items"`
	}
	raw, _ := jsonRoundTrip[row](q)
	var kemi, system int
	for _, it := range raw.Items {
		if it.Source == "system" {
			system++
		}
		if it.SubjectKind == "post" && it.ReportCount == 2 {
			kemi++
		}
	}
	if len(raw.Items) != 4 || system != 1 || kemi != 1 {
		t.Fatalf("queue rows: %+v", raw.Items)
	}
}

func jsonRoundTrip[T any](v any) (T, error) {
	var out T
	b, err := json.Marshal(v)
	if err != nil {
		return out, err
	}
	return out, json.Unmarshal(b, &out)
}
