package localseed

import (
	_ "embed" // reel_sources.json, for each clip's origin
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

// SocialCounts are the stories and Reels the seed holds (rulings C38, C47).
type SocialCounts struct {
	Stories      int `json:"stories"`
	StoryVideos  int `json:"story_videos"`
	StoryViews   int `json:"story_views"`
	StoryReplies int `json:"story_replies"`
	Reels        int `json:"reels"`
	ReelLikes    int `json:"reel_likes"`
	ReelComments int `json:"reel_comments"`
	Reposts      int `json:"reposts"`
}

// storyPlan is who posts how many stories. Every author is one of the six
// designers each walker follows, so the tray shows six rings: four unseen,
// two seen. A video story carries one of the Reel clips, at most 15 s long.
var storyPlan = []struct {
	author string
	items  int
	seen   bool
	// clip is the Reel key whose video the first item carries, "" for photos only.
	clip string
	// look is the number of the item that tags the author's first look.
	look int
}{
	{"maisonadaora", 3, false, "reel-adaora-runway", 2},
	{"kente.kwabena", 2, false, "reel-kwabena-turn", 0},
	{"wanjiru.tailoring", 3, false, "", 1},
	{"atelier.ifeoma", 2, true, "reel-ifeoma-gown", 0},
	{"salimata.paris", 2, false, "reel-salimata-catwalk", 2},
	{"noor.dubai", 2, true, "reel-noor-velvet", 0},
}

var storyTexts = map[string]string{
	"maisonadaora#0":      "Fitting day",
	"wanjiru.tailoring#1": "New in",
	"salimata.paris#1":    "Atelier, 9am",
}

// walkerViewers saw the walker's own stories: one reacted, one replied.
var walkerStoryViewers = []struct {
	username string
	reaction string
	reply    string
}{
	{"temi.adeyemi", "love", "Where do I order this colour?"},
	{"chinedu.ok", "fire", ""},
	{"ibi.briggs", "", ""},
}

type clip struct {
	dir        string
	files      []string
	width, hgt int
	durationMS int
}

//go:embed reel_sources.json
var reelSources []byte

// sandboxClip is true for a clip the owner generated (origin "generated" in
// reel_sources.json): the only footage with no third-party people in it, so the
// only footage the sandbox may hold. Stock clips stay on the local stack.
func sandboxClip(key string) bool {
	var m struct {
		Clips []struct {
			Key    string `json:"key"`
			Origin string `json:"origin"`
		} `json:"clips"`
	}
	if json.Unmarshal(reelSources, &m) != nil {
		return false
	}
	for _, c := range m.Clips {
		if c.Key == key {
			return c.Origin == "generated"
		}
	}
	return false
}

// storyClip is a Reel clip a story can carry: a story video is at most 15 s.
// The sandbox holds no video story.
func (r *run) storyClip(key string) (*clip, bool) {
	if key == "" || r.o.Sandbox {
		return nil, false
	}
	c, ok := r.loadClip(key)
	if !ok || c.durationMS > 15000 {
		return nil, false
	}
	return c, true
}

// loadClip reads a Reel's folder as `make seed-reels` leaves it; absent, or
// a stock clip on the sandbox, means the Reel or video story is left out.
func (r *run) loadClip(key string) (*clip, bool) {
	if r.o.ReelsDir == "" || (r.o.Sandbox && !sandboxClip(key)) {
		return nil, false
	}
	dir := filepath.Join(r.o.ReelsDir, key)
	entries, err := os.ReadDir(dir)
	if err != nil {
		return nil, false
	}
	c := &clip{dir: dir, width: 720, hgt: 1280, durationMS: 5000}
	if raw, err := os.ReadFile(filepath.Join(dir, "info.json")); err == nil {
		var info struct {
			Width      int `json:"width"`
			Height     int `json:"height"`
			DurationMS int `json:"duration_ms"`
		}
		if json.Unmarshal(raw, &info) == nil && info.Width > 0 && info.Height > 0 && info.DurationMS > 0 {
			c.width, c.hgt, c.durationMS = info.Width, info.Height, info.DurationMS
		}
	}
	have := map[string]bool{}
	for _, e := range entries {
		if !e.IsDir() {
			c.files = append(c.files, e.Name())
			have[e.Name()] = true
		}
	}
	for _, need := range []string{"master.m3u8", "v0.m3u8", "poster.jpg", "source.mp4"} {
		if !have[need] {
			return nil, false
		}
	}
	return c, true
}

func contentType(name string) string {
	switch filepath.Ext(name) {
	case ".m3u8":
		return "application/vnd.apple.mpegurl"
	case ".ts":
		return "video/mp2t"
	case ".jpg":
		return "image/jpeg"
	case ".mp4":
		return "video/mp4"
	}
	return "application/octet-stream"
}

func storyID(author string, i int) string { return seedID("story", author, fmt.Sprint(i)) }

func reelPostID(key string) string { return seedID("reel", key) }

// putSocialObjects stores the story photographs and videos, the Reel ladders
// and their posters, before the database changes.
func (r *run) putSocialObjects(store storage.Store) error {
	put := func(key string, data []byte, ct string) error {
		if err := store.Put(r.ctx, key, data, ct); err != nil {
			return fmt.Errorf("store %s: %w", key, err)
		}
		return nil
	}
	for _, plan := range storyPlan {
		for i, post := range r.designerPosts(plan.author, plan.items) {
			id := storyID(plan.author, i)
			if c, ok := r.storyClip(plan.clip); ok && i == 0 {
				for name, key := range map[string]string{"source.mp4": "%s/media/stories/%s.mp4", "poster.jpg": "%s/media/stories/%s-poster.jpg"} {
					data, err := os.ReadFile(filepath.Join(c.dir, name))
					if err != nil {
						return err
					}
					if err := put(fmt.Sprintf(key, r.prefix, id), data, contentType(name)); err != nil {
						return err
					}
				}
				continue
			}
			if err := put(fmt.Sprintf("%s/media/stories/%s.jpg", r.prefix, id), r.photos[postFile(post.spec.Key)].data, "image/jpeg"); err != nil {
				return err
			}
		}
	}
	for i, ph := range r.walkerStoryPhotos() {
		if err := put(fmt.Sprintf("%s/media/stories/%s.jpg", r.prefix, storyID(walker.Username, i)), ph.data, "image/jpeg"); err != nil {
			return err
		}
	}
	for _, reel := range r.spec.Reels {
		c, ok := r.loadClip(reel.Key)
		if !ok {
			continue
		}
		for _, name := range c.files {
			if name == "source.mp4" || name == "info.json" {
				continue // the media service deletes the source a day after a Reel is ready
			}
			data, err := os.ReadFile(filepath.Join(c.dir, name))
			if err != nil {
				return err
			}
			if err := put(fmt.Sprintf("%s/media/video/%s/%s", r.prefix, reelPostID(reel.Key), name), data, contentType(name)); err != nil {
				return err
			}
		}
	}
	return nil
}

// designerPosts are the first n seeded posts of a designer, in spec order.
func (r *run) designerPosts(username string, n int) []*postState {
	var out []*postState
	for i := range r.spec.Posts {
		p := &r.spec.Posts[i]
		if p.Designer != nil && *p.Designer == username && r.posts[p.Key] != nil {
			out = append(out, r.posts[p.Key])
			if len(out) == n {
				break
			}
		}
	}
	return out
}

// walkerStoryPhotos are two photographs the walker's own stories use: the
// worn-it posts of shoppers, which have photographs but no designer and so
// are not seeded as posts. It reads them from ImagesDir when they are there.
func (r *run) walkerStoryPhotos() []photo {
	if r.walkerPhotos != nil {
		return r.walkerPhotos
	}
	r.walkerPhotos = []photo{}
	for i := range r.spec.Posts {
		p := &r.spec.Posts[i]
		if p.Designer != nil || len(r.walkerPhotos) == 2 {
			continue
		}
		if ph, ok, err := r.readPhoto(postFile(p.Key)); err == nil && ok {
			r.walkerPhotos = append(r.walkerPhotos, ph)
		}
	}
	return r.walkerPhotos
}

// social writes the stories and Reels. Ids come from names and the ages are
// refreshed, so a second run changes no row count and keeps every story live.
func (r *run) social(tx pgx.Tx) error {
	if err := r.stories(tx); err != nil {
		return fmt.Errorf("stories: %w", err)
	}
	if err := r.reels(tx); err != nil {
		return fmt.Errorf("reels: %w", err)
	}
	return nil
}

func (r *run) stories(tx pgx.Tx) error {
	c := &r.res.Social
	walkerID := r.account[walker.Username]
	// Every item posted over the last 20 hours: older ones come first.
	step := func(i, n int) float64 { return 20 - float64(i)*(18/float64(max(n, 1))) }
	n := 0
	for _, plan := range storyPlan {
		author := r.account[plan.author]
		posts := r.designerPosts(plan.author, plan.items)
		for i, post := range posts {
			n++
			id := storyID(plan.author, i)
			kind, key, poster, w, h, dur := "photo", fmt.Sprintf("%s/media/stories/%s.jpg", r.prefix, id), (*string)(nil), 0, 0, (*int)(nil)
			ph := r.photos[postFile(post.spec.Key)]
			w, h = ph.width, ph.height
			if cl, ok := r.storyClip(plan.clip); ok && i == 0 {
				ms := cl.durationMS
				p := fmt.Sprintf("%s/media/stories/%s-poster.jpg", r.prefix, id)
				kind, key, poster, w, h, dur = "video", fmt.Sprintf("%s/media/stories/%s.mp4", r.prefix, id), &p, cl.width, cl.hgt, &ms
			}
			var text, look *string
			if t, ok := storyTexts[fmt.Sprintf("%s#%d", plan.author, i)]; ok {
				text = &t
			}
			if plan.look == i+1 {
				l := post.id
				look = &l
			}
			created, err := r.putStory(tx, id, author, kind, key, poster, w, h, dur, text, look, step(i, plan.items)+float64(n%3)*0.4)
			if err != nil {
				return err
			}
			if created {
				c.Stories++
				if kind == "video" {
					c.StoryVideos++
				}
			}
			if plan.seen {
				if err := r.seeStory(tx, id, walkerID); err != nil {
					return err
				}
			}
		}
	}
	// The walker's own story: two photographs, three viewers, one who replied.
	for i, ph := range r.walkerStoryPhotos() {
		id := storyID(walker.Username, i)
		created, err := r.putStory(tx, id, walkerID, "photo", fmt.Sprintf("%s/media/stories/%s.jpg", r.prefix, id), nil, ph.width, ph.height, nil, nil, nil, 3+float64(i))
		if err != nil {
			return err
		}
		if created {
			c.Stories++
		}
		for _, v := range walkerStoryViewers {
			if err := r.seeStory(tx, id, r.account[v.username]); err != nil {
				return err
			}
			if i != 0 || (v.reaction == "" && v.reply == "") {
				continue
			}
			if err := r.storyReply(tx, id, r.account[v.username], walkerID, v.reaction, v.reply); err != nil {
				return err
			}
		}
	}
	return nil
}

func (r *run) storyIDs() []string {
	var out []string
	for _, plan := range storyPlan {
		for i := 0; i < plan.items; i++ {
			out = append(out, storyID(plan.author, i))
		}
	}
	for i := range r.walkerStoryPhotos() {
		out = append(out, storyID(walker.Username, i))
	}
	return out
}

// putStory writes one story and sets its age; it reports whether it was new.
func (r *run) putStory(tx pgx.Tx, id, author, kind, key string, poster *string, w, h int, dur *int, text, look *string, ageHours float64) (bool, error) {
	var exists bool
	if err := tx.QueryRow(r.ctx, `SELECT EXISTS (SELECT 1 FROM story_item WHERE id = $1)`, id).Scan(&exists); err != nil {
		return false, err
	}
	if !exists {
		if err := repository.InsertStory(r.ctx, tx, repository.NewStory{ID: id, AuthorID: author, Key: key, PosterKey: poster, Kind: kind,
			Width: w, Height: h, DurationMS: dur, Audience: "followers", Text: text, LookID: look}); err != nil {
			return false, err
		}
	}
	_, err := tx.Exec(r.ctx, `UPDATE story_item SET created_at = $2::timestamptz, expires_at = $2::timestamptz + interval '24 hours', deleted_at = NULL,
			text_overlay = $3, look_post_id = $4, kind = $5, object_key = $6, poster_object_key = $7, width = $8, height = $9, duration_ms = $10
			WHERE id = $1`, id, r.ago(ageHours), text, look, kind, key, poster, w, h, dur)
	return !exists, err
}

func (r *run) seeStory(tx pgx.Tx, id, viewer string) error {
	tag, err := tx.Exec(r.ctx, `INSERT INTO story_view (story_id, viewer_id) VALUES ($1, $2) ON CONFLICT DO NOTHING`, id, viewer)
	if err != nil || tag.RowsAffected() == 0 {
		return err
	}
	r.res.Social.StoryViews++
	_, err = tx.Exec(r.ctx, `UPDATE story_item SET view_count = view_count + 1 WHERE id = $1`, id)
	return err
}

// storyReply writes a viewer's reaction and reply to the author as story_reply
// messages in their direct conversation (the author does not follow a
// shopper, so it sits in the Requests folder).
func (r *run) storyReply(tx pgx.Tx, storyID, from, to, reaction, reply string) error {
	conv, err := repository.FindDirectConversation(r.ctx, tx, from, to)
	if err != nil {
		return err
	}
	var convID string
	if conv != nil {
		convID = conv.ID
	} else if convID, err = repository.CreateDirectConversation(r.ctx, tx, from, to, true); err != nil {
		return err
	}
	var have bool
	if err := tx.QueryRow(r.ctx, `SELECT EXISTS (SELECT 1 FROM message WHERE conversation_id = $1 AND sender_id = $2 AND kind = 'story_reply'
		AND shared_ref->>'id' = $3)`, convID, from, storyID).Scan(&have); err != nil || have {
		return err
	}
	var body, react *string
	if reply != "" {
		body = &reply
	}
	if reaction != "" {
		react = &reaction
	}
	if _, err := repository.InsertStoryReply(r.ctx, tx, convID, from, storyID, body, react); err != nil {
		return err
	}
	r.res.Social.StoryReplies++
	return nil
}

func (r *run) reels(tx pgx.Tx) error {
	c := &r.res.Social
	for i := range r.spec.Reels {
		spec := &r.spec.Reels[i]
		cl, ok := r.loadClip(spec.Key)
		if !ok {
			r.o.Logf("no clip for %s: the Reel is left out (make seed-reels)", spec.Key)
			continue
		}
		look := r.posts[spec.Look]
		if look == nil {
			continue
		}
		id := reelPostID(spec.Key)
		var exists bool
		if err := tx.QueryRow(r.ctx, `SELECT EXISTS (SELECT 1 FROM post WHERE id = $1)`, id).Scan(&exists); err != nil {
			return err
		}
		prefix := fmt.Sprintf("%s/media/video/%s/", r.prefix, id)
		if !exists {
			poster := prefix + "poster.jpg"
			jobID := seedID("reel-job", spec.Key)
			if err := repository.InsertReel(r.ctx, tx, repository.NewReel{ID: id, DesignerID: r.design[spec.Designer], Caption: spec.Caption,
				StyleTags: styleTags(spec), TurnaroundDays: *look.spec.TurnaroundDays, DurationMS: cl.durationMS, Width: cl.width, Height: cl.hgt,
				AltText: spec.Kind + " by " + spec.Designer, SourceKey: prefix + "source.mp4", PosterKey: &poster, JobID: jobID,
				JobRequestID: jobID, OwnerID: r.account[spec.Designer], Currency: *look.spec.Currency, BasePriceCents: look.spec.PriceMinor}); err != nil {
				return err
			}
			job, err := repository.LockTranscodeJob(r.ctx, tx, jobID)
			if err != nil {
				return err
			}
			if err := repository.FinishTranscode(r.ctx, tx, job, true, nil, &prefix, &poster, &cl.durationMS, nil); err != nil {
				return err
			}
			if _, err := tx.Exec(r.ctx, `UPDATE media_job SET source_deleted_at = now() WHERE id = $1`, jobID); err != nil {
				return err
			}
			c.Reels++
		}
		if _, err := tx.Exec(r.ctx, `UPDATE post SET created_at = $2, view_count = $3, caption = $4, base_price_cents = $5, currency = $6
			WHERE id = $1`, id, r.ago(spec.AgeHours), spec.Views, spec.Caption, look.spec.PriceMinor, *look.spec.Currency); err != nil {
			return err
		}
		for _, u := range spec.Likers {
			on, err := repository.SetLike(r.ctx, tx, id, r.account[u], true)
			if err != nil {
				return err
			}
			if on {
				c.ReelLikes++
			}
		}
		for _, cm := range spec.Comments {
			if err := r.reelComment(tx, id, cm); err != nil {
				return err
			}
		}
		for _, u := range spec.RepostedBy {
			var inserted bool
			if err := tx.QueryRow(r.ctx, `INSERT INTO repost (post_id, account_id, created_at) VALUES ($1, $2, $3)
				ON CONFLICT (post_id, account_id) DO UPDATE SET created_at = EXCLUDED.created_at RETURNING xmax = 0`,
				id, r.account[u], r.ago(spec.AgeHours/2)).Scan(&inserted); err != nil {
				return err
			}
			if inserted {
				c.Reposts++
			}
		}
		if _, err := tx.Exec(r.ctx, `UPDATE post SET repost_count = (SELECT count(*) FROM repost WHERE post_id = $1) WHERE id = $1`, id); err != nil {
			return err
		}
	}
	return nil
}

// styleTags are a Reel's look tags: its own, else its kind.
func styleTags(v *SpecReel) []string {
	if len(v.Tags) > 0 {
		return v.Tags
	}
	return []string{v.Kind}
}

func (r *run) reelComment(tx pgx.Tx, postID string, c SpecComment) error {
	var id string
	author := r.account[c.Author]
	err := tx.QueryRow(r.ctx, `SELECT id FROM comment WHERE post_id = $1 AND author_id = $2 AND body = $3`, postID, author, c.Body).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		cm, err := repository.InsertComment(r.ctx, tx, postID, author, c.Body, nil)
		if err != nil {
			return err
		}
		id = cm.ID
		r.res.Social.ReelComments++
	} else if err != nil {
		return err
	}
	_, err = tx.Exec(r.ctx, `UPDATE comment SET created_at = $2 WHERE id = $1`, id, r.ago(c.AgeHours))
	return err
}

// socialTotals counts what the seed holds after a run.
func (r *run) socialTotals(tx pgx.Tx) error {
	t := &r.res.SocialTotals
	reels := make([]string, len(r.spec.Reels))
	for i, v := range r.spec.Reels {
		reels[i] = reelPostID(v.Key)
	}
	ids := r.storyIDs()
	for _, step := range []struct {
		dst  *int
		sql  string
		args []any
	}{
		{&t.Stories, `SELECT count(*) FROM story_item WHERE id::text = ANY($1)`, []any{ids}},
		{&t.StoryVideos, `SELECT count(*) FROM story_item WHERE id::text = ANY($1) AND kind = 'video'`, []any{ids}},
		{&t.StoryViews, `SELECT count(*) FROM story_view WHERE story_id::text = ANY($1)`, []any{ids}},
		{&t.StoryReplies, `SELECT count(*) FROM message WHERE kind = 'story_reply' AND shared_ref->>'id' = ANY($1)`, []any{ids}},
		{&t.Reels, `SELECT count(*) FROM post WHERE id::text = ANY($1)`, []any{reels}},
		{&t.ReelLikes, `SELECT count(*) FROM post_like WHERE post_id::text = ANY($1)`, []any{reels}},
		{&t.ReelComments, `SELECT count(*) FROM comment WHERE post_id::text = ANY($1)`, []any{reels}},
		{&t.Reposts, `SELECT count(*) FROM repost WHERE post_id::text = ANY($1)`, []any{reels}},
	} {
		if err := tx.QueryRow(r.ctx, step.sql, step.args...).Scan(step.dst); err != nil {
			return err
		}
	}
	return nil
}
