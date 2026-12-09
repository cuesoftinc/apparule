package localseed

import (
	"context"
	"fmt"
	"os"
	"path/filepath"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// reelsDir makes the folders `make seed-reels` leaves, with stand-in files.
func reelsDir(t *testing.T, keys ...string) string {
	t.Helper()
	dir := t.TempDir()
	for _, k := range keys {
		if err := os.MkdirAll(filepath.Join(dir, k), 0o755); err != nil {
			t.Fatal(err)
		}
		for _, f := range []string{"master.m3u8", "v0.m3u8", "poster.jpg", "source.mp4", "seg00.ts"} {
			if err := os.WriteFile(filepath.Join(dir, k, f), []byte(k+f), 0o644); err != nil {
				t.Fatal(err)
			}
		}
	}
	return dir
}

// withWornPhotos writes the photographs of the shoppers' worn-it posts, which
// the walker's own stories use and the seed does not publish.
func withWornPhotos(t *testing.T, spec *Spec, dir string) {
	t.Helper()
	src := writeImages(t, spec)
	data, err := os.ReadFile(filepath.Join(src, "posts", postFile2(spec)))
	if err != nil {
		t.Fatal(err)
	}
	n := 0
	for _, p := range spec.Posts {
		if p.Designer == nil && n < 2 {
			if err := os.WriteFile(filepath.Join(dir, "posts", p.Key+".jpg"), data, 0o644); err != nil {
				t.Fatal(err)
			}
			n++
		}
	}
}

// postFile2 names one photograph writeImages made.
func postFile2(spec *Spec) string {
	for _, p := range spec.Posts {
		if p.Seedable() {
			return p.Key + ".jpg"
		}
	}
	return ""
}

func TestRunSeedsStoriesAndReelsAndIsIdempotent(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	store := newStore()
	spec, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	images := writeImages(t, spec)
	withWornPhotos(t, spec, images)
	o := options(images, false)
	o.ReelsDir = reelsDir(t, "reel-adaora-runway", "reel-jiwoo-fitting", "reel-awa-boubou", "reel-kwabena-turn", "reel-ifeoma-gown", "reel-salimata-catwalk", "reel-noor-velvet")
	first, err := Run(ctx, db, store, o)
	if err != nil {
		t.Fatal(err)
	}
	want := SocialCounts{Stories: 16, StoryVideos: 5, StoryViews: 4 + 2*3, StoryReplies: 2, Reels: 7, ReelLikes: 40, ReelComments: 9, Reposts: 3}
	if first.Social != want {
		t.Fatalf("first run created %+v, want %+v", first.Social, want)
	}
	if first.SocialTotals != want {
		t.Fatalf("totals %+v, want %+v", first.SocialTotals, want)
	}
	counts := func() []int {
		var out []int
		for _, q := range []string{"story_item", "story_view", "message", "conversation", "post", "post_media", "media_job", "repost", "comment", "post_like", "notification"} {
			out = append(out, count(t, db, "SELECT count(*) FROM "+q))
		}
		return out
	}
	before := counts()
	second, err := Run(ctx, db, store, o)
	if err != nil {
		t.Fatal(err)
	}
	if after := counts(); fmt.Sprint(before) != fmt.Sprint(after) {
		t.Fatalf("a second run changed the row counts: before %v, after %v", before, after)
	}
	if second.Social != (SocialCounts{}) || second.SocialTotals != want {
		t.Fatalf("a second run created %+v, totals %+v", second.Social, second.SocialTotals)
	}

	// What the walker's app reads: six rings and their own, four unseen.
	walkerID := first2(t, db, "SELECT id::text FROM account WHERE email = $1", WalkerEmail)
	var tray []string
	var unseen int
	read(t, db, walkerID, func(ctx context.Context, tx pgx.Tx) error {
		items, err := repository.StoryTray(ctx, tx, walkerID, 0, 20)
		for _, it := range items {
			tray = append(tray, it.Account.Username)
			if it.Unseen {
				unseen++
			}
		}
		if len(items) > 0 && !items[0].Own {
			t.Fatalf("own ring first: %v", items[0])
		}
		return err
	})
	if len(tray) != 7 || tray[0] != walker.Username || unseen != 4 {
		t.Fatalf("tray %v, %d unseen", tray, unseen)
	}
	// Own story: three viewers, one reacted, one replied.
	ownID := storyID(walker.Username, 0)
	read(t, db, walkerID, func(ctx context.Context, tx pgx.Tx) error {
		viewers, err := repository.StoryViewers(ctx, tx, walkerID, ownID, 0, 10)
		if err != nil || len(viewers) != 3 {
			t.Fatalf("viewers: %v %v", viewers, err)
		}
		got := map[string]string{}
		for _, v := range viewers {
			react := ""
			if v.Reaction != nil {
				react = *v.Reaction
			}
			got[v.Account.Username] = react + map[bool]string{true: "+reply", false: ""}[v.Replied]
		}
		if got["temi.adeyemi"] != "love+reply" || got["chinedu.ok"] != "fire" || got["ibi.briggs"] != "" {
			t.Fatalf("viewers: %v", got)
		}
		return nil
	})
	// Stories stay live on a rerun (ages are refreshed) and videos carry their poster.
	if n := count(t, db, `SELECT count(*) FROM story_item WHERE expires_at <= now()`); n != 0 {
		t.Fatalf("%d seeded stories are already expired", n)
	}
	if n := count(t, db, `SELECT count(*) FROM story_item WHERE kind = 'video' AND poster_object_key IS NOT NULL AND duration_ms BETWEEN 1 AND 15000`); n != 5 {
		t.Fatalf("video stories: %d", n)
	}
	if n := count(t, db, `SELECT count(*) FROM story_item WHERE look_post_id IS NOT NULL`); n != 3 {
		t.Fatalf("stories tagging a look: %d", n)
	}
	// Reels: ready, prices in their own currencies, the ladder in the store.
	for _, tc := range []struct {
		key, currency string
		price         int64
	}{{"reel-adaora-runway", "NGN", 245000000}, {"reel-jiwoo-fitting", "KRW", 198000}, {"reel-awa-boubou", "XOF", 185000}} {
		id := reelPostID(tc.key)
		var currency, state, kind string
		var price int64
		var views int
		if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
			return tx.QueryRow(ctx, `SELECT currency, base_price_cents, playback_state, kind, view_count FROM post WHERE id = $1`, id).Scan(&currency, &price, &state, &kind, &views)
		}); err != nil {
			t.Fatal(err)
		}
		if currency != tc.currency || price != tc.price || state != "ready" || kind != "reel" || views == 0 {
			t.Fatalf("%s: %s %d %s %s %d", tc.key, currency, price, state, kind, views)
		}
		for _, f := range []string{"master.m3u8", "v0.m3u8", "poster.jpg", "seg00.ts"} {
			if _, ok := store.objects["apparule/test/media/video/"+id+"/"+f]; !ok {
				t.Fatalf("%s: %s not stored", tc.key, f)
			}
		}
		if _, ok := store.objects["apparule/test/media/video/"+id+"/source.mp4"]; ok {
			t.Fatalf("%s: the source is not kept", tc.key)
		}
	}
	// Following carries the Jiwoo Reel for a walker who follows its reposters.
	read(t, db, walkerID, func(ctx context.Context, tx pgx.Tx) error {
		ids, err := repository.FollowingReelIDs(ctx, tx, walkerID, 20)
		if err != nil {
			return err
		}
		by, err := repository.RepostedBy(ctx, tx, walkerID, ids)
		if err != nil {
			return err
		}
		if len(ids) != 6 || by[reelPostID("reel-jiwoo-fitting")].Others != 1 {
			t.Fatalf("Following %v, reposted_by %v", ids, by)
		}
		return nil
	})
}

// A seed that ran before the clips existed has photo stories; the next run with clips turns them into video stories.
func TestRerunWithClipsTurnsPhotoStoriesIntoVideo(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	spec, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	images := writeImages(t, spec)
	withWornPhotos(t, spec, images)
	o := options(images, false)
	store := newStore()
	if _, err := Run(ctx, db, store, o); err != nil {
		t.Fatal(err)
	}
	if n := count(t, db, `SELECT count(*) FROM story_item WHERE kind = 'video'`); n != 0 {
		t.Fatalf("%d video stories before any clip", n)
	}
	o.ReelsDir = reelsDir(t, "reel-adaora-runway", "reel-kwabena-turn", "reel-ifeoma-gown", "reel-salimata-catwalk", "reel-noor-velvet")
	if _, err := Run(ctx, db, store, o); err != nil {
		t.Fatal(err)
	}
	if n := count(t, db, `SELECT count(*) FROM story_item WHERE kind = 'video' AND poster_object_key IS NOT NULL AND object_key LIKE '%.mp4' AND width = 720 AND height = 1280`); n != 5 {
		t.Fatalf("video stories after clips: %d", n)
	}
}

func TestRunWithoutClipsLeavesOutReelsAndVideoStories(t *testing.T) {
	db := testDB(t)
	spec, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	res, err := Run(context.Background(), db, newStore(), options(writeImages(t, spec), false))
	if err != nil {
		t.Fatal(err)
	}
	if res.Social.Reels != 0 || res.Social.StoryVideos != 0 || res.Social.Stories != 14 {
		t.Fatalf("%+v", res.Social)
	}
	if n := count(t, db, `SELECT count(*) FROM post WHERE kind <> 'image'`); n != 0 {
		t.Fatalf("%d Reels without clips", n)
	}
}

func first2(t *testing.T, db *repository.DB, sql string, args ...any) string {
	t.Helper()
	var s string
	if err := db.AsSystem(context.Background(), func(tx pgx.Tx) error { return tx.QueryRow(context.Background(), sql, args...).Scan(&s) }); err != nil {
		t.Fatal(err)
	}
	return s
}

// read runs fn as the account, with row-level security on.
func read(t *testing.T, db *repository.DB, accountID string, fn func(ctx context.Context, tx pgx.Tx) error) {
	t.Helper()
	ctx := context.Background()
	if err := db.AsAccount(ctx, accountID, func(tx pgx.Tx) error { return fn(ctx, tx) }); err != nil {
		t.Fatal(err)
	}
}
