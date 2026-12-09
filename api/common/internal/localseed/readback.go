package localseed

import (
	"context"
	"encoding/json"
	"fmt"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

// ReadBack is what the product's own read paths return for the seeded data.
type ReadBack struct {
	Profile, PostsOnProfile, Media, CommentsOnPost, OrderEvents, Feed, Suggested int
	Problems                                                                     []string
}

// signlessStore answers a signed-URL request with the key, so a workstation
// without a signing identity can still read the seed back.
type signlessStore struct{ storage.Store }

func (signlessStore) SignedURL(_ context.Context, key string, _ time.Duration) (string, error) {
	return "key:" + key, nil
}

// CheckReadBack fetches the seeded profile, post, comments and order through
// the service methods the HTTP handlers call (the shapes the apps read) and
// compares each with the spec. The viewer is a seeded shopper, or any account
// when one is given.
func CheckReadBack(ctx context.Context, db *repository.DB, store storage.Store, viewerUsername string) (*ReadBack, error) {
	spec, err := Load()
	if err != nil {
		return nil, err
	}
	svc := &service.Services{DB: db, Store: signlessStore{store}, Config: &config.Config{}, Now: time.Now}
	var shopper, designer *SpecAccount
	for i := range spec.Accounts {
		a := &spec.Accounts[i]
		if a.Kind == "shopper" && shopper == nil {
			shopper = a
		}
	}
	if viewerUsername == "" {
		viewerUsername = shopper.Username
	}
	var post *SpecPost
	for i := range spec.Posts {
		if p := &spec.Posts[i]; p.Seedable() && len(p.Comments) > 0 {
			post = p
			break
		}
	}
	for i := range spec.Accounts {
		if spec.Accounts[i].Username == *post.Designer {
			designer = &spec.Accounts[i]
		}
	}
	var order *SpecOrder
	for i := range spec.Orders {
		if spec.Orders[i].Shopper == shopper.Username && spec.Orders[i].Status == "delivered" {
			order = &spec.Orders[i]
			break
		}
	}
	if order == nil {
		for i := range spec.Orders {
			if spec.Orders[i].Shopper == shopper.Username {
				order = &spec.Orders[i]
				break
			}
		}
	}
	rb := &ReadBack{}
	bad := func(f string, a ...any) { rb.Problems = append(rb.Problems, fmt.Sprintf(f, a...)) }
	viewer, err := principalFor(ctx, db, viewerUsername)
	if err != nil {
		return nil, fmt.Errorf("viewer %s: %w", viewerUsername, err)
	}
	owner, err := principalFor(ctx, db, shopper.Username)
	if err != nil {
		return nil, err
	}

	prof, err := svc.Profile(ctx, viewer, designer.Username)
	switch {
	case err != nil:
		bad("profile %s: %v", designer.Username, err)
	case prof.Designer == nil || prof.Designer.DisplayName != designer.DisplayName || prof.Designer.Bio != designer.Bio:
		bad("profile %s does not read as the spec's designer", designer.Username)
	default:
		rb.Profile = 1
	}
	list, err := svc.ProfilePosts(ctx, viewer, designer.Username, service.Paging{Limit: 100})
	if err != nil {
		bad("profile posts: %v", err)
	} else if items, _ := pageIDs(list); len(items) == 0 {
		bad("profile posts of %s are empty", designer.Username)
	} else {
		rb.PostsOnProfile = len(items)
	}
	got, err := svc.Post(ctx, viewer, seedID("post", post.Key))
	switch {
	case err != nil:
		bad("post %s: %v", post.Key, err)
	case got.Caption != post.Caption || got.Currency != *post.Currency || got.BasePriceCents == nil || *got.BasePriceCents != *post.PriceMinor ||
		got.TurnaroundDays != *post.TurnaroundDays:
		bad("post %s caption, price, currency or turnaround differ from the spec", post.Key)
	case len(got.Media) != 1 || got.Media[0].URL == "" || !strings.Contains(got.Media[0].URL, seedID("post", post.Key)):
		bad("post %s has no readable picture", post.Key)
	default:
		rb.Media = len(got.Media)
	}
	if err == nil && got.CommentCount != len(post.Comments) {
		bad("post %s counts %d comments, the spec has %d", post.Key, got.CommentCount, len(post.Comments))
	}
	cs, err := svc.Comments(ctx, viewer, seedID("post", post.Key), service.Paging{Limit: 100})
	if err != nil {
		bad("comments: %v", err)
	} else if items, _ := pageIDs(cs); len(items) == 0 {
		bad("post %s shows no comments", post.Key)
	} else {
		rb.CommentsOnPost = len(items)
	}
	if order == nil {
		bad("the spec has no order for %s", shopper.Username)
	} else {
		var id string
		err := db.AsSystem(ctx, func(tx pgx.Tx) error {
			return tx.QueryRow(ctx, `SELECT id::text FROM request WHERE snapshot_id = $1`, seedID("order", owner.AccountID, order.Key)).Scan(&id)
		})
		if err != nil {
			bad("order %s is not in the database: %v", order.Key, err)
		} else if o, err := svc.Order(ctx, owner, id); err != nil {
			bad("order %s: %v", order.Key, err)
		} else if o.Status != order.Status || o.Currency != order.PostCurrency || len(o.Events) != len(order.Events) {
			bad("order %s reads as %s in %s with %d events, the spec has %s in %s with %d", order.Key, o.Status, o.Currency, len(o.Events), order.Status, order.PostCurrency, len(order.Events))
		} else {
			rb.OrderEvents = len(o.Events)
		}
	}
	feed, err := svc.Feed(ctx, viewer, "for_you", "", 50)
	if err != nil {
		bad("feed: %v", err)
	} else if rb.Feed = len(feed.Items); rb.Feed == 0 {
		bad("the For You feed is empty")
	}
	sug, err := svc.SuggestedDesigners(ctx, viewer, service.Paging{Limit: 20})
	if err != nil {
		bad("suggested designers: %v", err)
	} else if items, _ := pageIDs(sug); len(items) == 0 {
		bad("no designers are suggested")
	} else {
		rb.Suggested = len(items)
	}
	return rb, nil
}

func principalFor(ctx context.Context, db *repository.DB, username string) (*service.Principal, error) {
	var p *service.Principal
	err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		id, err := repository.AccountByUsername(ctx, tx, username)
		if err != nil {
			return err
		}
		p, err = repository.LoadPrincipal(ctx, tx, id)
		return err
	})
	return p, err
}

// pageIDs reads the items of a page returned as any.
func pageIDs(v any) ([]string, error) {
	b, err := json.Marshal(v)
	if err != nil {
		return nil, err
	}
	var p struct {
		Items []struct {
			ID string `json:"id"`
		} `json:"items"`
	}
	if err := json.Unmarshal(b, &p); err != nil {
		return nil, err
	}
	ids := make([]string, len(p.Items))
	for i, it := range p.Items {
		ids[i] = it.ID
	}
	return ids, nil
}
