package localseed

import (
	"bytes"
	"context"
	_ "embed"
	"encoding/json"
	"errors"
	"fmt"
	"image"
	_ "image/jpeg" // the embedded capture photographs
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

// The store review account (flows/auth.md "Store review sign-in"). With
// REVIEW_SIGNIN_EMAIL set, a load makes the one account a store reviewer signs
// in with, marked review_account, which only the seed ever marks. Its name and
// bio do not say what it is for, so its public profile points nobody at it.
// Store review needs full access, so it is an adult designer from the start,
// with both sides of the app filled from the cast: two public looks of its own,
// followed designers, liked and saved looks, two reposts, a complete manual
// measurement session and a saved capture, two delivered orders as a customer
// (one with its thread), a declined and a cancelled request as a designer (one
// with its thread), and two chats. Every order is finished, so nothing stops
// the reviewer from deleting the account. It never holds payout details and is
// never paid out (the database refuses both), so its looks take no requests.

// ReviewUsername is the review account's username.
const ReviewUsername = "apparule.guest"

const (
	reviewDisplay = "Apparule Guest"
	reviewBio     = "Saving looks and ordering made to measure."
	// reviewHeightCM goes with walkerMeasures, a complete women's template.
	reviewHeightCM = 168.0
	// reviewMeasuredAge is how long ago its manual measurements were taken, in hours.
	reviewMeasuredAge = 20 * 24
	// reviewCaptureAge is how long ago its capture was saved, in hours: its
	// photographs are kept 30 days from then, and each load starts that again.
	reviewCaptureAge = 3 * 24
	// reviewCaptureKey names the capture session across runs.
	reviewCaptureKey = "seed-review-capture-v1"
	// reviewCaptureMethod is the estimator a photo capture records today.
	reviewCaptureMethod = "anny_fit_v1"
	// reviewCaptureConfidence is each captured measurement's confidence.
	reviewCaptureConfidence = 0.8
)

// The capture's two photographs: a rendered, fictional person in fitted
// clothes against a plain wall (mobile/flutter/assets/seed/dev/sample_*.png).
var (
	//go:embed review/capture-front.jpg
	reviewCaptureFront []byte
	//go:embed review/capture-side.jpg
	reviewCaptureSide []byte
)

// reviewCapturePhotos are the capture's photographs by pose.
var reviewCapturePhotos = map[string][]byte{"front": reviewCaptureFront, "side": reviewCaptureSide}

// reviewCaptureObject is where a capture photograph is stored: under the
// seed's media, so a removal takes it.
func (r *run) reviewCaptureObject(pose string) string {
	return fmt.Sprintf("%s/media/seed/review/capture-%s.jpg", r.prefix, pose)
}

// reviewLooks are the review account's own public looks. Each wears the
// photograph of a shopper's worn-it post, which is never seeded as a post.
var reviewLooks = []struct {
	Key, Photo, Caption string
	Hashtags            []string
	Currency            string
	PriceMinor          int64
	TurnaroundDays      int
	AgeHours            float64
	Likers              []string
}{
	{Key: "apparule-guest-linen-kaftan", Photo: "worn-ayesha.rahman-aisha-linen-kaftan",
		Caption:  "Natural linen kaftan with hand-stitched trim at the neck, cut to your measurements.",
		Hashtags: []string{"linen", "kaftan", "madetomeasure"}, Currency: "USD", PriceMinor: 18000, TurnaroundDays: 21, AgeHours: 96,
		Likers: []string{"temi.adeyemi", "chloe.mr", "ananya.iyer"}},
	{Key: "apparule-guest-coach-jacket", Photo: "worn-seoyeon.park-jiwoo-coach-jacket",
		Caption:  "Oversized coach jacket in charcoal nylon, lined, with room for a hoodie underneath.",
		Hashtags: []string{"outerwear", "streetwear", "madetomeasure"}, Currency: "USD", PriceMinor: 22000, TurnaroundDays: 18, AgeHours: 40,
		Likers: []string{"jonas.vogel", "haruto.nk"}},
}

// reviewReposts fill the profile's Reposts tab.
var reviewReposts = []string{"aiko-haori", "salimata-robe-soie"}

// reviewOrders copy two delivered spec orders; the first carries a thread.
var reviewOrders = []struct {
	From     string
	Messages []SpecMessage
}{
	{From: "imani.carter-ytc-co-ord", Messages: []SpecMessage{
		{From: "customer", Body: "Hello, could the trousers be a little wider than in the photo?", AgeHours: 300},
		{From: "designer", Body: "Yes, I have noted it on your order. I will send a photo before they ship.", AgeHours: 298},
		{From: "customer", Body: "They arrived today and fit perfectly, thank you!", AgeHours: 60},
	}},
	{From: "amani.said-wanjiru-kitenge-dress"},
}

// reviewDesignerOrders are the requests shoppers of the cast sent the review
// account's looks: one it declined (with its thread) and one the shopper
// cancelled after the quote. Neither was paid, so no money moved.
var reviewDesignerOrders = []SpecOrder{
	{Key: "review-designer-declined", Shopper: "sanne.devries", Post: "apparule-guest-linen-kaftan", Status: "declined",
		Notes:         "Could it be a little longer, to the ankle?",
		Events:        []SpecEvent{{Kind: "requested", Actor: "customer", AgeHours: 80}, {Kind: "declined", Actor: "designer", AgeHours: 70}},
		Delivery:      SpecDelivery{RecipientName: "Sanne de Vries", City: "Amsterdam", State: "North Holland", Country: "NL"},
		DeclineReason: "Fully booked this month. Please ask again in a few weeks.",
		Messages: []SpecMessage{
			{From: "customer", Body: "Hi, is there any chance of having it by the end of the month?", AgeHours: 79},
			{From: "designer", Body: "Sorry, I am fully booked this month, so I have to decline this one.", AgeHours: 70},
		}},
	{Key: "review-designer-cancelled", Shopper: "khalid.mansoori", Post: "apparule-guest-coach-jacket", Status: "cancelled",
		Notes: "In black, please, with a zip pocket inside.",
		Events: []SpecEvent{{Kind: "requested", Actor: "customer", AgeHours: 36}, {Kind: "quoted", Actor: "designer", AgeHours: 30},
			{Kind: "cancelled", Actor: "customer", AgeHours: 20}},
		Delivery:   SpecDelivery{RecipientName: "Khalid Al Mansoori", City: "Dubai", State: "Dubai", Country: "AE"},
		QuoteMinor: &reviewQuoteMinor},
}

// reviewQuoteMinor is the cancelled request's quote, in the look's currency.
var reviewQuoteMinor = int64(22000)

// reviewChats are the seed chats the review account is in.
var reviewChats = []string{"obi", "marcus"}

// ReviewSeed is what a load wrote for the review account.
type ReviewSeed struct {
	Username       string `json:"username"`
	Created        bool   `json:"created"`
	Looks          int    `json:"looks"`
	Orders         int    `json:"orders"`
	DesignerOrders int    `json:"designer_orders"`
	Chats          int    `json:"chats"`
}

// reviewAddress normalizes REVIEW_SIGNIN_EMAIL and refuses what the API would
// refuse to start with, and the seed's own domain.
func reviewAddress(raw string) (string, error) {
	email := auth.NormalizeEmail(raw)
	if email == "" {
		return "", nil
	}
	if !auth.ValidEmail(email) {
		return "", errors.New("REVIEW_SIGNIN_EMAIL is not one plain email address")
	}
	if strings.HasSuffix(email, "@"+EmailDomain) {
		return "", fmt.Errorf("REVIEW_SIGNIN_EMAIL is on %s, whose accounts cannot sign in", EmailDomain)
	}
	return email, nil
}

// planReviewLooks adds the review account's looks to the posts, each with the
// photograph of its worn-it post when ImagesDir has it.
func (r *run) planReviewLooks() {
	if r.o.ReviewEmail == "" {
		return
	}
	briefs := map[string][]SpecImageBrief{}
	for _, p := range r.spec.Posts {
		briefs[p.Key] = p.ImageBriefs
	}
	username := ReviewUsername
	for _, l := range reviewLooks {
		ph, ok, err := r.readPhoto(postFile(l.Photo))
		if err != nil || !ok || len(briefs[l.Photo]) == 0 {
			r.o.Logf("no photograph for the review look %s: it is left out", l.Key)
			continue
		}
		file := postFile(l.Photo)
		r.photos[file] = ph
		currency, price, days := l.Currency, l.PriceMinor, l.TurnaroundDays
		sp := &SpecPost{Key: l.Key, Designer: &username, Caption: l.Caption, Hashtags: l.Hashtags, Currency: &currency,
			PriceMinor: &price, TurnaroundDays: &days, ImageBriefs: briefs[l.Photo], AgeHours: l.AgeHours}
		st := &postState{spec: sp, id: seedID("post", l.Key), file: file}
		st.keys = []string{fmt.Sprintf("%s/media/%s/0.jpg", r.prefix, st.id)}
		st.thumb = st.keys[0]
		r.posts[l.Key] = st
	}
}

// putReviewObjects stores the capture's photographs.
func (r *run) putReviewObjects(store storage.Store) error {
	if r.o.ReviewEmail == "" {
		return nil
	}
	for pose, data := range reviewCapturePhotos {
		if err := store.Put(r.ctx, r.reviewCaptureObject(pose), data, "image/jpeg"); err != nil {
			return fmt.Errorf("store the review capture: %w", err)
		}
	}
	return nil
}

// reviewBase finds or makes the marked account and makes it an adult: all a
// production run writes besides its designer profile.
func (r *run) reviewBase(tx pgx.Tx) (string, *ReviewSeed, error) {
	id, created, err := r.reviewAccount(tx)
	if err != nil {
		return "", nil, err
	}
	r.account[ReviewUsername] = id
	if _, err := tx.Exec(r.ctx, `UPDATE account SET age_band = '18_plus', age_checked_at = $2 WHERE id = $1 AND age_band IS NULL`, id, r.now); err != nil {
		return "", nil, err
	}
	return id, &ReviewSeed{Username: ReviewUsername, Created: created}, nil
}

func (r *run) review(tx pgx.Tx) error {
	if r.o.ReviewEmail == "" {
		return nil
	}
	id, out, err := r.reviewBase(tx)
	if err != nil {
		return err
	}
	h := reviewHeightCM
	if err := r.vault(tx, id, "women", &h, walkerMeasures, reviewMeasuredAge); err != nil {
		return fmt.Errorf("review vault: %w", err)
	}
	if err := r.reviewCapture(tx, id); err != nil {
		return fmt.Errorf("review capture: %w", err)
	}
	if err := r.reviewDesigner(tx, id, out); err != nil {
		return err
	}
	for _, d := range walkerFollows {
		if err := r.follow(tx, id, d); err != nil {
			return err
		}
	}
	for _, k := range walkerLikes {
		if st := r.posts[k]; st != nil {
			if err := r.like(tx, st, id, false); err != nil {
				return err
			}
		}
	}
	for _, k := range walkerSaves {
		if err := r.save(tx, k, id); err != nil {
			return err
		}
	}
	for i, k := range reviewReposts {
		if err := r.glueRepost(tx, ReviewUsername, k, float64(40+i*30)); err != nil {
			return err
		}
	}
	for _, ro := range reviewOrders {
		so, ok := r.specOrder(ro.From)
		if !ok || r.posts[so.Post] == nil {
			continue // its photograph is not in ImagesDir
		}
		so.Messages = ro.Messages
		d := so.Delivery
		d.RecipientName = reviewDisplay
		plan := r.plan(so, "review-"+so.Key, d, walkerMeasures[:6], reviewMeasuredAge)
		if err := r.order(tx, id, plan); err != nil {
			return fmt.Errorf("review order %s: %w", so.Key, err)
		}
		out.Orders++
	}
	measures := map[string][]Measure{}
	for _, m := range r.spec.Measurements {
		measures[m.Account] = m.Values
	}
	for _, so := range reviewDesignerOrders {
		if r.posts[so.Post] == nil || r.account[so.Shopper] == "" {
			continue // the look has no photograph
		}
		plan := r.plan(so, so.Key, so.Delivery, measures[so.Shopper], so.Events[0].AgeHours+72)
		if err := r.order(tx, r.account[so.Shopper], plan); err != nil {
			return fmt.Errorf("review designer order %s: %w", so.Key, err)
		}
		out.DesignerOrders++
	}
	me := walkerAccount{id: id, username: ReviewUsername}
	for _, c := range seedChats {
		for _, k := range reviewChats {
			if c.Key == k {
				if err := r.chat(tx, me, c); err != nil {
					return fmt.Errorf("review chat %s: %w", c.Key, err)
				}
				out.Chats++
			}
		}
	}
	r.res.Review = out
	return nil
}

// reviewDesigner gives the review account its designer profile, with no payout
// details, and its own looks.
func (r *run) reviewDesigner(tx pgx.Tx, id string, out *ReviewSeed) error {
	var had bool
	if err := tx.QueryRow(r.ctx, `SELECT EXISTS (SELECT 1 FROM designer_profile WHERE account_id = $1)`, id).Scan(&had); err != nil {
		return err
	}
	did, err := repository.EnableDesigner(r.ctx, tx, id, reviewDisplay, reviewBio)
	if err != nil {
		return fmt.Errorf("review designer: %w", err)
	}
	if !had {
		r.res.Created.Designers++
	}
	r.design[ReviewUsername] = did
	for _, l := range reviewLooks {
		st := r.posts[l.Key]
		if st == nil {
			continue
		}
		if err := r.post(tx, st, l.Likers); err != nil {
			return fmt.Errorf("review look %s: %w", l.Key, err)
		}
		out.Looks++
	}
	return nil
}

// reviewCapture is a saved photo capture: complete, measured by the estimator,
// with both photographs accepted and kept for 30 days from the save.
func (r *run) reviewCapture(tx pgx.Tx, account string) error {
	p, err := repository.LoadPrincipal(r.ctx, tx, account)
	if err != nil {
		return err
	}
	key, template, height := reviewCaptureKey, "women", reviewHeightCM
	sid, err := repository.SessionByIdempotencyKey(r.ctx, tx, p.SelfCustomerID, key)
	if errors.Is(err, repository.ErrNotFound) {
		sid, err = repository.InsertSession(r.ctx, tx, repository.NewSession{WorkspaceID: p.WorkspaceID, CustomerID: p.SelfCustomerID,
			Method: reviewCaptureMethod, HeightCM: &height, Status: "complete", Template: &template, IdempotencyKey: &key})
		if err != nil {
			return err
		}
		conf := reviewCaptureConfidence
		ms := make([]repository.MeasurementInput, len(walkerMeasures))
		for i, m := range walkerMeasures {
			ms[i] = repository.MeasurementInput{Name: m.Name, ValueCM: m.ValueCM, Source: "pipeline", Confidence: &conf}
		}
		if err := repository.AppendMeasurements(r.ctx, tx, sid, p.WorkspaceID, ms); err != nil {
			return err
		}
		r.res.Created.Sessions++
		r.res.Created.Measurements += len(ms)
	} else if err != nil {
		return err
	}
	saved := r.ago(reviewCaptureAge)
	meta := `{"qc": {"thresholds_version": "seed", "height_suspect": false}}`
	if _, err := tx.Exec(r.ctx, `UPDATE measurement_session SET created_at = $2, saved_at = $2, pipeline_meta = $3, attempt = 1 WHERE id = $1`,
		sid, saved, meta); err != nil {
		return err
	}
	for pose, data := range reviewCapturePhotos {
		cfg, _, err := image.DecodeConfig(bytes.NewReader(data))
		if err != nil {
			return err
		}
		if _, err := tx.Exec(r.ctx, `INSERT INTO capture_asset (session_id, workspace_id, pose, object_key, width, height, size_bytes, stage, accepted, retention_until, created_at)
			VALUES ($1, $2, $3, $4, $5, $6, $7, 'confirmed', true, $8, $9)
			ON CONFLICT (session_id, pose) DO UPDATE SET object_key = EXCLUDED.object_key, stage = 'confirmed', accepted = true,
				retention_until = EXCLUDED.retention_until, created_at = EXCLUDED.created_at`,
			sid, p.WorkspaceID, pose, r.reviewCaptureObject(pose), cfg.Width, cfg.Height, len(data), saved.Add(service.CaptureRetention), saved); err != nil {
			return err
		}
	}
	return nil
}

func (r *run) specOrder(key string) (SpecOrder, bool) {
	for _, o := range r.spec.Orders {
		if o.Key == key {
			return o, true
		}
	}
	return SpecOrder{}, false
}

// reviewAccount finds or makes the review account. It only ever marks an
// account it makes itself: an account someone already holds at the address, or
// a review account at another address, stops the load.
func (r *run) reviewAccount(tx pgx.Tx) (id string, created bool, err error) {
	email := r.o.ReviewEmail
	id, err = repository.FindAccountByEmail(r.ctx, tx, email)
	switch {
	case errors.Is(err, repository.ErrNotFound):
		if _, _, err := repository.ReviewAccount(r.ctx, tx); err == nil {
			return "", false, errors.New("the review account already has another address: set REVIEW_SIGNIN_EMAIL back, or remove that account first")
		} else if !errors.Is(err, repository.ErrNotFound) {
			return "", false, err
		}
		taken, err := repository.UsernameTaken(r.ctx, tx, ReviewUsername)
		if err != nil {
			return "", false, err
		}
		if taken {
			return "", false, fmt.Errorf("the username %s belongs to another account", ReviewUsername)
		}
		if id, err = repository.CreateAccount(r.ctx, tx, repository.NewAccount{Email: email, Username: ReviewUsername, DisplayName: reviewDisplay}); err != nil {
			return "", false, fmt.Errorf("review account: %w", err)
		}
		if err := repository.MarkReviewAccount(r.ctx, tx, id); err != nil {
			return "", false, err
		}
		created = true
	case err != nil:
		return "", false, err
	default:
		var marked bool
		if err := tx.QueryRow(r.ctx, `SELECT review_account FROM account WHERE id = $1`, id).Scan(&marked); err != nil {
			return "", false, err
		}
		if !marked {
			return "", false, errors.New("an account the seed did not make already uses REVIEW_SIGNIN_EMAIL: choose an unused address")
		}
	}
	_, err = tx.Exec(r.ctx, `UPDATE account SET display_name = $2, bio = $3 WHERE id = $1`, id, reviewDisplay, reviewBio)
	return id, created, err
}

// ReviewPlan is what a load would do for the review account, read without
// writing: off (no address), create, present, or the blockers.
type ReviewPlan struct {
	State    string   `json:"state"`
	Blockers []string `json:"blockers,omitempty"`
}

// PlanReview reads the database (read only) for the review account a load
// with this address would make.
func PlanReview(ctx context.Context, db *repository.DB, email string) (*ReviewPlan, error) {
	if email == "" {
		return &ReviewPlan{State: "off"}, nil
	}
	p := &ReviewPlan{}
	tx, err := db.Pool.BeginTx(ctx, pgx.TxOptions{AccessMode: pgx.ReadOnly})
	if err != nil {
		return nil, err
	}
	defer tx.Rollback(ctx) //nolint:errcheck // read only
	if _, err := tx.Exec(ctx, `SELECT set_config('app.bypass_rls', 'on', true)`); err != nil {
		return nil, err
	}
	var at, marked, elsewhere, usernameTaken bool
	if err := tx.QueryRow(ctx, `SELECT
			EXISTS (SELECT 1 FROM account WHERE lower(email) = lower($1)),
			EXISTS (SELECT 1 FROM account WHERE lower(email) = lower($1) AND review_account),
			EXISTS (SELECT 1 FROM account WHERE review_account AND lower(email) <> lower($1)),
			EXISTS (SELECT 1 FROM account WHERE lower(username) = lower($2) AND NOT review_account)`,
		email, ReviewUsername).Scan(&at, &marked, &elsewhere, &usernameTaken); err != nil {
		return nil, err
	}
	switch {
	case marked:
		p.State = "present"
	case at:
		p.Blockers = append(p.Blockers, "an account the seed did not make already uses REVIEW_SIGNIN_EMAIL")
	case elsewhere:
		p.Blockers = append(p.Blockers, "the review account already has another address")
	case usernameTaken:
		p.Blockers = append(p.Blockers, "the username "+ReviewUsername+" belongs to another account")
	default:
		p.State = "create"
	}
	if len(p.Blockers) > 0 {
		p.State = "blocked"
	}
	return p, nil
}

// ReviewReadBack is what the product's own read paths return for the review
// account: the screens the review notes send a reviewer to, on both sides.
type ReviewReadBack struct {
	// Sessions counts every saved session; Captures the photo captures among them.
	// Inbox is the Messages tab's rows: the chats and the order threads.
	Following, Saved, Reposts, Sessions, Captures, Orders, ThreadMessages, Inbox int
	Looks, DesignerOrders, DesignerThreadMessages                                int
	Problems                                                                     []string
}

// CheckReviewReadBack reads the review account back through the service
// methods the HTTP handlers call, as the account itself, and names every
// screen that would show empty.
func CheckReviewReadBack(ctx context.Context, db *repository.DB, store storage.Store, email string) (*ReviewReadBack, error) {
	rb := &ReviewReadBack{}
	var p *service.Principal
	err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		id, err := repository.FindAccountByEmail(ctx, tx, email)
		if err != nil {
			return err
		}
		p, err = repository.LoadPrincipal(ctx, tx, id)
		return err
	})
	if err != nil {
		return nil, fmt.Errorf("the review account: %w", err)
	}
	svc := &service.Services{DB: db, Store: signlessStore{store}, Config: &config.Config{}, Now: time.Now}
	bad := func(f string, a ...any) { rb.Problems = append(rb.Problems, fmt.Sprintf(f, a...)) }
	count := func(what string, v any, err error, dst *int) {
		if err != nil {
			bad("%s: %v", what, err)
			return
		}
		n, err := pageItems(v)
		if err != nil {
			bad("%s: %v", what, err)
			return
		}
		if *dst = n; n == 0 {
			bad("%s is empty", what)
		}
	}
	// A marked account is never staff and never holds payout details
	// (account_review_is_plain, review_account_no_payout), so only these can differ.
	if !p.ReviewAccount || p.DesignerID == nil || p.Minor() {
		bad("the review account reads as review=%v designer=%v minor=%v; want the marked account, an adult designer",
			p.ReviewAccount, p.DesignerID != nil, p.Minor())
	}
	v, err := svc.Following(ctx, p, p.Username, service.Paging{Limit: 50})
	count("following", v, err, &rb.Following)
	v, err = svc.SavedPosts(ctx, p, service.Paging{Limit: 50})
	count("saved looks", v, err, &rb.Saved)
	reposts, err := svc.Reposts(ctx, p, p.Username, "", 20)
	count("reposts", reposts, err, &rb.Reposts)
	v, err = svc.Sessions(ctx, p, service.Paging{Limit: 10})
	count("measurement sessions", v, err, &rb.Sessions)
	if err == nil {
		rb.Captures = savedCaptures(v)
		if rb.Captures == 0 {
			bad("no saved photo capture")
		}
	}
	threads := func(side string, orders any, dst *int) {
		ids, _ := pageIDs(orders)
		if len(ids) == 0 {
			return
		}
		for _, id := range ids {
			v, err := svc.Messages(ctx, p, id, service.Paging{Limit: 50})
			if n, perr := pageItems(v); err == nil && perr == nil {
				*dst += n
			}
		}
		if *dst == 0 {
			bad("no %s order thread has a message", side)
		}
	}
	orders, err := svc.Orders(ctx, p, "customer", service.Paging{Limit: 20})
	count("orders", orders, err, &rb.Orders)
	threads("customer", orders, &rb.ThreadMessages)
	looks, err := svc.ProfilePosts(ctx, p, p.Username, service.Paging{Limit: 20})
	count("its own looks", looks, err, &rb.Looks)
	designerOrders, err := svc.Orders(ctx, p, "designer", service.Paging{Limit: 20})
	count("requests to it as a designer", designerOrders, err, &rb.DesignerOrders)
	threads("designer", designerOrders, &rb.DesignerThreadMessages)
	inbox, err := svc.Inbox(ctx, p, "", "", 20)
	count("the Messages tab", inbox, err, &rb.Inbox)
	return rb, nil
}

// savedCaptures counts the complete photo captures of a sessions page.
func savedCaptures(v any) int {
	b, err := json.Marshal(v)
	if err != nil {
		return 0
	}
	var p struct {
		Items []struct {
			Method string `json:"method"`
			Status string `json:"status"`
		} `json:"items"`
	}
	if json.Unmarshal(b, &p) != nil {
		return 0
	}
	n := 0
	for _, it := range p.Items {
		if it.Method != "manual" && it.Status == "complete" {
			n++
		}
	}
	return n
}

// pageItems counts the items of a page returned as any.
func pageItems(v any) (int, error) {
	b, err := json.Marshal(v)
	if err != nil {
		return 0, err
	}
	var p struct {
		Items []json.RawMessage `json:"items"`
	}
	err = json.Unmarshal(b, &p)
	return len(p.Items), err
}
