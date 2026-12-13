package service

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"syscall"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// CuepriseClient reads a Cueprise storefront's public API (`GET /store/config`
// and `GET /store/products`, no credential). It is the one seam to Cueprise;
// tests supply a fake.
type CuepriseClient interface {
	Config(ctx context.Context, apiURL string) (name, logoURL string, err error)
	Products(ctx context.Context, apiURL string, limit int) ([]CuepriseProduct, error)
}

// CuepriseProduct is the part of a storefront product the Shop tab uses.
type CuepriseProduct struct {
	ID       string
	Slug     string
	Name     string
	ImageURL string
	Price    int64
	Currency string
}

const (
	shopItemLimit = 24
	shopCacheTTL  = 3 * time.Minute
)

// shopCache keeps a store's products for shopCacheTTL, so profile views do
// not each call Cueprise.
var shopCache = struct {
	sync.Mutex
	m map[string]shopCacheEntry
}{m: map[string]shopCacheEntry{}}

type shopCacheEntry struct {
	at       time.Time
	products []CuepriseProduct
}

func cachedProducts(apiURL string, now time.Time) ([]CuepriseProduct, bool) {
	shopCache.Lock()
	defer shopCache.Unlock()
	e, ok := shopCache.m[apiURL]
	return e.products, ok && now.Sub(e.at) < shopCacheTTL
}

func storeProducts(apiURL string, now time.Time, products []CuepriseProduct) {
	shopCache.Lock()
	defer shopCache.Unlock()
	if len(shopCache.m) > 2000 {
		shopCache.m = map[string]shopCacheEntry{}
	}
	shopCache.m[apiURL] = shopCacheEntry{at: now, products: products}
}

func (s *Services) cuepriseNow() time.Time {
	if s.Now != nil {
		return s.Now()
	}
	return time.Now()
}

// takeStore limits calls to one target store, whoever asks.
func (s *Services) takeStore(ctx context.Context, apiURL, name string, max int64) bool {
	ok, _ := s.Limiter.Take(ctx, "cueprise:"+apiURL, 1, ratelimit.Rule{Name: name, Max: max, Window: time.Minute})
	return ok
}

func (s *Services) cueprise() CuepriseClient {
	if s.Cueprise != nil {
		return s.Cueprise
	}
	return httpCueprise{}
}

// cuepriseOrigin accepts only a plain https origin: no credentials, query,
// fragment or path beyond a slash.
func cuepriseOrigin(raw, field string) (string, error) {
	u, err := url.Parse(strings.TrimSpace(raw))
	if err != nil || u.Scheme != "https" || u.Hostname() == "" || u.User != nil || u.RawQuery != "" || u.Fragment != "" || strings.Trim(u.Path, "/") != "" {
		return "", tryOnInvalid(field, "Use the https address of the store, like https://shop.example.com")
	}
	return "https://" + u.Host, nil
}

// ConnectCuepriseStore connects the caller's Cueprise store after reading its
// configuration once.
func (s *Services) ConnectCuepriseStore(ctx context.Context, p *Principal, apiURL, storefrontURL string) (*model.CuepriseStore, error) {
	designerID, err := requireDesigner(p, "Enable a designer profile first")
	if err != nil {
		return nil, err
	}
	if err := active(p); err != nil {
		return nil, err
	}
	if err := s.take(ctx, p, ratelimit.Rule{Name: "cueprise_connect", Max: 6, Window: time.Minute}); err != nil {
		return nil, err
	}
	api, err := cuepriseOrigin(apiURL, "api_url")
	if err != nil {
		return nil, err
	}
	if !s.takeStore(ctx, api, "cueprise_connect_store", 20) {
		return nil, rateLimited(time.Minute, "Too many requests; try again shortly")
	}
	front := api
	if strings.TrimSpace(storefrontURL) != "" {
		if front, err = cuepriseOrigin(storefrontURL, "storefront_url"); err != nil {
			return nil, err
		}
	}
	name, logo, err := s.cueprise().Config(ctx, api)
	if err != nil {
		return nil, newErr(http.StatusUnprocessableEntity, "store_unreachable", "That address does not answer like a Cueprise store")
	}
	out := model.CuepriseStore{Name: cutText(name, 80), LogoURL: logo, StorefrontURL: front, APIURL: api}
	if len(out.LogoURL) > 400 || !strings.HasPrefix(out.LogoURL, "https://") {
		out.LogoURL = ""
	}
	if err := s.as(ctx, p, func(tx pgx.Tx) error { return repository.SetCuepriseStore(ctx, tx, designerID, out) }); err != nil {
		return nil, err
	}
	return &out, nil
}

// DisconnectCuepriseStore removes the caller's connected store.
func (s *Services) DisconnectCuepriseStore(ctx context.Context, p *Principal) error {
	designerID, err := requireDesigner(p, "Enable a designer profile first")
	if err != nil {
		return err
	}
	return s.as(ctx, p, func(tx pgx.Tx) error { return repository.DeleteCuepriseStore(ctx, tx, designerID) })
}

// MyCuepriseStore is the caller's own connection, or Connected false.
func (s *Services) MyCuepriseStore(ctx context.Context, p *Principal) (*model.Shop, error) {
	designerID, err := requireDesigner(p, "Enable a designer profile first")
	if err != nil {
		return nil, err
	}
	out := &model.Shop{Items: []model.ShopItem{}}
	err = s.as(ctx, p, func(tx pgx.Tx) error {
		st, err := repository.GetCuepriseStore(ctx, tx, designerID)
		if errors.Is(err, repository.ErrNotFound) {
			return nil
		}
		if err != nil {
			return err
		}
		out.Connected, out.Store = true, st
		return nil
	})
	return out, err
}

// Shop is a designer's Shop tab: their connected store's ready-made items.
// A store that cannot be read right now shows no items, never an error.
func (s *Services) Shop(ctx context.Context, p *Principal, username string) (*model.Shop, error) {
	out := &model.Shop{Items: []model.ShopItem{}}
	var store *model.CuepriseStore
	if err := s.take(ctx, p, ratelimit.Rule{Name: "shop_read", Max: 120, Window: time.Minute}); err != nil {
		return nil, err
	}
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		d, err := repository.DesignerByUsername(ctx, tx, username)
		if err != nil {
			return err
		}
		if err := hidden(repository.Blocked(ctx, tx, p.AccountID, d.AccountID)); err != nil {
			return err
		}
		store, err = repository.GetCuepriseStore(ctx, tx, d.ID)
		if errors.Is(err, repository.ErrNotFound) {
			store = nil
			return nil
		}
		return err
	})
	if err != nil || store == nil {
		return out, err
	}
	out.Connected = true
	out.Store = &model.CuepriseStore{Name: store.Name, LogoURL: store.LogoURL, StorefrontURL: store.StorefrontURL}
	now := s.cuepriseNow()
	products, fresh := cachedProducts(store.APIURL, now)
	if !fresh {
		if !s.takeStore(ctx, store.APIURL, "cueprise_products", 30) {
			return out, nil
		}
		cctx, cancel := context.WithTimeout(ctx, 6*time.Second)
		defer cancel()
		got, err := s.cueprise().Products(cctx, store.APIURL, shopItemLimit)
		if err != nil {
			return out, nil
		}
		products = got
		storeProducts(store.APIURL, now, got)
	}
	for _, pr := range products {
		if pr.ImageURL == "" || !strings.HasPrefix(pr.ImageURL, "https://") {
			continue
		}
		key := pr.Slug
		if key == "" {
			key = pr.ID
		}
		item := model.ShopItem{ID: pr.ID, Name: cutText(pr.Name, 120), ImageURL: pr.ImageURL, URL: store.StorefrontURL + "/shop/" + url.PathEscape(key)}
		if pr.Currency != "" {
			item.Price = &model.MoneyAny{AmountMinor: pr.Price, Currency: pr.Currency}
		}
		out.Items = append(out.Items, item)
	}
	return out, nil
}

func cutText(s string, n int) string {
	r := []rune(strings.TrimSpace(s))
	if len(r) > n {
		r = r[:n]
	}
	return string(r)
}

// httpCueprise reads a store over https: no redirects, no private addresses,
// a 5 s timeout and a 1 MiB body.
type httpCueprise struct{}

var cuepriseHTTP = &http.Client{
	Timeout: 5 * time.Second,
	CheckRedirect: func(*http.Request, []*http.Request) error {
		return http.ErrUseLastResponse
	},
	Transport: &http.Transport{
		DialContext: (&net.Dialer{
			Timeout: 3 * time.Second,
			Control: func(_, address string, _ syscall.RawConn) error {
				host, _, err := net.SplitHostPort(address)
				if err != nil {
					return err
				}
				ip := net.ParseIP(host)
				if ip == nil || ip.IsLoopback() || ip.IsPrivate() || ip.IsLinkLocalUnicast() || ip.IsUnspecified() || ip.IsMulticast() {
					return errors.New("address not allowed")
				}
				return nil
			},
		}).DialContext,
	},
}

func (httpCueprise) get(ctx context.Context, rawURL string, into any) error {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, rawURL, nil)
	if err != nil {
		return err
	}
	req.Header.Set("Accept", "application/json")
	res, err := cuepriseHTTP.Do(req)
	if err != nil {
		return err
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusOK {
		return fmt.Errorf("store answered %d", res.StatusCode)
	}
	return json.NewDecoder(io.LimitReader(res.Body, 1<<20)).Decode(into)
}

func (c httpCueprise) Config(ctx context.Context, apiURL string) (string, string, error) {
	var body struct {
		Data struct {
			Name    string `json:"name"`
			LogoURL string `json:"logo_url"`
		} `json:"data"`
	}
	if err := c.get(ctx, apiURL+"/store/config", &body); err != nil {
		return "", "", err
	}
	if strings.TrimSpace(body.Data.Name) == "" {
		return "", "", errors.New("no store name")
	}
	return body.Data.Name, body.Data.LogoURL, nil
}

func (c httpCueprise) Products(ctx context.Context, apiURL string, limit int) ([]CuepriseProduct, error) {
	var body struct {
		Data []struct {
			ID       string `json:"id"`
			Slug     string `json:"slug"`
			Name     string `json:"name"`
			ImageURL string `json:"image_url"`
			Price    int64  `json:"price"`
			Currency string `json:"currency"`
			InStock  *bool  `json:"in_stock"`
		} `json:"data"`
	}
	if err := c.get(ctx, fmt.Sprintf("%s/store/products?page_size=%d", apiURL, limit), &body); err != nil {
		return nil, err
	}
	var out []CuepriseProduct
	for _, d := range body.Data {
		out = append(out, CuepriseProduct{ID: d.ID, Slug: d.Slug, Name: d.Name, ImageURL: d.ImageURL, Price: d.Price, Currency: d.Currency})
	}
	return out, nil
}
