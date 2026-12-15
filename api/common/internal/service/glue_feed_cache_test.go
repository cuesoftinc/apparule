package service

import (
	"encoding/json"
	"reflect"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// The feed cache keeps the organic page as JSON: what comes back must be what went in, or a cached page would differ
// from a fresh one.
func TestFeedPageSurvivesTheCache(t *testing.T) {
	next := "cursor"
	dur := 12000
	in := feedPage{Offset: 20, Next: &next, Items: []model.FeedItem{{
		Post: model.Post{ID: "p1", Caption: "ankara", CreatedAt: time.Date(2026, 12, 15, 9, 0, 0, 0, time.UTC).UTC(),
			Media: []model.PostMedia{{ID: "m1", PostID: "p1", URL: "https://signed/x", Width: 800, Height: 1000,
				Variants: []model.MediaVariant{{URL: "https://signed/x-400", Width: 400}}}}, LikeCount: 3, Liked: true},
		Kind: "reel", DurationMS: &dur, ViewCount: 9, RepostCount: 2, Reposted: true,
		Playback:   &model.Playback{ManifestURL: "https://signed/m3u8", PosterURL: "https://signed/poster"},
		RepostedBy: &model.RepostedBy{},
	}}}
	raw, err := json.Marshal(in)
	if err != nil {
		t.Fatal(err)
	}
	var out feedPage
	if err := json.Unmarshal(raw, &out); err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(in, out) {
		t.Fatalf("round trip changed the page:\n in  %+v\n out %+v", in, out)
	}
}
