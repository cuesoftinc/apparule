package localseed

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"hash/fnv"
	"image"
	_ "image/jpeg" // photographs are JPEG
	"os"
	"path/filepath"
	"slices"
	"sort"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/currency"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
	"github.com/cuesoftinc/apparule/api/common/internal/tagging"
)

// namespace makes every seeded id the same on every run.
var namespace = uuid.MustParse("5eed10ca-1000-4000-8000-0000000a99a1")

func seedID(parts ...string) string {
	return uuid.NewSHA1(namespace, []byte(strings.Join(parts, ":"))).String()
}

// Counts are rows by kind. Run reports what it created and what the seed
// holds afterwards, so a second run reads zero created and the same totals.
type Counts struct {
	Accounts      int `json:"accounts"`
	Designers     int `json:"designers"`
	Posts         int `json:"posts"`
	PostImages    int `json:"post_images"`
	Comments      int `json:"comments"`
	Likes         int `json:"likes"`
	Saves         int `json:"saves"`
	Follows       int `json:"follows"`
	Orders        int `json:"orders"`
	Messages      int `json:"thread_messages"`
	Conversations int `json:"conversations"`
	ChatMessages  int `json:"chat_messages"`
	Notifications int `json:"notifications"`
	Sessions      int `json:"vault_sessions"`
	Measurements  int `json:"measurements"`
	// The safety and feed glue (social_glue.go).
	AgeBands int `json:"age_bands"`
	Blocks   int `json:"blocks"`
	Reposts  int `json:"reposts"`
	Tags     int `json:"tags"`
	Reports  int `json:"reports"`
}

type Options struct {
	// ImagesDir holds avatars/<username>.jpg and posts/<post key>.jpg.
	ImagesDir string
	// GarmentsDir is optional: <post key>.glb and <post key>.json of the posts that have a 3D garment (api/tryon seed).
	GarmentsDir string
	// ReelsDir holds <reel key>/{poster.jpg,master.m3u8,v0.m3u8,seg*.ts,source.mp4}
	// as `make seed-reels` leaves them; empty or missing leaves the Reels and video stories out.
	ReelsDir       string
	MediaBaseURL   string
	DetectAccounts bool
	// Sandbox loads for the CueLABS sandbox (ruling C76), where real people
	// sign in beside the seed: nothing is written for any account the seed did
	// not make (no walkers), no money or live stream is written, a Reel only
	// from an owner-generated clip (sandboxClip) and no video story, and an
	// avatar is a Firebase download URL. Run refuses it with DetectAccounts set.
	Sandbox bool
	// ReviewEmail is REVIEW_SIGNIN_EMAIL, normalized: when set, the load makes
	// the store review account (review.go).
	ReviewEmail string
	Now         func() time.Time
	Logf        func(format string, args ...any)
}

type Result struct {
	Created Counts
	Totals  Counts
	// Retired is what the earlier seed left and this run removed.
	Retired Retired
	// Ads is what the ads part of the seed wrote (ads.go).
	Ads AdsResult
	// Walkers are the usernames that were followed, ordered and notified.
	Walkers []string
	// PostsSkipped are the posts left out because their photograph is not in ImagesDir.
	PostsSkipped []string
	// Social is what stories and Reels this run created and what the seed holds afterwards.
	Social, SocialTotals SocialCounts
	// Live is what the live and event set holds afterwards (live_events.go).
	Live LiveCounts
	// Review is what the load wrote for the store review account; nil when off.
	Review *ReviewSeed
}

type photo struct {
	data          []byte
	width, height int
}

type run struct {
	ctx     context.Context
	o       Options
	now     time.Time
	prefix  string
	res     *Result
	spec    *Spec
	acc     map[string]*SpecAccount
	photos  map[string]photo      // by path under ImagesDir
	posts   map[string]*postState // the posts that have a photograph
	account map[string]string     // username -> account id
	design  map[string]string     // username -> designer profile id
	avatar  map[string]*string
	covers  map[string]*cover // by slot name (covers.go)
	// walkerPhotos are the photographs of the walker's own stories (social.go).
	walkerPhotos []photo
	// chatsAdult is set once the walkers' age bands are written.
	chatsAdult bool
	chatIDs    []string
}

type postState struct {
	spec  *SpecPost
	id    string
	file  string
	keys  []string
	thumb string
}

// Run seeds db and store. It is idempotent: ids are derived from names, rows
// are looked up before they are written, and the ages are refreshed. It first
// removes the earlier seed (retire.go).
func Run(ctx context.Context, db *repository.DB, store storage.Store, o Options) (*Result, error) {
	if o.Now == nil {
		o.Now = time.Now
	}
	if o.Logf == nil {
		o.Logf = func(string, ...any) {}
	}
	if o.Sandbox && o.DetectAccounts {
		return nil, errors.New("a sandbox load never detects accounts")
	}
	spec, err := Load()
	if err != nil {
		return nil, err
	}
	r := &run{ctx: ctx, o: o, now: o.Now(), prefix: store.Prefix(), res: &Result{}, spec: spec, acc: map[string]*SpecAccount{},
		posts: map[string]*postState{}, account: map[string]string{}, design: map[string]string{}, avatar: map[string]*string{}}
	for i := range spec.Accounts {
		r.acc[spec.Accounts[i].Username] = &spec.Accounts[i]
	}
	if err := r.loadPhotos(); err != nil {
		return nil, err
	}
	r.planPosts()
	r.planReviewLooks()
	if err := r.putObjects(store); err != nil {
		return nil, err
	}
	if err := r.putSocialObjects(store); err != nil {
		return nil, err
	}
	if err := r.putCoverObjects(store); err != nil {
		return nil, err
	}
	if err := r.putReviewObjects(store); err != nil {
		return nil, err
	}
	garments, err := r.loadGarments()
	if err != nil {
		return nil, err
	}
	if err := r.putGarmentObjects(store, garments); err != nil {
		return nil, err
	}
	var retiredKeys []string
	err = db.AsSystem(ctx, func(tx pgx.Tx) error {
		var err error
		if !o.Sandbox { // the earlier seed's names never existed on the sandbox
			if r.res.Retired, retiredKeys, err = r.retire(tx); err != nil {
				return err
			}
		}
		if err := r.cast(tx); err != nil {
			return err
		}
		if o.Sandbox {
			if err := r.requireInert(tx); err != nil {
				return err
			}
		}
		if err := r.glueAgeBands(tx); err != nil {
			return err
		}
		if err := r.content(tx); err != nil {
			return err
		}
		if err := r.garments(tx, garments); err != nil {
			return err
		}
		if err := r.graph(tx); err != nil {
			return err
		}
		if err := r.vaults(tx); err != nil {
			return err
		}
		if err := r.shopperOrders(tx); err != nil {
			return err
		}
		if !o.Sandbox { // an ad charge writes the append-only ledger, which cannot be removed again
			if err := r.ads(tx); err != nil {
				return err
			}
		}
		walkers, err := r.walkers(tx)
		if err != nil {
			return err
		}
		if err := r.glueWalkers(tx, walkers); err != nil {
			return err
		}
		for _, w := range walkers {
			if err := r.forWalker(tx, w); err != nil {
				return fmt.Errorf("walker %s: %w", w.username, err)
			}
			if err := r.chats(tx, w, walkers); err != nil {
				return fmt.Errorf("walker %s: %w", w.username, err)
			}
		}
		if err := r.review(tx); err != nil {
			return err
		}
		if err := r.designerNotes(tx); err != nil {
			return err
		}
		if err := r.social(tx); err != nil {
			return err
		}
		if err := r.liveEvents(tx); err != nil {
			return err
		}
		for _, w := range walkers {
			if err := r.walkerSocial(tx, w.id); err != nil {
				return fmt.Errorf("walker %s: %w", w.username, err)
			}
		}
		if err := r.liveTotals(tx); err != nil {
			return err
		}
		if err := r.socialTotals(tx); err != nil {
			return err
		}
		if err := r.socialGlue(tx); err != nil {
			return err
		}
		return r.totals(tx)
	})
	if err != nil {
		return nil, err
	}
	if err := deleteObjects(ctx, store, retiredKeys); err != nil {
		return nil, err
	}
	return r.res, nil
}

func (r *run) ago(hours float64) time.Time {
	return r.now.Add(-time.Duration(hours * float64(time.Hour)))
}

// ── Images ──────────────────────────────────────────────────────────────

func (r *run) readPhoto(rel string) (photo, bool, error) {
	data, err := os.ReadFile(filepath.Join(r.o.ImagesDir, rel))
	if errors.Is(err, os.ErrNotExist) {
		return photo{}, false, nil
	}
	if err != nil {
		return photo{}, false, fmt.Errorf("seed image: %w", err)
	}
	cfg, _, err := image.DecodeConfig(bytes.NewReader(data))
	if err != nil {
		return photo{}, false, fmt.Errorf("seed image %s: %w", rel, err)
	}
	return photo{data: data, width: cfg.Width, height: cfg.Height}, true, nil
}

func postFile(key string) string        { return "posts/" + key + ".jpg" }
func avatarFile(username string) string { return "avatars/" + username + ".jpg" }

// loadPhotos reads every photograph that is there. A post without one is left
// out (its likes, comments and orders with it); an account without one keeps
// its initials. No photograph at all means ImagesDir is wrong.
func (r *run) loadPhotos() error {
	r.photos = map[string]photo{}
	for i := range r.spec.Posts {
		p := &r.spec.Posts[i]
		if !p.Seedable() {
			continue
		}
		ph, ok, err := r.readPhoto(postFile(p.Key))
		if err != nil {
			return err
		}
		if !ok {
			r.res.PostsSkipped = append(r.res.PostsSkipped, p.Key)
			continue
		}
		r.photos[postFile(p.Key)] = ph
	}
	if len(r.photos) == 0 {
		return fmt.Errorf("no seed photographs under %s/posts: run make seed-images", r.o.ImagesDir)
	}
	for _, a := range r.spec.Accounts {
		ph, ok, err := r.readPhoto(avatarFile(a.Username))
		if err != nil {
			return err
		}
		if ok {
			r.photos[avatarFile(a.Username)] = ph
		} else {
			r.o.Logf("no avatar photograph for %s: it keeps its initials", a.Username)
		}
	}
	if ph, ok := r.photos[avatarFile(walker.FaceOf)]; ok {
		r.photos[avatarFile(walker.Username)] = ph
	}
	if len(r.res.PostsSkipped) > 0 {
		r.o.Logf("%d posts have no photograph and are skipped: %s", len(r.res.PostsSkipped), strings.Join(r.res.PostsSkipped, ", "))
	}
	return nil
}

func (r *run) planPosts() {
	for i := range r.spec.Posts {
		p := &r.spec.Posts[i]
		if _, ok := r.photos[postFile(p.Key)]; !ok || !p.Seedable() {
			continue
		}
		st := &postState{spec: p, id: seedID("post", p.Key), file: postFile(p.Key)}
		st.keys = []string{fmt.Sprintf("%s/media/%s/0.jpg", r.prefix, st.id)}
		st.thumb = st.keys[0]
		r.posts[p.Key] = st
	}
}

func (r *run) avatarKey(username string) string {
	return fmt.Sprintf("%s/media/seed/avatars/%s.jpg", r.prefix, username)
}

// putObjects stores each post's image under media/<post id>/0.jpg, where the
// API's own publish step puts them, and each avatar under media/seed/avatars.
// An account keeps the avatar's object key, which the API signs on read like
// every other picture, so the bucket stays private.
func (r *run) putObjects(store storage.Store) error {
	for _, st := range r.posts {
		if err := store.Put(r.ctx, st.keys[0], r.photos[st.file].data, "image/jpeg"); err != nil {
			return fmt.Errorf("store %s: %w", st.keys[0], err)
		}
	}
	names := []string{walker.Username}
	for _, a := range r.spec.Accounts {
		names = append(names, a.Username)
	}
	for _, username := range names {
		ph, ok := r.photos[avatarFile(username)]
		if !ok {
			continue
		}
		key := r.avatarKey(username)
		if err := store.Put(r.ctx, key, ph.data, "image/jpeg"); err != nil {
			return fmt.Errorf("store %s: %w", key, err)
		}
		r.avatar[username] = &key
	}
	note := "Synthetic test data seeded by `make seed-local` or `make seed-sandbox`. Photographs are generated, of fictional people; see dev/seed.\n"
	return store.Put(r.ctx, r.prefix+"/media/seed/README.txt", []byte(note), "text/plain")
}

// ── Cast ────────────────────────────────────────────────────────────────

func email(username string) string { return username + "@" + EmailDomain }

func (r *run) ensureAccount(tx pgx.Tx, username, display, bio, mail string, l loc, avatar *string) error {
	id, err := repository.FindAccountByEmail(r.ctx, tx, mail)
	switch {
	case errors.Is(err, repository.ErrNotFound):
		id, err = repository.CreateAccount(r.ctx, tx, repository.NewAccount{Email: mail, Username: username, DisplayName: display, AvatarURL: avatar})
		if err != nil {
			return fmt.Errorf("account %s: %w", username, err)
		}
		r.res.Created.Accounts++
	case err != nil:
		return err
	}
	where := &model.Location{City: l.City, State: l.State, Country: l.Country}
	if err := repository.UpdateAccount(r.ctx, tx, id, repository.AccountPatch{DisplayName: &display, ProfileLocation: &where}); err != nil {
		return err
	}
	if _, err := tx.Exec(r.ctx, `UPDATE account SET avatar_url = $2, bio = $3,
		seed_set = CASE WHEN google_sub IS NULL AND apple_sub IS NULL THEN $4 END WHERE id = $1`, id, avatar, bio, SeedSet); err != nil {
		return err
	}
	r.account[username] = id
	return nil
}

func (r *run) cast(tx pgx.Tx) error {
	face := r.acc[walker.FaceOf]
	if err := r.ensureAccount(tx, walker.Username, walker.Display, face.Bio, WalkerEmail, walker.Loc, r.avatar[walker.Username]); err != nil {
		return err
	}
	for _, a := range r.spec.Accounts {
		l := loc{a.Location.City, a.Location.State, a.Location.Country}
		if err := r.ensureAccount(tx, a.Username, a.DisplayName, a.Bio, a.Email, l, r.avatar[a.Username]); err != nil {
			return err
		}
		if a.Kind == "designer" {
			if err := r.designer(tx, a); err != nil {
				return err
			}
		}
	}
	// The other test accounts a walk made have no persona either: they wear the walker's face.
	names := make([]string, 0, len(r.spec.Accounts))
	for _, a := range r.spec.Accounts {
		names = append(names, a.Username)
	}
	_, err := tx.Exec(r.ctx, `UPDATE account SET avatar_url = $2, bio = $3
		WHERE email LIKE '%@' || $1 AND avatar_url IS NULL AND id::text <> $4 AND NOT username = ANY($5)`,
		EmailDomain, r.avatar[walker.Username], face.Bio, r.account[walker.Username], names)
	if err != nil {
		return err
	}
	return r.backfillActorAvatars(tx)
}

// backfillActorAvatars points the avatar of every earlier activity row's actor
// at the account's key, so a rerun fills the rows an earlier run wrote bare.
func (r *run) backfillActorAvatars(tx pgx.Tx) error {
	users, keys := make([]string, 0, len(r.avatar)), make([]string, 0, len(r.avatar))
	for username, key := range r.avatar {
		if key != nil {
			users, keys = append(users, username), append(keys, *key)
		}
	}
	_, err := tx.Exec(r.ctx, `UPDATE notification n SET actor = jsonb_set(n.actor, '{avatar_url}', to_jsonb(w.key))
		FROM unnest($1::text[], $2::text[]) AS w(username, key)
		WHERE n.actor->>'username' = w.username AND n.actor->>'avatar_url' IS DISTINCT FROM w.key`, users, keys)
	return err
}

// requireInert stops a sandbox load when an account on the seed's reserved
// domain is not a marked seed account (one with a sign-in link, say).
func (r *run) requireInert(tx pgx.Tx) error {
	var n int
	if err := tx.QueryRow(r.ctx, `SELECT count(*) FROM account WHERE lower(email) LIKE '%@' || $1 AND seed_set IS NULL`, EmailDomain).Scan(&n); err != nil {
		return err
	}
	if n > 0 {
		return fmt.Errorf("%d accounts on %s are not seed accounts: remove them by hand, then rerun", n, EmailDomain)
	}
	return nil
}

func (r *run) designer(tx pgx.Tx, a SpecAccount) error {
	// Designers are 18 and over: a seeded minor (glueMinors) never gets the role or payout details.
	if slices.Contains(glueMinors, a.Username) {
		return fmt.Errorf("seed designer %s is a seeded minor: designers are 18 and over", a.Username)
	}
	acc := r.account[a.Username]
	var had bool
	if err := tx.QueryRow(r.ctx, `SELECT EXISTS (SELECT 1 FROM designer_profile WHERE account_id = $1)`, acc).Scan(&had); err != nil {
		return err
	}
	id, err := repository.EnableDesigner(r.ctx, tx, acc, a.DisplayName, a.Bio)
	if err != nil {
		return err
	}
	if !had {
		r.res.Created.Designers++
	}
	r.design[a.Username] = id
	// Requests need verified payout details (A-2); a fixed attempt id makes the verdict repeatable.
	attempt := seedID("payout", a.Username)
	recipient, name, bank, last4 := "RCP_seed_"+a.Username, a.DisplayName, a.Payout.Bank, a.Payout.Last4
	if err := repository.StartPayoutAttempt(r.ctx, tx, id, attempt, "000", bank, last4); err != nil {
		return err
	}
	if _, err := repository.FinishPayoutAttempt(r.ctx, tx, id, attempt, true, &recipient, &name, &bank, &last4, nil); err != nil {
		return err
	}
	_, err = tx.Exec(r.ctx, `UPDATE designer_profile SET verified = true WHERE id = $1`, id)
	return err
}

// ── Posts, likes, comments, saves ───────────────────────────────────────

// likesOf maps a post key to its likers, from the spec plus the walker's picks.
func (r *run) likesOf() map[string][]string {
	out := map[string][]string{}
	for _, l := range r.spec.Likes {
		out[l.Post] = append(out[l.Post], l.Likers...)
	}
	return out
}

func (r *run) content(tx pgx.Tx) error {
	likes := r.likesOf()
	for i := range r.spec.Posts {
		st := r.posts[r.spec.Posts[i].Key]
		if st == nil {
			continue
		}
		if err := r.post(tx, st, likes[st.spec.Key]); err != nil {
			return fmt.Errorf("post %s: %w", st.spec.Key, err)
		}
	}
	for _, s := range r.spec.Saves {
		for _, k := range s.Posts {
			if err := r.save(tx, k, r.account[s.Account]); err != nil {
				return err
			}
		}
	}
	return nil
}

// taggerWords are the words the server's tagger may add to a post.
var taggerWords = append(slices.Clone(tagging.Words.Audience), tagging.Words.Descriptive()...)

func (r *run) post(tx pgx.Tx, st *postState, likers []string) error {
	p := st.spec
	var exists bool
	if err := tx.QueryRow(r.ctx, `SELECT EXISTS (SELECT 1 FROM post WHERE id = $1)`, st.id).Scan(&exists); err != nil {
		return err
	}
	if !exists {
		ph := r.photos[st.file]
		media := []repository.NewPostMedia{{Key: st.keys[0], AltText: p.AltText(), Width: ph.width, Height: ph.height}}
		if _, err := repository.InsertPost(r.ctx, tx, repository.NewPost{ID: st.id, DesignerID: r.design[*p.Designer], Caption: p.Caption,
			StyleTags: p.Hashtags, BasePriceCents: p.PriceMinor, Currency: deref(p.Currency), TurnaroundDays: *p.TurnaroundDays}, media); err != nil {
			return err
		}
		r.res.Created.Posts++
		r.res.Created.PostImages++
	}
	// The publish path does not set the currency yet (C37), so the seed does; the age keeps the feed fresh.
	// The words the tagger added after the hashtags stay: a second run never takes a post back off Women or Men.
	if _, err := tx.Exec(r.ctx, `UPDATE post SET caption = $2, base_price_cents = $4, currency = $5,
			turnaround_days = $6, created_at = $7,
			style_tags = $3::text[] || ARRAY(SELECT t FROM unnest(style_tags) WITH ORDINALITY u(t, i)
				WHERE t = ANY($8::text[]) AND NOT t = ANY($3::text[]) ORDER BY i)
		WHERE id = $1`,
		st.id, p.Caption, p.Hashtags, p.PriceMinor, *p.Currency, *p.TurnaroundDays, r.ago(p.AgeHours), taggerWords); err != nil {
		return err
	}
	for _, u := range likers {
		if err := r.like(tx, st, r.account[u], u == *p.Designer); err != nil {
			return err
		}
	}
	// Top-level comments first; a comment that opens with @name answers that person's comment.
	for _, replies := range []bool{false, true} {
		for _, c := range p.Comments {
			if (replyTarget(c.Body) != "") != replies {
				continue
			}
			if err := r.comment(tx, st, c); err != nil {
				return err
			}
		}
	}
	if err := r.commentLikes(tx, st); err != nil {
		return err
	}
	// A quarter of a look's likers repost it (shoppers only, so Following gains no "Reposted by"), and it is shared three times for every four likes.
	n := 0
	for _, u := range likers {
		if n >= len(likers)/4 {
			break
		}
		if r.design[u] != "" {
			continue
		}
		if _, err := tx.Exec(r.ctx, `INSERT INTO repost (post_id, account_id) VALUES ($1, $2) ON CONFLICT DO NOTHING`, st.id, r.account[u]); err != nil {
			return err
		}
		n++
	}
	_, err := tx.Exec(r.ctx, `UPDATE post SET repost_count = (SELECT count(*) FROM repost WHERE post_id = $1),
			share_count = like_count * 3 / 4 WHERE id = $1`, st.id)
	return err
}

func (r *run) like(tx pgx.Tx, st *postState, account string, own bool) error {
	if own {
		return nil
	}
	on, err := repository.SetLike(r.ctx, tx, st.id, account, true)
	if on {
		r.res.Created.Likes++
	}
	return err
}

func (r *run) save(tx pgx.Tx, key, account string) error {
	st := r.posts[key]
	if st == nil {
		return nil
	}
	var saved bool
	if err := tx.QueryRow(r.ctx, `SELECT EXISTS (SELECT 1 FROM post_save WHERE post_id = $1 AND account_id = $2)`, st.id, account).Scan(&saved); err != nil {
		return err
	}
	if err := repository.SetSave(r.ctx, tx, st.id, account, true); err != nil {
		return err
	}
	if !saved {
		r.res.Created.Saves++
	}
	return nil
}

// replyTarget is the username a comment opens with ("@chloe.mr that is ..."), or "".
func replyTarget(body string) string {
	if !strings.HasPrefix(body, "@") {
		return ""
	}
	name, _, _ := strings.Cut(body[1:], " ")
	return strings.TrimRight(name, ",:;!")
}

func (r *run) comment(tx pgx.Tx, st *postState, c SpecComment) error {
	var id string
	author := r.account[c.Author]
	var parent *string
	if who := replyTarget(c.Body); who != "" {
		var top string
		err := tx.QueryRow(r.ctx, `SELECT id::text FROM comment WHERE post_id = $1 AND author_id = $2 AND parent_id IS NULL ORDER BY created_at LIMIT 1`,
			st.id, r.account[who]).Scan(&top)
		if err == nil {
			parent = &top
		} else if !errors.Is(err, pgx.ErrNoRows) {
			return err
		}
	}
	err := tx.QueryRow(r.ctx, `SELECT id FROM comment WHERE post_id = $1 AND author_id = $2 AND body = $3`, st.id, author, c.Body).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		cm, err := repository.InsertComment(r.ctx, tx, st.id, author, c.Body, parent)
		if err != nil {
			return err
		}
		id = cm.ID
		r.res.Created.Comments++
	} else if err != nil {
		return err
	}
	_, err = tx.Exec(r.ctx, `UPDATE comment SET created_at = $2, parent_id = $3 WHERE id = $1`, id, r.ago(c.AgeHours), parent)
	return err
}

// commentLikes gives every comment of the post a like count drawn from its text, from the seed's own accounts.
func (r *run) commentLikes(tx pgx.Tx, st *postState) error {
	names := make([]string, 0, len(r.account))
	for name := range r.account {
		names = append(names, name)
	}
	sort.Strings(names)
	rows, err := tx.Query(r.ctx, `SELECT id::text, author_id::text, body, parent_id IS NOT NULL FROM comment WHERE post_id = $1`, st.id)
	if err != nil {
		return err
	}
	type row struct {
		id, author, body string
		reply            bool
	}
	var list []row
	for rows.Next() {
		var c row
		if err := rows.Scan(&c.id, &c.author, &c.body, &c.reply); err != nil {
			rows.Close()
			return err
		}
		list = append(list, c)
	}
	rows.Close()
	if err := rows.Err(); err != nil {
		return err
	}
	for _, c := range list {
		h := fnv.New32a()
		_, _ = h.Write([]byte(c.body))
		want := 1 + int(h.Sum32()%24)
		if c.reply {
			want = 1 + int(h.Sum32()%9)
		}
		for _, name := range names {
			if want == 0 {
				break
			}
			if r.account[name] == c.author {
				continue
			}
			if _, err := tx.Exec(r.ctx, `INSERT INTO comment_like (comment_id, account_id) VALUES ($1, $2) ON CONFLICT DO NOTHING`, c.id, r.account[name]); err != nil {
				return err
			}
			want--
		}
		if _, err := tx.Exec(r.ctx, `UPDATE comment SET like_count = (SELECT count(*) FROM comment_like WHERE comment_id = $1) WHERE id = $1`, c.id); err != nil {
			return err
		}
	}
	return nil
}

func (r *run) graph(tx pgx.Tx) error {
	for _, f := range r.spec.Follows {
		if err := r.follow(tx, r.account[f.Follower], f.Designer); err != nil {
			return err
		}
	}
	return nil
}

func (r *run) follow(tx pgx.Tx, followerAccount, designer string) error {
	on, err := repository.SetFollow(r.ctx, tx, followerAccount, r.design[designer], true)
	if err != nil {
		return err
	}
	if on {
		r.res.Created.Follows++
	}
	return nil
}

// ── Vaults ──────────────────────────────────────────────────────────────

const sessionKey = "seed-local-v1"

// firstOrderAge is how long ago the shopper's earliest order began, or zero.
func (r *run) firstOrderAge(shopper string) float64 {
	var age float64
	for _, o := range r.spec.Orders {
		if o.Shopper == shopper && o.Events[0].AgeHours > age {
			age = o.Events[0].AgeHours
		}
	}
	return age
}

// vaults gives each shopper consent and the complete manual measurement
// session the spec holds for them, measured before their first order.
func (r *run) vaults(tx pgx.Tx) error {
	for _, m := range r.spec.Measurements {
		h := m.HeightCM
		age := r.firstOrderAge(m.Account) + 72
		if age < 10*24 {
			age = 10 * 24
		}
		if err := r.vault(tx, r.account[m.Account], m.Template, &h, m.Values, age); err != nil {
			return fmt.Errorf("vault %s: %w", m.Account, err)
		}
	}
	return nil
}

// vault records consent and one complete manual session, so the request flow
// works on the phone. It reports nothing new on a rerun.
func (r *run) vault(tx pgx.Tx, account, template string, height *float64, values []Measure, ageHours float64) error {
	ok, err := repository.HasConsent(r.ctx, tx, account)
	if err != nil {
		return err
	}
	if !ok {
		for _, doc := range []string{"tos", "privacy"} {
			if _, err := repository.RecordConsent(r.ctx, tx, account, doc, "seed", true); err != nil {
				return err
			}
		}
	}
	p, err := repository.LoadPrincipal(r.ctx, tx, account)
	if err != nil {
		return err
	}
	key := sessionKey
	sid, err := repository.SessionByIdempotencyKey(r.ctx, tx, p.SelfCustomerID, key)
	if errors.Is(err, repository.ErrNotFound) {
		sid, err = repository.InsertSession(r.ctx, tx, repository.NewSession{WorkspaceID: p.WorkspaceID, CustomerID: p.SelfCustomerID,
			Method: "manual", HeightCM: height, Status: "complete", Template: &template, IdempotencyKey: &key})
		if err != nil {
			return err
		}
		ms := make([]repository.MeasurementInput, len(values))
		for i, m := range values {
			ms[i] = repository.MeasurementInput{Name: m.Name, ValueCM: m.ValueCM, Source: "pipeline"}
		}
		if err := repository.AppendMeasurements(r.ctx, tx, sid, p.WorkspaceID, ms); err != nil {
			return err
		}
		if _, err := tx.Exec(r.ctx, `UPDATE measurement_session SET created_at = $2, saved_at = $2 WHERE id = $1`, sid, r.ago(ageHours)); err != nil {
			return err
		}
		r.res.Created.Sessions++
		r.res.Created.Measurements += len(values)
	} else if err != nil {
		return err
	}
	return repository.UpdateAccount(r.ctx, tx, account, repository.AccountPatch{MeasurementTemplate: &template})
}

// ── Walkers ─────────────────────────────────────────────────────────────

type walkerAccount struct {
	id, username string
}

// walkers are the test user and, when asked, every account the seed did not
// make: the one a phone signed in with. The store review account keeps its own
// smaller world (review.go).
func (r *run) walkers(tx pgx.Tx) ([]walkerAccount, error) {
	if r.o.Sandbox {
		return nil, nil // the test user stays a quiet, marked shopper; no real account is ever a walker
	}
	out := []walkerAccount{{r.account[walker.Username], walker.Username}}
	if !r.o.DetectAccounts {
		return out, nil
	}
	rows, err := tx.Query(r.ctx, `SELECT id::text, username FROM account WHERE deletion_state = 'active' AND suspended_at IS NULL
		AND NOT review_account AND (email IS NULL OR email NOT LIKE '%@'||$1) ORDER BY created_at`, EmailDomain)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var w walkerAccount
		if err := rows.Scan(&w.id, &w.username); err != nil {
			return nil, err
		}
		out = append(out, w)
		r.account[w.username] = w.id
	}
	return out, rows.Err()
}

func (r *run) forWalker(tx pgx.Tx, w walkerAccount) error {
	r.res.Walkers = append(r.res.Walkers, w.username)
	for _, d := range walkerFollows {
		if err := r.follow(tx, w.id, d); err != nil {
			return err
		}
	}
	for _, k := range walkerLikes {
		if st := r.posts[k]; st != nil {
			if err := r.like(tx, st, w.id, false); err != nil {
				return err
			}
		}
	}
	for _, k := range walkerSaves {
		if err := r.save(tx, k, w.id); err != nil {
			return err
		}
	}
	// Every walker has a vault, so Fits You and Try On show on the phone of the owner's own account too.
	if err := r.vault(tx, w.id, "women", nil, walkerMeasures, 12*24); err != nil {
		return err
	}
	var picked []SpecOrder
	for _, status := range walkerOrderStatuses {
		for _, so := range r.spec.Orders {
			if so.Status == status && r.posts[so.Post] != nil {
				picked = append(picked, so)
				break
			}
		}
	}
	qualified := r.amountsClash(picked)
	for _, so := range picked {
		plan := r.plan(so, "walker-"+so.Key, walkerDelivery, walkerMeasures[:6], 12*24)
		plan.Qualified = qualified
		if err := r.order(tx, w.id, plan); err != nil {
			return fmt.Errorf("order %s: %w", plan.Key, err)
		}
	}
	return nil
}

// amountsClash reports whether the notifications of one customer's orders show
// two currencies that share a symbol ($ for dollars), so their amounts are
// written US$, CA$ (ruling C60).
func (r *run) amountsClash(orders []SpecOrder) bool {
	var codes []string
	for _, so := range orders {
		if so.Status == "quoted" {
			codes = append(codes, deref(r.posts[so.Post].spec.Currency))
		}
	}
	return currency.Clash(codes...)
}

// ── Orders ──────────────────────────────────────────────────────────────

// orderPlan is one order to write: a spec order for a shopper, or a copy of one
// for a walker.
type orderPlan struct {
	SpecOrder
	Key         string // with the customer, names the order across runs
	Qualified   bool   // the customer's notifications mix currencies that share a symbol
	Delivery    model.Delivery
	Measures    []Measure
	MeasuredAge float64
}

func (r *run) plan(so SpecOrder, key string, d SpecDelivery, measures []Measure, measuredAge float64) orderPlan {
	return orderPlan{SpecOrder: so, Key: key, Measures: measures, MeasuredAge: measuredAge,
		Delivery: model.Delivery{RecipientName: d.RecipientName, Phone: deliveryPhone, Line1: deliveryLine1, City: d.City, State: d.State, Country: d.Country}}
}

// shopperOrders writes each shopper's own orders, with their own measurements.
func (r *run) shopperOrders(tx pgx.Tx) error {
	measures := map[string][]Measure{}
	for _, m := range r.spec.Measurements {
		measures[m.Account] = m.Values
	}
	byShopper := map[string][]SpecOrder{}
	for _, so := range r.spec.Orders {
		if r.posts[so.Post] != nil {
			byShopper[so.Shopper] = append(byShopper[so.Shopper], so)
		}
	}
	for _, so := range r.spec.Orders {
		if r.posts[so.Post] == nil {
			continue
		}
		plan := r.plan(so, so.Key, so.Delivery, measures[so.Shopper], so.Events[0].AgeHours+72)
		plan.Qualified = r.amountsClash(byShopper[so.Shopper])
		if err := r.order(tx, r.account[so.Shopper], plan); err != nil {
			return fmt.Errorf("order %s: %w", so.Key, err)
		}
	}
	return nil
}

func eventAge(plan orderPlan, kind string) (float64, bool) {
	for _, e := range plan.Events {
		if e.Kind == kind {
			return e.AgeHours, true
		}
	}
	return 0, false
}

func (r *run) order(tx pgx.Tx, customer string, plan orderPlan) error {
	st := r.posts[plan.Post]
	marker := seedID("order", customer, plan.Key)
	var id string
	err := tx.QueryRow(r.ctx, `SELECT id::text FROM request WHERE snapshot_id = $1`, marker).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		if id, err = r.createOrder(tx, customer, plan, st, marker); err != nil {
			return err
		}
		r.res.Created.Orders++
	} else if err != nil {
		return err
	}
	o, err := repository.GetOrder(r.ctx, tx, id)
	if err != nil {
		return err
	}
	return r.orderNotes(tx, customer, plan, st, o)
}

func (r *run) createOrder(tx pgx.Tx, customer string, plan orderPlan, st *postState, marker string) (string, error) {
	p := st.spec
	designerAccount := r.account[*p.Designer]
	values := model.SnapshotValues{Method: "manual", MeasuredAt: r.ago(plan.MeasuredAge)}
	for _, m := range plan.Measures {
		values.Measurements = append(values.Measurements, model.SnapshotValue{Name: m.Name, ValueCM: m.ValueCM})
	}
	target := r.now.AddDate(0, 0, 30).Format("2006-01-02")
	id, err := repository.InsertOrder(r.ctx, tx, repository.NewOrder{PostID: st.id, PostCaption: p.Caption, PostThumbKey: st.thumb,
		CustomerAccountID: customer, DesignerID: r.design[*p.Designer], DesignerAccountID: designerAccount, Notes: plan.Notes,
		BudgetCents: p.PriceMinor, TargetDate: &target, Delivery: plan.Delivery, Snapshot: values, Currency: *p.Currency})
	if err != nil {
		return "", err
	}
	// The marker makes the order findable on the next run.
	if _, err := tx.Exec(r.ctx, `UPDATE request SET snapshot_id = $2 WHERE id = $1`, id, marker); err != nil {
		return "", err
	}
	status := ""
	for _, e := range plan.Events {
		if status == "" {
			if _, _, err := repository.AddOrderEvent(r.ctx, tx, id, e.Kind, e.Actor); err != nil {
				return "", err
			}
			status = e.Kind
			continue
		}
		change := repository.OrderChange{}
		switch e.Kind {
		case "quoted":
			change.QuoteCents = plan.QuoteMinor
			due := r.ago(e.AgeHours).AddDate(0, 0, *p.TurnaroundDays+10)
			change.DueAt = &due
		case "shipped":
			change.Tracking = &plan.Tracking
		case "declined":
			change.DeclineReason = &plan.DeclineReason
		case "disputed":
			change.DisputeReason = &plan.DisputeReason
			detail := "Synthetic dispute for testing the dispute screens."
			change.DisputeDetail = &detail
		}
		if _, _, err := repository.Transition(r.ctx, tx, id, status, e.Kind, e.Actor, change); err != nil {
			return "", fmt.Errorf("%s to %s: %w", status, e.Kind, err)
		}
		status = e.Kind
		switch e.Kind {
		case "paid":
			if err := r.pay(tx, id, plan, p, e.AgeHours); err != nil {
				return "", err
			}
		case "delivered":
			if err := r.release(tx, id, plan, p, r.design[*p.Designer]); err != nil {
				return "", err
			}
		case "refunded":
			if err := repository.SetPaymentState(r.ctx, tx, id, "refunded", nil, nil); err != nil {
				return "", err
			}
		}
	}
	if err := r.backdate(tx, id, plan); err != nil {
		return "", err
	}
	for i, m := range plan.Messages {
		fromDesigner := m.From == "designer"
		author := customer
		if fromDesigner {
			author = designerAccount
		}
		mid, _, err := repository.InsertMessage(r.ctx, tx, repository.NewThreadMessage{RequestID: id, AuthorAccountID: author, ByDesigner: fromDesigner, Body: m.Body})
		if err != nil {
			return "", err
		}
		if _, err := tx.Exec(r.ctx, `UPDATE thread_message SET created_at = $2 WHERE id = $1`, mid, r.ago(m.AgeHours)); err != nil {
			return "", fmt.Errorf("message %d: %w", i, err)
		}
		r.res.Created.Messages++
	}
	return id, nil
}

func fee(quote int64) int64 { return quote / 10 }

func (r *run) pay(tx pgx.Tx, id string, plan orderPlan, p *SpecPost, age float64) error {
	ref := "seed_" + strings.ReplaceAll(seedID("pay", id), "-", "")[:20]
	if _, err := repository.StartPayment(r.ctx, tx, id, ref, *p.Currency, *plan.QuoteMinor); err != nil {
		return err
	}
	f, pref := fee(*plan.QuoteMinor), "seed_tx_"+ref[5:]
	if _, err := repository.SettlePayment(r.ctx, tx, id, &ref, &f, &pref, nil); err != nil {
		return err
	}
	// Paystack for what it supports, Stripe for the rest (C37).
	provider := r.spec.Currencies[*p.Currency].Provider
	if plan.Provider != nil {
		provider = *plan.Provider
	}
	_, err := tx.Exec(r.ctx, `UPDATE payment SET provider = $2, created_at = $3, updated_at = $3 WHERE request_id = $1`, id, provider, r.ago(age))
	return err
}

func (r *run) release(tx pgx.Tx, id string, plan orderPlan, p *SpecPost, designerID string) error {
	if err := repository.SetPaymentState(r.ctx, tx, id, "released", nil, nil); err != nil {
		return err
	}
	ref := "seed_transfer_" + strings.ReplaceAll(seedID("transfer", id), "-", "")[:12]
	return repository.UpsertPayout(r.ctx, tx, id, designerID, *p.Currency, "paid", *plan.QuoteMinor-fee(*plan.QuoteMinor), &ref)
}

// backdate moves the order's own clocks to the timeline in its spec.
func (r *run) backdate(tx pgx.Tx, id string, plan orderPlan) error {
	for _, e := range plan.Events {
		if _, err := tx.Exec(r.ctx, `UPDATE order_event SET created_at = $3 WHERE request_id = $1 AND kind = $2`, id, e.Kind, r.ago(e.AgeHours)); err != nil {
			return err
		}
	}
	first := plan.Events[0].AgeHours
	last := plan.Events[len(plan.Events)-1]
	var quoted, shipped, terminal *time.Time
	if a, ok := eventAge(plan, "quoted"); ok {
		t := r.ago(a)
		quoted = &t
	}
	if a, ok := eventAge(plan, "shipped"); ok {
		t := r.ago(a)
		shipped = &t
	}
	switch last.Kind {
	case "delivered", "declined", "refunded", "cancelled":
		t := r.ago(last.AgeHours)
		terminal = &t
	}
	_, err := tx.Exec(r.ctx, `UPDATE request SET created_at = $2, quoted_at = $3, shipped_at = $4, terminal_at = $5 WHERE id = $1`,
		id, r.ago(first), quoted, shipped, terminal)
	return err
}
