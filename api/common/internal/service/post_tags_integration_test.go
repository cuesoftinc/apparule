package service_test

import (
	"context"
	"encoding/json"
	"errors"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/sweep"
	"github.com/cuesoftinc/apparule/api/common/internal/tagging"
)

// jpegBytes is enough of a JPEG for the tagger to send it.
var jpegBytes = append([]byte{0xff, 0xd8, 0xff, 0xe0}, make([]byte, 32)...)

type fakeTagModel struct {
	reply string
	err   error
	calls int
}

func (f *fakeTagModel) Read(_ context.Context, _ string, pics []tagging.Picture) (string, error) {
	f.calls++
	if len(pics) == 0 {
		return "", errors.New("no pictures")
	}
	return f.reply, f.err
}

func (e *env) withTagger(m tagging.Model) {
	e.s.Tagger = &tagging.Tagger{Model: m}
}

// tagDesigner is a signed-in, adult designer.
func tagDesigner(t *testing.T, e *env) *service.Principal {
	t.Helper()
	designer := e.signIn(t, "uid-tagger", "tagger@example.com")
	if _, err := enableAdultDesigner(e.s, context.Background(), designer, "Tagger", ""); err != nil {
		t.Fatal(err)
	}
	everyoneAnswered18(t, e)
	return e.refresh(t, designer)
}

// uploadPostPicture uploads one post picture and returns its media id.
func uploadPostPicture(t *testing.T, e *env, p *service.Principal, name string) string {
	t.Helper()
	batch, err := e.s.StartPostMedia(context.Background(), p, 1)
	if err != nil {
		t.Fatal(err)
	}
	key := "apparule/test/tmp/post_media/" + name + "/1/0.jpg"
	e.store.objects[key] = jpegBytes
	e.deliver(t, kafka.EventMediaUploaded, map[string]any{"ticket_id": claimsOf(t, batch.Upload.Ticket).JTI, "account_id": p.AccountID,
		"target": map[string]string{"kind": "post_media", "id": batch.ID}, "images": []any{image(key)}}, e.s.OnMediaUploaded)
	got, err := e.s.MediaBatch(context.Background(), p, batch.ID)
	if err != nil || len(got.Items) != 1 {
		t.Fatalf("batch: %v %+v", err, got)
	}
	return got.Items[0].ID
}

func publishWith(t *testing.T, e *env, p *service.Principal, caption string, tags []string) string {
	t.Helper()
	id := uploadPostPicture(t, e, p, strings.ReplaceAll(caption, " ", "-"))
	post, err := e.s.CreatePost(context.Background(), p, service.PostInput{Caption: caption, StyleTags: tags, Media: []struct {
		MediaID string `json:"media_id"`
		URL     string `json:"url"`
		AltText string `json:"alt_text"`
	}{{MediaID: id}}})
	if err != nil {
		t.Fatal(err)
	}
	return post.ID
}

func tagsOf(t *testing.T, e *env, postID string) []string {
	t.Helper()
	return scalar[[]string](t, e, `SELECT style_tags FROM post WHERE id = $1`, postID)
}

func TestExploreCategoryFiltersInSQL(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	viewer := e.signIn(t, "uid-viewer", "viewer@example.com")
	designer := tagDesigner(t, e)

	type post struct {
		caption string
		tags    []string
	}
	// Older posts first: Men's are the oldest, so a page cut before the filter would lose them.
	posts := []post{
		{"men-1", []string{"men", "suit"}},
		{"men-2", []string{"men", "agbada", "bridal"}},
		{"men-legacy", []string{"menswear"}},
		{"unisex-1", []string{"unisex", "top"}},
		{"ankara-women", []string{"women", "ankara"}},
		{"aso-men", []string{"men", "aso-oke"}},
		{"aso-legacy", []string{"asooke"}},
		{"lagos-legacy", []string{"lagos"}},
		{"women-legacy-dress", []string{"dress"}},
		{"untagged", nil},
	}
	for i := 0; i < 12; i++ {
		posts = append(posts, post{"women-" + string(rune('a'+i)), []string{"women", "dress"}})
	}
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		for _, p := range posts {
			if _, err := repository.InsertPost(ctx, tx, repository.NewPost{DesignerID: *designer.DesignerID, Caption: p.caption, StyleTags: p.tags, TurnaroundDays: 7}, nil); err != nil {
				return err
			}
		}
		return nil
	})
	captions := func(category string, limit int) []string {
		t.Helper()
		page, err := e.s.Explore(ctx, viewer, repository.ExploreFilter{Category: category}, "", limit)
		if err != nil {
			t.Fatal(err)
		}
		var out []string
		for _, p := range page.Items {
			out = append(out, p.Caption)
		}
		slices.Sort(out)
		return out
	}

	if got, want := captions("men", 50), []string{"aso-men", "men-1", "men-2", "men-legacy", "unisex-1"}; !reflect.DeepEqual(got, want) {
		t.Errorf("men: got %v, want %v (never a women post)", got, want)
	}
	for _, c := range captions("women", 50) {
		if strings.HasPrefix(c, "men") || c == "aso-men" || c == "men-legacy" {
			t.Errorf("women shows %q", c)
		}
	}
	women := captions("women", 50)
	for _, want := range []string{"women-a", "ankara-women", "unisex-1", "women-legacy-dress"} {
		if !slices.Contains(women, want) {
			t.Errorf("women misses %q: %v", want, women)
		}
	}
	// A men's post tagged with the occasion "bridal" is not a legacy women's tag.
	if slices.Contains(women, "men-2") {
		t.Error("an audience tag is overruled by an older tag")
	}
	if got, want := captions("ankara", 50), []string{"ankara-women"}; !reflect.DeepEqual(got, want) {
		t.Errorf("ankara: got %v, want %v", got, want)
	}
	if got, want := captions("aso_oke", 50), []string{"aso-legacy", "aso-men"}; !reflect.DeepEqual(got, want) {
		t.Errorf("aso_oke: got %v, want %v", got, want)
	}
	if got, want := captions("lagos", 50), []string{"lagos-legacy"}; !reflect.DeepEqual(got, want) {
		t.Errorf("lagos: got %v, want %v", got, want)
	}
	if got := captions("", 50); len(got) != len(posts) {
		t.Errorf("All: got %d posts, want %d", len(got), len(posts))
	}
	// The page is full of the category: the newest 12 posts are women's, yet Men's first page holds 3 men's posts.
	if got := captions("men", 3); len(got) != 3 {
		t.Errorf("men, limit 3: got %v, want a full page of men's posts", got)
	}
}

func TestExploreCityChipMatchesDesignerCityOrTag(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	viewer := e.signIn(t, "uid-city-viewer", "cityviewer@example.com")
	lagos := e.signIn(t, "uid-lagos", "lagos@example.com")
	ibadan := e.signIn(t, "uid-ibadan", "ibadan@example.com")
	for p, name := range map[*service.Principal]string{lagos: "Lagos Atelier", ibadan: "Ibadan Atelier"} {
		if _, err := enableAdultDesigner(e.s, ctx, p, name, ""); err != nil {
			t.Fatal(err)
		}
	}
	everyoneAnswered18(t, e)
	lagos, ibadan = e.refresh(t, lagos), e.refresh(t, ibadan)
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		// Only these two name a place: the test designers are otherwise placed in Nigeria, which a city filter would read.
		if _, err := tx.Exec(ctx, `UPDATE account SET profile_location = NULL`); err != nil {
			return err
		}
		for id, city := range map[string]string{lagos.AccountID: "LAGOS", ibadan.AccountID: "Ibadan"} {
			if _, err := tx.Exec(ctx, `UPDATE account SET profile_location = jsonb_build_object('country', 'NG', 'state', 'x', 'city', $2::text) WHERE id = $1`, id, city); err != nil {
				return err
			}
		}
		for _, p := range []struct {
			designer, caption string
			tags              []string
		}{
			{*lagos.DesignerID, "lagos-untagged", nil},
			{*lagos.DesignerID, "lagos-women", []string{"women", "dress"}},
			{*ibadan.DesignerID, "ibadan-untagged", nil},
			{*ibadan.DesignerID, "ibadan-tagged-lagos", []string{"lagos"}},
		} {
			if _, err := repository.InsertPost(ctx, tx, repository.NewPost{DesignerID: p.designer, Caption: p.caption, StyleTags: p.tags, TurnaroundDays: 7}, nil); err != nil {
				return err
			}
		}
		return nil
	})
	explore := func(category string) []string {
		t.Helper()
		page, err := e.s.Explore(ctx, viewer, repository.ExploreFilter{Category: category}, "", 50)
		if err != nil {
			t.Fatal(err)
		}
		var out []string
		for _, p := range page.Items {
			out = append(out, p.Caption)
		}
		slices.Sort(out)
		return out
	}
	// A Lagos designer's posts, tagged or not, and a post tagged lagos; never an Ibadan designer's other post.
	if got, want := explore("lagos"), []string{"ibadan-tagged-lagos", "lagos-untagged", "lagos-women"}; !reflect.DeepEqual(got, want) {
		t.Errorf("lagos: got %v, want %v", got, want)
	}
	if got, want := explore("women"), []string{"lagos-women"}; !reflect.DeepEqual(got, want) {
		t.Errorf("women is unchanged by a designer's city: got %v, want %v", got, want)
	}
	// A designer under 18 shows no city, so it puts none of her posts under a city chip.
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET age_band = '13_17' WHERE id = $1`, lagos.AccountID)
		return err
	})
	if got, want := explore("lagos"), []string{"ibadan-tagged-lagos"}; !reflect.DeepEqual(got, want) {
		t.Errorf("lagos, minor designer: got %v, want %v", got, want)
	}
}

func TestExploreCategoryUsesTheTagIndex(t *testing.T) {
	e := setup(t)
	var plan string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `SET LOCAL enable_seqscan = off`); err != nil {
			return err
		}
		rows, err := tx.Query(ctx, `EXPLAIN SELECT id FROM post p WHERE p.style_tags && ARRAY['men','unisex']::text[]`)
		if err != nil {
			return err
		}
		defer rows.Close()
		for rows.Next() {
			var line string
			if err := rows.Scan(&line); err != nil {
				return err
			}
			plan += line + "\n"
		}
		return rows.Err()
	})
	if !strings.Contains(plan, "post_style_tags_gin") {
		t.Fatalf("the category filter does not use the tag index:\n%s", plan)
	}
}

func TestParseCategory(t *testing.T) {
	for _, ok := range []string{"", "women", "men", "ankara", "aso_oke", "lagos", " men "} {
		if _, valid := service.ParseCategory(ok); !valid {
			t.Errorf("%q should be a category", ok)
		}
	}
	for _, bad := range []string{"unisex", "Men", "all", "kids", "men;drop"} {
		if _, valid := service.ParseCategory(bad); valid {
			t.Errorf("%q should not be a category", bad)
		}
	}
}

func TestPublishQueuesTaggingAndTheHandlerMergesIt(t *testing.T) {
	e := setup(t)
	designer := tagDesigner(t, e)
	model := &fakeTagModel{reply: `{"audience":"men","tags":["suit","wedding","lace"]}`}
	e.withTagger(model)

	id := publishWith(t, e, designer, "Groom suit", []string{"Lagos", "bespoke"})
	events := e.outbox(t, kafka.EventSocialPostTagRequested)
	if len(events) != 1 || events[0]["post_id"] != id || events[0]["caption"] != "Groom suit" {
		t.Fatalf("outbox: %v", events)
	}
	if model.calls != 0 {
		t.Fatal("publishing waited for the model")
	}
	if got := tagsOf(t, e, id); !reflect.DeepEqual(got, []string{"lagos", "bespoke"}) {
		t.Fatalf("tags before tagging: %v", got)
	}

	e.deliver(t, kafka.EventSocialPostTagRequested, events[0], e.s.OnPostTagRequested)
	if got, want := tagsOf(t, e, id), []string{"lagos", "bespoke", "men", "suit", "wedding", "lace"}; !reflect.DeepEqual(got, want) {
		t.Fatalf("tags: got %v, want the poster's first and the model's after: %v", got, want)
	}
	e.deliver(t, kafka.EventSocialPostTagRequested, events[0], e.s.OnPostTagRequested)
	if got := tagsOf(t, e, id); len(got) != 6 {
		t.Fatalf("a repeated message changed the tags: %v", got)
	}
}

func TestPublishWithACategoryOrNoModelQueuesNothing(t *testing.T) {
	e := setup(t)
	designer := tagDesigner(t, e)

	publishWith(t, e, designer, "No model", nil)
	if got := e.outbox(t, kafka.EventSocialPostTagRequested); len(got) != 0 {
		t.Fatalf("no model, yet tagging queued: %v", got)
	}

	e.withTagger(&fakeTagModel{reply: `{"audience":"women","tags":[]}`})
	id := publishWith(t, e, designer, "Already chosen", []string{"women", "gown"})
	if got := e.outbox(t, kafka.EventSocialPostTagRequested); len(got) != 0 {
		t.Fatalf("the app chose a category, yet tagging queued: %v", got)
	}
	if got := tagsOf(t, e, id); !reflect.DeepEqual(got, []string{"women", "gown"}) {
		t.Fatalf("tags: %v", got)
	}
}

func TestTaggingFailsClosedAndLeavesThePost(t *testing.T) {
	e := setup(t)
	designer := tagDesigner(t, e)
	model := &fakeTagModel{reply: `{"audience":"men","tags":["suit"]}`}
	e.withTagger(model)
	id := publishWith(t, e, designer, "Fails closed", []string{"lagos"})
	event := e.outbox(t, kafka.EventSocialPostTagRequested)[0]

	for name, m := range map[string]*fakeTagModel{
		"the model is down":  {err: errors.New("503")},
		"the answer is junk": {reply: "a dress"},
		"it cannot say":      {reply: `{"audience":"unknown","tags":[]}`},
		"only foreign words": {reply: `{"audience":"robots","tags":["spaceship"]}`},
	} {
		e.withTagger(m)
		raw, _ := jsonRaw(event)
		err := e.s.OnPostTagRequested(context.Background(), raw)
		if name == "the model is down" || name == "the answer is junk" {
			if err == nil {
				t.Errorf("%s: the consumer must be told to retry", name)
			}
		} else if err != nil {
			t.Errorf("%s: %v", name, err)
		}
		if got := tagsOf(t, e, id); !reflect.DeepEqual(got, []string{"lagos"}) {
			t.Errorf("%s: tags changed to %v", name, got)
		}
	}
	// A post whose pictures are gone is left alone and not retried.
	delete(e.store.objects, scalar[string](t, e, `SELECT object_key FROM post_media WHERE post_id = $1`, id))
	e.withTagger(model)
	raw, _ := jsonRaw(event)
	if err := e.s.OnPostTagRequested(context.Background(), raw); err != nil {
		t.Errorf("missing picture: %v", err)
	}
	if err := e.s.OnPostTagRequestedFailed(context.Background(), raw, errors.New("503")); err != nil {
		t.Errorf("recording a failure must not fail: %v", err)
	}
}

func TestTagSuggestions(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	designer := tagDesigner(t, e)
	other := e.signIn(t, "uid-other", "other@example.com")
	mine := uploadPostPicture(t, e, designer, "mine")
	in := func(ids ...string) service.TagSuggestionInput {
		var out service.TagSuggestionInput
		out.Caption = "mermaid gown"
		for _, id := range ids {
			out.Media = append(out.Media, struct {
				MediaID string `json:"media_id"`
			}{id})
		}
		return out
	}

	e.withTagger(&fakeTagModel{reply: `{"audience":"women","tags":["gown","wedding","bogus"]}`})
	got, err := e.s.TagSuggestions(ctx, designer, in(mine))
	if err != nil {
		t.Fatal(err)
	}
	if got.Audience == nil || *got.Audience != "women" || !reflect.DeepEqual(got.Tags, []string{"gown", "wedding"}) {
		t.Fatalf("suggestion: %+v", got)
	}
	if !reflect.DeepEqual(got.Vocabulary, tagging.Words) {
		t.Fatalf("vocabulary: %+v", got.Vocabulary)
	}

	if _, err := e.s.TagSuggestions(ctx, other, in(mine)); code(err) != "validation_failed" {
		t.Errorf("another account's picture: %v", err)
	}
	if _, err := e.s.TagSuggestions(ctx, designer, in()); code(err) != "validation_failed" {
		t.Errorf("no picture: %v", err)
	}
	if _, err := e.s.TagSuggestions(ctx, designer, in("00000000-0000-4000-8000-000000000000")); code(err) != "validation_failed" {
		t.Errorf("unknown picture: %v", err)
	}

	// A model that fails, or no model, is an answer with no tags and the vocabulary, never an error.
	for name, tagger := range map[string]*tagging.Tagger{
		"model down": {Model: &fakeTagModel{err: errors.New("429")}},
		"junk":       {Model: &fakeTagModel{reply: "no idea"}},
		"no model":   nil,
	} {
		e.s.Tagger = tagger
		got, err := e.s.TagSuggestions(ctx, designer, in(mine))
		if err != nil {
			t.Errorf("%s: %v", name, err)
			continue
		}
		if got.Audience != nil || len(got.Tags) != 0 || got.Tags == nil || len(got.Vocabulary.Audience) != 3 {
			t.Errorf("%s: %+v", name, got)
		}
	}
}

func TestPostTagsBackfillQueuesEachPostWithoutAnAudienceOnce(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	designer := tagDesigner(t, e)
	// Published before tagging existed, or while it was off: nothing queued.
	untagged := publishWith(t, e, designer, "Old look one", nil)
	untaggedTwo := publishWith(t, e, designer, "Old look two", nil)
	typed := publishWith(t, e, designer, "Typed look", []string{"lagos", "agbada"})
	e.withTagger(&fakeTagModel{reply: `{"audience":"men","tags":["agbada","traditional"]}`})
	chosen := publishWith(t, e, designer, "Chosen look", []string{"women", "gown"})
	e.s.Config.Tagging.BackfillWrite = false

	if err := e.s.PostTagsBackfill(ctx); err != nil {
		t.Fatal(err)
	}
	if got := e.outbox(t, kafka.EventSocialPostTagRequested); len(got) != 0 {
		t.Fatalf("a dry run queued %v", got)
	}

	e.s.Config.Tagging.BackfillWrite = true
	if err := e.s.PostTagsBackfill(ctx); err != nil {
		t.Fatal(err)
	}
	queued := e.outbox(t, kafka.EventSocialPostTagRequested)
	ids := []string{}
	for _, q := range queued {
		ids = append(ids, q["post_id"].(string))
		e.deliver(t, kafka.EventSocialPostTagRequested, q, e.s.OnPostTagRequested)
	}
	slices.Sort(ids)
	want := []string{untagged, untaggedTwo, typed}
	slices.Sort(want)
	if !reflect.DeepEqual(ids, want) {
		t.Fatalf("queued %v, want every post with no audience tag %v (never %s)", ids, want, chosen)
	}
	if got := tagsOf(t, e, untagged); !reflect.DeepEqual(got, []string{"men", "agbada", "traditional"}) {
		t.Fatalf("backfilled tags: %v", got)
	}
	if got := tagsOf(t, e, typed); !reflect.DeepEqual(got, []string{"lagos", "agbada", "men", "traditional"}) {
		t.Fatalf("a post with typed tags must keep them and gain the audience: %v", got)
	}
	if got := tagsOf(t, e, chosen); !reflect.DeepEqual(got, []string{"women", "gown"}) {
		t.Fatalf("a post with an audience was changed: %v", got)
	}
	viewer := e.signIn(t, "uid-backfill-viewer", "backfill-viewer@example.com")
	page, err := e.s.Explore(ctx, viewer, repository.ExploreFilter{Category: "men"}, "", 50)
	if err != nil {
		t.Fatal(err)
	}
	if len(page.Items) != 3 {
		t.Fatalf("Men after the backfill: %d posts, want the 3 it tagged", len(page.Items))
	}
	if err := e.s.PostTagsBackfill(ctx); err != nil {
		t.Fatal(err)
	}
	if got := e.outbox(t, kafka.EventSocialPostTagRequested); len(got) != 0 {
		t.Fatalf("a second run queued %v", got)
	}

	e.s.Tagger = nil
	if err := e.s.PostTagsBackfill(ctx); err == nil {
		t.Fatal("a write run with no model must say so")
	}
}

func TestPostTagsRequeueTriesAgainWhereTheModelCouldNotSay(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	designer := tagDesigner(t, e)
	e.withTagger(&fakeTagModel{reply: `{"audience":"unknown","tags":[]}`})
	id := publishWith(t, e, designer, "Unclear look", []string{"lagos"})
	for _, q := range e.outbox(t, kafka.EventSocialPostTagRequested) {
		e.deliver(t, kafka.EventSocialPostTagRequested, q, e.s.OnPostTagRequested)
	}
	e.s.Config.Tagging.BackfillWrite = true
	if err := e.s.PostTagsBackfill(ctx); err != nil {
		t.Fatal(err)
	}
	if got := e.outbox(t, kafka.EventSocialPostTagRequested); len(got) != 0 {
		t.Fatalf("write alone queued a post already tried: %v", got)
	}

	e.s.Config.Tagging.BackfillRequeue = true
	if err := e.s.PostTagsBackfill(ctx); err != nil {
		t.Fatal(err)
	}
	if got := e.outbox(t, kafka.EventSocialPostTagRequested); len(got) != 0 {
		t.Fatalf("requeue took a tagging that may still be in flight: %v", got)
	}
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE post SET tag_requested_at = now() - interval '2 hours' WHERE id = $1`, id)
		return err
	})
	e.withTagger(&fakeTagModel{reply: `{"audience":"women","tags":["dress"]}`})
	if err := e.s.PostTagsBackfill(ctx); err != nil {
		t.Fatal(err)
	}
	queued := e.outbox(t, kafka.EventSocialPostTagRequested)
	if len(queued) != 1 || queued[0]["post_id"] != id {
		t.Fatalf("requeue: %v", queued)
	}
	e.deliver(t, kafka.EventSocialPostTagRequested, queued[0], e.s.OnPostTagRequested)
	if got := tagsOf(t, e, id); !reflect.DeepEqual(got, []string{"lagos", "women", "dress"}) {
		t.Fatalf("tags: %v", got)
	}
}

func TestCapturesQueuesPostsWithoutAnAudience(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	designer := tagDesigner(t, e)
	id := publishWith(t, e, designer, "Published while tagging was off", []string{"menswear"})
	sw := &sweep.Sweeper{DB: e.db, Store: e.store, Services: e.s, Now: time.Now}

	e.withTagger(&fakeTagModel{reply: `{"audience":"men","tags":["suit"]}`})
	if err := sw.Captures(ctx); err != nil {
		t.Fatal(err)
	}
	if got := e.outbox(t, kafka.EventSocialPostTagRequested); len(got) != 0 {
		t.Fatalf("captures queued tagging without POST_TAGS_BACKFILL=write: %v", got)
	}
	e.s.Config.Tagging.BackfillWrite = true
	if err := sw.Captures(ctx); err != nil {
		t.Fatal(err)
	}
	if got := e.outbox(t, kafka.EventSocialPostTagRequested); len(got) != 1 || got[0]["post_id"] != id {
		t.Fatalf("captures: %v", got)
	}
}

func jsonRaw(v any) ([]byte, error) { return json.Marshal(v) }
