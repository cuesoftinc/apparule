package localseed

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"image"
	_ "image/jpeg" // photographs are JPEG
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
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
	Notifications int `json:"notifications"`
	Sessions      int `json:"vault_sessions"`
}

type Options struct {
	ImagesDir      string
	MediaBaseURL   string
	DetectAccounts bool
	Now            func() time.Time
	Logf           func(format string, args ...any)
	// Reachable reports whether an avatar URL loads without signing; the
	// default is an HTTP GET. An avatar nobody can load is left unset.
	Reachable func(url string) bool
}

type Result struct {
	Created Counts
	Totals  Counts
	// Walkers are the usernames that were followed, ordered and notified.
	Walkers []string
	// AvatarsSkipped counts avatars left unset because the store would not serve them.
	AvatarsSkipped int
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
	photos  map[string]photo
	posts   map[string]*postState
	account map[string]string // username -> account id
	design  map[string]string // username -> designer profile id
	avatar  map[string]*string
}

type postState struct {
	spec  postSpec
	id    string
	keys  []string
	thumb string
}

// Run seeds db and store. It is idempotent: ids are derived from names, rows
// are looked up before they are written, and the post ages are refreshed.
func Run(ctx context.Context, db *repository.DB, store storage.Store, o Options) (*Result, error) {
	if o.Now == nil {
		o.Now = time.Now
	}
	if o.Logf == nil {
		o.Logf = func(string, ...any) {}
	}
	if o.Reachable == nil {
		o.Reachable = httpReachable
	}
	r := &run{ctx: ctx, o: o, now: o.Now(), prefix: store.Prefix(), res: &Result{},
		posts: map[string]*postState{}, account: map[string]string{}, design: map[string]string{}, avatar: map[string]*string{}}
	if err := r.loadPhotos(); err != nil {
		return nil, err
	}
	r.planPosts()
	if err := r.putObjects(store); err != nil {
		return nil, err
	}
	err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		if err := r.cast(tx); err != nil {
			return err
		}
		if err := r.content(tx); err != nil {
			return err
		}
		if err := r.graph(tx); err != nil {
			return err
		}
		walkers, err := r.walkers(tx)
		if err != nil {
			return err
		}
		for _, w := range walkers {
			if err := r.forWalker(tx, w); err != nil {
				return fmt.Errorf("walker %s: %w", w.username, err)
			}
		}
		if err := r.designerNotes(tx); err != nil {
			return err
		}
		return r.totals(tx)
	})
	if err != nil {
		return nil, err
	}
	return r.res, nil
}

func httpReachable(url string) bool {
	c := &http.Client{Timeout: 5 * time.Second}
	resp, err := c.Get(url)
	if err != nil {
		return false
	}
	defer resp.Body.Close()
	return resp.StatusCode == http.StatusOK
}

func (r *run) ago(hours float64) time.Time {
	return r.now.Add(-time.Duration(hours * float64(time.Hour)))
}

// ── Images ──────────────────────────────────────────────────────────────

func (r *run) loadPhotos() error {
	r.photos = map[string]photo{}
	need := map[string]bool{}
	for _, p := range posts {
		for _, im := range p.Images {
			need[im.File] = true
		}
	}
	for _, d := range designers {
		if d.Avatar != "" {
			need[d.Avatar] = true
		}
	}
	for f := range need {
		data, err := os.ReadFile(filepath.Join(r.o.ImagesDir, f))
		if err != nil {
			return fmt.Errorf("seed image: %w", err)
		}
		cfg, _, err := image.DecodeConfig(bytes.NewReader(data))
		if err != nil {
			return fmt.Errorf("seed image %s: %w", f, err)
		}
		r.photos[f] = photo{data: data, width: cfg.Width, height: cfg.Height}
	}
	return nil
}

func (r *run) planPosts() {
	for _, p := range posts {
		st := &postState{spec: p, id: seedID("post", p.Key)}
		for i := range p.Images {
			st.keys = append(st.keys, fmt.Sprintf("%s/media/%s/%d.jpg", r.prefix, st.id, i))
		}
		st.thumb = st.keys[0]
		r.posts[p.Key] = st
	}
}

func (r *run) avatarKey(username string) string {
	return fmt.Sprintf("%s/media/seed/avatars/%s.jpg", r.prefix, username)
}

// putObjects stores each post's images under media/<post id>/<n>.jpg, where
// the API's own publish step puts them, and each avatar under media/seed/,
// which the store lets anyone read (an avatar URL is not signed).
func (r *run) putObjects(store storage.Store) error {
	for _, st := range r.posts {
		for i, im := range st.spec.Images {
			if err := store.Put(r.ctx, st.keys[i], r.photos[im.File].data, "image/jpeg"); err != nil {
				return fmt.Errorf("store %s: %w", st.keys[i], err)
			}
		}
	}
	for _, d := range designers {
		if d.Avatar == "" {
			continue
		}
		key := r.avatarKey(d.Username)
		if err := store.Put(r.ctx, key, r.photos[d.Avatar].data, "image/jpeg"); err != nil {
			return fmt.Errorf("store %s: %w", key, err)
		}
		url := fmt.Sprintf("%s/%s/%s", r.o.MediaBaseURL, store.Bucket(), key)
		if !r.o.Reachable(url) {
			r.o.Logf("avatar %s is not publicly readable at %s: leaving avatars unset (apply deploy/docker/seaweedfs/s3.json: docker compose up -d seaweedfs, then rerun)", d.Username, url)
			r.res.AvatarsSkipped++
			continue
		}
		r.avatar[d.Username] = &url
	}
	note := "Synthetic test data seeded by `make seed-local`. Photographs are CC-licensed demo images from mobile/flutter/assets/seed/dev/demo.\n"
	return store.Put(r.ctx, r.prefix+"/media/seed/README.txt", []byte(note), "text/plain")
}

// ── Cast ────────────────────────────────────────────────────────────────

func email(username string) string { return username + "@" + EmailDomain }

func (r *run) ensureAccount(tx pgx.Tx, s accountSpec, mail string, avatar *string) error {
	id, err := repository.FindAccountByEmail(r.ctx, tx, mail)
	switch {
	case errors.Is(err, repository.ErrNotFound):
		id, err = repository.CreateAccount(r.ctx, tx, repository.NewAccount{Email: mail, Username: s.Username, DisplayName: s.Display, AvatarURL: avatar})
		if err != nil {
			return fmt.Errorf("account %s: %w", s.Username, err)
		}
		r.res.Created.Accounts++
	case err != nil:
		return err
	}
	l := &model.Location{City: s.Loc.City, State: s.Loc.State, Country: s.Loc.Country}
	if err := repository.UpdateAccount(r.ctx, tx, id, repository.AccountPatch{DisplayName: &s.Display, ProfileLocation: &l}); err != nil {
		return err
	}
	if _, err := tx.Exec(r.ctx, `UPDATE account SET avatar_url = $2 WHERE id = $1`, id, avatar); err != nil {
		return err
	}
	r.account[s.Username] = id
	return nil
}

func (r *run) cast(tx pgx.Tx) error {
	for _, c := range community {
		if err := r.ensureAccount(tx, c, email(c.Username), nil); err != nil {
			return err
		}
	}
	if err := r.ensureAccount(tx, walker, WalkerEmail, nil); err != nil {
		return err
	}
	for _, d := range designers {
		if err := r.ensureAccount(tx, d.accountSpec, email(d.Username), r.avatar[d.Username]); err != nil {
			return err
		}
		acc := r.account[d.Username]
		var had bool
		if err := tx.QueryRow(r.ctx, `SELECT EXISTS (SELECT 1 FROM designer_profile WHERE account_id = $1)`, acc).Scan(&had); err != nil {
			return err
		}
		id, err := repository.EnableDesigner(r.ctx, tx, acc, d.Display, d.Bio+" "+SyntheticLabel)
		if err != nil {
			return err
		}
		if !had {
			r.res.Created.Designers++
		}
		r.design[d.Username] = id
		// Requests need verified payout details (A-2); a fixed attempt id makes the verdict repeatable.
		attempt := seedID("payout", d.Username)
		recipient, name, bank, last4 := "RCP_seed_"+d.Username, d.Display, d.Bank, d.Last4
		if err := repository.StartPayoutAttempt(r.ctx, tx, id, attempt, "000", bank, last4); err != nil {
			return err
		}
		if _, err := repository.FinishPayoutAttempt(r.ctx, tx, id, attempt, true, &recipient, &name, &bank, &last4, nil); err != nil {
			return err
		}
		if _, err := tx.Exec(r.ctx, `UPDATE designer_profile SET verified = true WHERE id = $1`, id); err != nil {
			return err
		}
	}
	return nil
}

// ── Posts, likes, comments ──────────────────────────────────────────────

func (r *run) content(tx pgx.Tx) error {
	walkerID := r.account[walker.Username]
	for _, p := range posts {
		st := r.posts[p.Key]
		var exists bool
		if err := tx.QueryRow(r.ctx, `SELECT EXISTS (SELECT 1 FROM post WHERE id = $1)`, st.id).Scan(&exists); err != nil {
			return err
		}
		if !exists {
			media := make([]repository.NewPostMedia, len(p.Images))
			for i, im := range p.Images {
				ph := r.photos[im.File]
				media[i] = repository.NewPostMedia{Key: st.keys[i], AltText: im.Alt, Width: ph.width, Height: ph.height}
			}
			if _, err := repository.InsertPost(r.ctx, tx, repository.NewPost{ID: st.id, DesignerID: r.design[p.Designer], Caption: p.Caption,
				StyleTags: p.Tags, BasePriceCents: p.Price, TurnaroundDays: p.Days}, media); err != nil {
				return fmt.Errorf("post %s: %w", p.Key, err)
			}
			r.res.Created.Posts++
			r.res.Created.PostImages += len(p.Images)
		}
		// Currency is not part of the publish path yet (C37); age keeps the feed fresh.
		if _, err := tx.Exec(r.ctx, `UPDATE post SET caption = $2, style_tags = $3, base_price_cents = $4, currency = $5,
				turnaround_days = $6, created_at = $7 WHERE id = $1`,
			st.id, p.Caption, p.Tags, p.Price, p.Currency, p.Days, r.ago(p.AgeHours)); err != nil {
			return err
		}
		likers := append([]string(nil), p.Likers...)
		if p.WalkerLike {
			likers = append(likers, walker.Username)
		}
		for _, u := range likers {
			if u == p.Designer {
				continue
			}
			on, err := repository.SetLike(r.ctx, tx, st.id, r.account[u], true)
			if err != nil {
				return err
			}
			if on {
				r.res.Created.Likes++
			}
		}
		if p.WalkerSave {
			var saved bool
			if err := tx.QueryRow(r.ctx, `SELECT EXISTS (SELECT 1 FROM post_save WHERE post_id = $1 AND account_id = $2)`, st.id, walkerID).Scan(&saved); err != nil {
				return err
			}
			if err := repository.SetSave(r.ctx, tx, st.id, walkerID, true); err != nil {
				return err
			}
			if !saved {
				r.res.Created.Saves++
			}
		}
		for _, c := range p.Comments {
			var id string
			err := tx.QueryRow(r.ctx, `SELECT id FROM comment WHERE post_id = $1 AND author_id = $2 AND body = $3`,
				st.id, r.account[c.Author], c.Body).Scan(&id)
			if errors.Is(err, pgx.ErrNoRows) {
				cm, err := repository.InsertComment(r.ctx, tx, st.id, r.account[c.Author], c.Body)
				if err != nil {
					return err
				}
				id = cm.ID
				r.res.Created.Comments++
			} else if err != nil {
				return err
			}
			if _, err := tx.Exec(r.ctx, `UPDATE comment SET created_at = $2 WHERE id = $1`, id, r.ago(c.AgeHours)); err != nil {
				return err
			}
		}
	}
	return nil
}

func (r *run) graph(tx pgx.Tx) error {
	for _, e := range castFollows {
		if err := r.follow(tx, r.account[e[0]], e[1]); err != nil {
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

// ── Walkers ─────────────────────────────────────────────────────────────

type walkerAccount struct {
	id, username string
	synthetic    bool
}

// walkers are the test user and, when asked, every account the seed did not
// make: the one a phone signed in with.
func (r *run) walkers(tx pgx.Tx) ([]walkerAccount, error) {
	out := []walkerAccount{{r.account[walker.Username], walker.Username, true}}
	if !r.o.DetectAccounts {
		return out, nil
	}
	rows, err := tx.Query(r.ctx, `SELECT id::text, username FROM account WHERE deletion_state = 'active' AND suspended_at IS NULL
		AND (email IS NULL OR email NOT LIKE '%@'||$1) ORDER BY created_at`, EmailDomain)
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
	for _, d := range followedByWalkers {
		if err := r.follow(tx, w.id, d); err != nil {
			return err
		}
	}
	if w.synthetic {
		if err := r.vault(tx, w); err != nil {
			return err
		}
	}
	for _, spec := range orders {
		if err := r.order(tx, w, spec); err != nil {
			return fmt.Errorf("order %s: %w", spec.Key, err)
		}
	}
	return nil
}

// vault gives the test user consent and a complete manual measurement session,
// so the request flow works on the phone.
func (r *run) vault(tx pgx.Tx, w walkerAccount) error {
	ok, err := repository.HasConsent(r.ctx, tx, w.id)
	if err != nil {
		return err
	}
	if !ok {
		for _, doc := range []string{"tos", "privacy"} {
			if _, err := repository.RecordConsent(r.ctx, tx, w.id, doc, "seed"); err != nil {
				return err
			}
		}
	}
	p, err := repository.LoadPrincipal(r.ctx, tx, w.id)
	if err != nil {
		return err
	}
	key := "seed-local-v1"
	sid, err := repository.SessionByIdempotencyKey(r.ctx, tx, p.SelfCustomerID, key)
	if errors.Is(err, repository.ErrNotFound) {
		template := "women"
		sid, err = repository.InsertSession(r.ctx, tx, repository.NewSession{WorkspaceID: p.WorkspaceID, CustomerID: p.SelfCustomerID,
			Method: "manual", Status: "complete", Template: &template, IdempotencyKey: &key})
		if err != nil {
			return err
		}
		ms := make([]repository.MeasurementInput, len(walkerMeasures))
		for i, m := range walkerMeasures {
			ms[i] = repository.MeasurementInput{Name: m.Name, ValueCM: m.Value, Source: "pipeline"}
		}
		if err := repository.AppendMeasurements(r.ctx, tx, sid, p.WorkspaceID, ms); err != nil {
			return err
		}
		if _, err := tx.Exec(r.ctx, `UPDATE measurement_session SET created_at = $2, saved_at = $2 WHERE id = $1`, sid, r.ago(12*24)); err != nil {
			return err
		}
		r.res.Created.Sessions++
	} else if err != nil {
		return err
	}
	tmpl := "women"
	return repository.UpdateAccount(r.ctx, tx, w.id, repository.AccountPatch{MeasurementTemplate: &tmpl})
}

// ── Orders ──────────────────────────────────────────────────────────────

func fmtMoney(minor int64, currency string) string {
	sym := map[string]string{"NGN": "₦", "USD": "$", "GBP": "£", "EUR": "€"}[currency]
	whole, frac := minor/100, minor%100
	s := fmt.Sprintf("%d", whole)
	for i := len(s) - 3; i > 0; i -= 3 {
		s = s[:i] + "," + s[i:]
	}
	if frac != 0 {
		s += fmt.Sprintf(".%02d", frac)
	}
	return sym + s
}

func eventAge(spec orderSpec, kind string) (float64, bool) {
	for _, e := range spec.Events {
		if e.Kind == kind {
			return e.AgeHours, true
		}
	}
	return 0, false
}

func (r *run) order(tx pgx.Tx, w walkerAccount, spec orderSpec) error {
	st := r.posts[spec.Post]
	marker := seedID("order", w.id, spec.Key)
	var id string
	err := tx.QueryRow(r.ctx, `SELECT id::text FROM request WHERE snapshot_id = $1`, marker).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		if id, err = r.createOrder(tx, w, spec, st, marker); err != nil {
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
	return r.orderNotes(tx, w, spec, st, o)
}

func (r *run) createOrder(tx pgx.Tx, w walkerAccount, spec orderSpec, st *postState, marker string) (string, error) {
	p := st.spec
	designerAccount := r.account[p.Designer]
	budget := p.Price
	values := model.SnapshotValues{Method: "manual", MeasuredAt: r.ago(12 * 24)}
	for _, m := range walkerMeasures[:6] {
		values.Measurements = append(values.Measurements, model.SnapshotValue{Name: m.Name, ValueCM: m.Value})
	}
	d := spec.Delivery
	delivery := model.Delivery{RecipientName: d.Name, Phone: d.Phone, Line1: d.Line1, City: d.City, State: d.State, Country: d.Country}
	target := r.now.AddDate(0, 0, 30).Format("2006-01-02")
	id, err := repository.InsertOrder(r.ctx, tx, repository.NewOrder{PostID: st.id, PostCaption: p.Caption, PostThumbKey: st.thumb,
		CustomerAccountID: w.id, DesignerID: r.design[p.Designer], DesignerAccountID: designerAccount, Notes: spec.Notes,
		BudgetCents: budget, TargetDate: &target, Delivery: delivery, Snapshot: values})
	if err != nil {
		return "", err
	}
	// The marker makes the order findable on the next run; currency follows the post (C37).
	if _, err := tx.Exec(r.ctx, `UPDATE request SET snapshot_id = $2, currency = $3 WHERE id = $1`, id, marker, p.Currency); err != nil {
		return "", err
	}
	status := ""
	for _, e := range spec.Events {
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
			change.QuoteCents = spec.Quote
			due := r.ago(e.AgeHours).AddDate(0, 0, p.Days+10)
			change.DueAt = &due
		case "shipped":
			change.Tracking = &spec.Tracking
		case "declined":
			change.DeclineReason = &spec.Decline
		case "disputed":
			change.DisputeReason = &spec.Dispute
			detail := "Synthetic dispute for testing the dispute screens."
			change.DisputeDetail = &detail
		}
		if _, _, err := repository.Transition(r.ctx, tx, id, status, e.Kind, e.Actor, change); err != nil {
			return "", fmt.Errorf("%s to %s: %w", status, e.Kind, err)
		}
		status = e.Kind
		switch e.Kind {
		case "paid":
			if err := r.pay(tx, id, spec, p, e.AgeHours); err != nil {
				return "", err
			}
		case "delivered":
			if err := r.release(tx, id, spec, p, r.design[p.Designer]); err != nil {
				return "", err
			}
		}
	}
	if err := r.backdate(tx, id, spec); err != nil {
		return "", err
	}
	for i, m := range spec.Messages {
		author := w.id
		if m.Designer {
			author = designerAccount
		}
		mid, _, err := repository.InsertMessage(r.ctx, tx, id, author, m.Designer, m.Body, nil)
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

func (r *run) pay(tx pgx.Tx, id string, spec orderSpec, p postSpec, age float64) error {
	ref := "seed_" + strings.ReplaceAll(seedID("pay", id), "-", "")[:20]
	if _, err := repository.StartPayment(r.ctx, tx, id, ref, p.Currency, *spec.Quote); err != nil {
		return err
	}
	f, pref := fee(*spec.Quote), "seed_tx_"+ref[5:]
	if _, err := repository.SettlePayment(r.ctx, tx, id, &ref, &f, &pref); err != nil {
		return err
	}
	// Paystack for what it supports, Stripe for the rest (C37).
	provider := "paystack"
	if p.Currency == "GBP" || p.Currency == "EUR" {
		provider = "stripe"
	}
	_, err := tx.Exec(r.ctx, `UPDATE payment SET provider = $2, created_at = $3, updated_at = $3 WHERE request_id = $1`, id, provider, r.ago(age))
	return err
}

func (r *run) release(tx pgx.Tx, id string, spec orderSpec, p postSpec, designerID string) error {
	if err := repository.SetPaymentState(r.ctx, tx, id, "released", nil, nil); err != nil {
		return err
	}
	ref := "seed_transfer_" + strings.ReplaceAll(seedID("transfer", id), "-", "")[:12]
	return repository.UpsertPayout(r.ctx, tx, id, designerID, p.Currency, "paid", *spec.Quote-fee(*spec.Quote), &ref)
}

// backdate moves the order's own clocks to the timeline in its spec.
func (r *run) backdate(tx pgx.Tx, id string, spec orderSpec) error {
	for _, e := range spec.Events {
		if _, err := tx.Exec(r.ctx, `UPDATE order_event SET created_at = $3 WHERE request_id = $1 AND kind = $2`, id, e.Kind, r.ago(e.AgeHours)); err != nil {
			return err
		}
	}
	first := spec.Events[0].AgeHours
	last := spec.Events[len(spec.Events)-1]
	var quoted, shipped, terminal *time.Time
	if a, ok := eventAge(spec, "quoted"); ok {
		t := r.ago(a)
		quoted = &t
	}
	if a, ok := eventAge(spec, "shipped"); ok {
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
