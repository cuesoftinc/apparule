package localseed

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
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
// in with: a plain shopper marked review_account, which only the seed ever
// marks. Its name and bio do not say what it is for, so its public profile
// points nobody at it. It gets a small working world from the cast (followed designers, liked
// and saved looks, two reposts on its profile, a complete set of measurements,
// two delivered orders, one with its thread, and two chats), so every screen the
// review notes name has content. Every order is finished, so nothing stops the
// reviewer from deleting the account.

// ReviewUsername is the review account's username.
const ReviewUsername = "apparule.guest"

const (
	reviewDisplay = "Apparule Guest"
	reviewBio     = "Saving looks and ordering made to measure."
	// reviewHeightCM goes with walkerMeasures, a complete women's template.
	reviewHeightCM = 168.0
	// reviewMeasuredAge is how long ago its measurements were taken, in hours.
	reviewMeasuredAge = 20 * 24
)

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

// reviewChats are the seed chats the review account is in.
var reviewChats = []string{"obi", "marcus"}

// ReviewSeed is what a load wrote for the review account.
type ReviewSeed struct {
	Username string `json:"username"`
	Created  bool   `json:"created"`
	Orders   int    `json:"orders"`
	Chats    int    `json:"chats"`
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

func (r *run) review(tx pgx.Tx) error {
	if r.o.ReviewEmail == "" {
		return nil
	}
	id, created, err := r.reviewAccount(tx)
	if err != nil {
		return err
	}
	r.account[ReviewUsername] = id
	out := &ReviewSeed{Username: ReviewUsername, Created: created}
	if _, err := tx.Exec(r.ctx, `UPDATE account SET age_band = '18_plus', age_checked_at = $2 WHERE id = $1 AND age_band IS NULL`, id, r.now); err != nil {
		return err
	}
	h := reviewHeightCM
	if err := r.vault(tx, id, "women", &h, walkerMeasures, reviewMeasuredAge); err != nil {
		return fmt.Errorf("review vault: %w", err)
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
		if _, other, err := repository.ReviewAccount(r.ctx, tx); err == nil {
			return "", false, fmt.Errorf("the review account already has another address (%s): set REVIEW_SIGNIN_EMAIL back, or remove that account first", other)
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
// account: the screens the review notes send a reviewer to.
type ReviewReadBack struct {
	// Inbox is the Messages tab's rows: the chats and the order threads.
	Following, Saved, Reposts, Sessions, Orders, ThreadMessages, Inbox int
	Problems                                                           []string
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
	if !p.ReviewAccount || p.IsStaff || p.DesignerID != nil || p.Minor() {
		bad("the review account reads as review=%v staff=%v designer=%v minor=%v; want a plain adult shopper", p.ReviewAccount, p.IsStaff, p.DesignerID != nil, p.Minor())
	}
	v, err := svc.Following(ctx, p, p.Username, service.Paging{Limit: 50})
	count("following", v, err, &rb.Following)
	v, err = svc.SavedPosts(ctx, p, service.Paging{Limit: 50})
	count("saved looks", v, err, &rb.Saved)
	reposts, err := svc.Reposts(ctx, p, p.Username, "", 20)
	count("reposts", reposts, err, &rb.Reposts)
	v, err = svc.Sessions(ctx, p, service.Paging{Limit: 10})
	count("measurement sessions", v, err, &rb.Sessions)
	orders, err := svc.Orders(ctx, p, "customer", service.Paging{Limit: 20})
	count("orders", orders, err, &rb.Orders)
	if ids, _ := pageIDs(orders); len(ids) > 0 {
		for _, id := range ids {
			v, err := svc.Messages(ctx, p, id, service.Paging{Limit: 50})
			if n, perr := pageItems(v); err == nil && perr == nil {
				rb.ThreadMessages += n
			}
		}
		if rb.ThreadMessages == 0 {
			bad("no order thread has a message")
		}
	}
	inbox, err := svc.Inbox(ctx, p, "", "", 20)
	count("the Messages tab", inbox, err, &rb.Inbox)
	return rb, nil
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
