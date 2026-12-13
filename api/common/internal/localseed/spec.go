package localseed

import (
	"bytes"
	_ "embed" // spec.json
	"encoding/json"
	"fmt"
	"regexp"
	"strings"

	"github.com/cuesoftinc/apparule/api/common/internal/currency"
)

// specJSON is the international seed (rulings C37 and C47): fictional
// accounts, posts, follows, likes, comments, saves, measurements and orders.
// Every amount in it is in ISO 4217 minor units of the row's own currency.
//
//go:embed spec.json
var specJSON []byte

// Spec is spec.json, read and checked by Load.
type Spec struct {
	Currencies   map[string]Currency `json:"currency_table"`
	Accounts     []SpecAccount       `json:"accounts"`
	Posts        []SpecPost          `json:"posts"`
	Follows      []SpecFollow        `json:"follows"`
	Likes        []SpecLikes         `json:"likes"`
	Saves        []SpecSaves         `json:"saves"`
	Measurements []SpecMeasurements  `json:"measurements"`
	Orders       []SpecOrder         `json:"orders"`
	Reels        []SpecReel          `json:"reels"`
}

// Currency is how an amount in one currency is paid; how it is shown is the
// currency package's (C60).
type Currency struct {
	Provider string `json:"provider"`
}

// SpecReel is a seed Reel: a clip of a designer's work (rulings C38, C47).
type SpecReel struct {
	Key      string `json:"key"`
	Designer string `json:"designer"`
	Kind     string `json:"kind"`
	Caption  string `json:"caption"`
	// Tags are the look tags; empty means the kind alone.
	Tags []string `json:"tags"`
	// Look is the key of the designer's post whose price the Reel carries.
	Look     string   `json:"look"`
	AgeHours float64  `json:"age_hours"`
	Views    int      `json:"views"`
	Likers   []string `json:"likers"`
	// RepostedBy are designers; a Reel reposted by an account a walker follows
	// shows in Following with reposted_by.
	RepostedBy []string      `json:"reposted_by"`
	Comments   []SpecComment `json:"comments"`
}

type SpecLocation struct {
	City    string `json:"city"`
	State   string `json:"state"`
	Country string `json:"country"`
}

type SpecAccount struct {
	Username    string       `json:"username"`
	DisplayName string       `json:"display_name"`
	Kind        string       `json:"kind"` // designer or shopper
	Email       string       `json:"email"`
	Location    SpecLocation `json:"location"`
	Currency    string       `json:"currency"`
	Bio         string       `json:"bio"`
	Payout      *struct {
		Bank  string `json:"bank"`
		Last4 string `json:"last4"`
	} `json:"payout"`
}

type SpecImageBrief struct {
	Outfit  string `json:"outfit"`
	Setting string `json:"setting"`
}

type SpecComment struct {
	Author   string  `json:"author"`
	Body     string  `json:"body"`
	AgeHours float64 `json:"age_hours"`
}

type SpecPost struct {
	Key            string           `json:"key"`
	Designer       *string          `json:"designer"` // nil for a shopper's "worn it" post
	Caption        string           `json:"caption"`
	Hashtags       []string         `json:"hashtags"`
	Currency       *string          `json:"currency"`
	PriceMinor     *int64           `json:"price_minor"` // nil: price on request
	TurnaroundDays *int             `json:"turnaround_days"`
	SeedableToday  *bool            `json:"seedable_today"`
	ImageBriefs    []SpecImageBrief `json:"image_briefs"`
	Comments       []SpecComment    `json:"comments"`
	AgeHours       float64          `json:"age_hours"`
}

// Seedable is false for the posts a shopper wrote: post.designer_id references
// designer_profile, so only designers can post today.
func (p SpecPost) Seedable() bool {
	return p.Designer != nil && (p.SeedableToday == nil || *p.SeedableToday)
}

// AltText describes the picture from its brief.
func (p SpecPost) AltText() string {
	b := p.ImageBriefs[0]
	return upperFirst(b.Outfit) + ", " + b.Setting
}

func upperFirst(s string) string {
	if s == "" {
		return s
	}
	return strings.ToUpper(s[:1]) + s[1:]
}

type SpecFollow struct {
	Follower string `json:"follower"`
	Designer string `json:"designer"`
}

type SpecLikes struct {
	Post   string   `json:"post"`
	Likers []string `json:"likers"`
}

type SpecSaves struct {
	Account string   `json:"account"`
	Posts   []string `json:"posts"`
}

// Measure is one named value; a list keeps the template's order.
type Measure struct {
	Name    string
	ValueCM float64
}

// OrderedMeasures reads a JSON object into a list in key order.
type OrderedMeasures []Measure

func (o *OrderedMeasures) UnmarshalJSON(b []byte) error {
	dec := json.NewDecoder(bytes.NewReader(b))
	if t, err := dec.Token(); err != nil || t != json.Delim('{') {
		return fmt.Errorf("measurements must be an object")
	}
	for dec.More() {
		k, err := dec.Token()
		if err != nil {
			return err
		}
		var v float64
		if err := dec.Decode(&v); err != nil {
			return err
		}
		*o = append(*o, Measure{k.(string), v})
	}
	return nil
}

type SpecMeasurements struct {
	Account  string          `json:"account"`
	Template string          `json:"template"` // women or men
	HeightCM float64         `json:"height_cm"`
	Method   string          `json:"method"`
	Values   OrderedMeasures `json:"values_cm"`
}

type SpecEvent struct {
	Kind     string  `json:"kind"`
	Actor    string  `json:"actor"`
	AgeHours float64 `json:"age_hours"`
}

type SpecMessage struct {
	From     string  `json:"from"` // customer or designer
	Body     string  `json:"body"`
	AgeHours float64 `json:"age_hours"`
}

type SpecDelivery struct {
	RecipientName string `json:"recipient_name"`
	City          string `json:"city"`
	State         string `json:"state"`
	Country       string `json:"country"`
}

type SpecOrder struct {
	Key           string        `json:"key"`
	Shopper       string        `json:"shopper"`
	Post          string        `json:"post"`
	Designer      string        `json:"designer"`
	Status        string        `json:"status"`
	Notes         string        `json:"notes"`
	Events        []SpecEvent   `json:"events"`
	Delivery      SpecDelivery  `json:"delivery"`
	PostCurrency  string        `json:"post_currency"`
	QuoteMinor    *int64        `json:"quote_minor_post_currency"`
	Provider      *string       `json:"provider"`
	Tracking      string        `json:"tracking"`
	DeclineReason string        `json:"decline_reason"`
	DisputeReason string        `json:"dispute_reason"`
	Messages      []SpecMessage `json:"messages"`
}

var (
	usernameRE = regexp.MustCompile(`^[a-z0-9._]{3,30}$`)
	statuses   = map[string]bool{"requested": true, "quoted": true, "paid": true, "in_progress": true, "shipped": true,
		"delivered": true, "refunded": true, "declined": true, "disputed": true, "cancelled": true}
)

// Load reads the embedded spec and checks it, so a bad edit fails here and not
// halfway through a write.
func Load() (*Spec, error) {
	var s Spec
	if err := json.Unmarshal(specJSON, &s); err != nil {
		return nil, fmt.Errorf("seed spec: %w", err)
	}
	if err := s.validate(); err != nil {
		return nil, fmt.Errorf("seed spec: %w", err)
	}
	return &s, nil
}

// knows is a currency the seed pays in and the app can show.
func (s *Spec) knows(code string) bool {
	_, ok := s.Currencies[code]
	return ok && currency.Known(code)
}

func (s *Spec) validate() error {
	for code := range s.Currencies {
		if !currency.Known(code) {
			return fmt.Errorf("currency %q has no symbol in the currency package", code)
		}
	}
	acc := map[string]*SpecAccount{}
	for i := range s.Accounts {
		a := &s.Accounts[i]
		switch {
		case !usernameRE.MatchString(a.Username):
			return fmt.Errorf("account %q: username is not valid", a.Username)
		case acc[a.Username] != nil:
			return fmt.Errorf("account %q is listed twice", a.Username)
		case a.Email != a.Username+"@"+EmailDomain:
			return fmt.Errorf("account %q: email %q is not on %s", a.Username, a.Email, EmailDomain)
		case a.Kind != "designer" && a.Kind != "shopper":
			return fmt.Errorf("account %q: kind %q", a.Username, a.Kind)
		case a.Kind == "designer" && (a.Payout == nil || !s.knows(a.Currency)):
			return fmt.Errorf("designer %q has no payout details or a currency outside the table", a.Username)
		}
		acc[a.Username] = a
	}
	designer := func(u string) bool { return acc[u] != nil && acc[u].Kind == "designer" }
	posts := map[string]*SpecPost{}
	for i := range s.Posts {
		p := &s.Posts[i]
		if posts[p.Key] != nil {
			return fmt.Errorf("post %q is listed twice", p.Key)
		}
		posts[p.Key] = p
		if len(p.ImageBriefs) == 0 {
			return fmt.Errorf("post %q has no picture brief", p.Key)
		}
		for _, c := range p.Comments {
			if acc[c.Author] == nil {
				return fmt.Errorf("post %q: comment by unknown account %q", p.Key, c.Author)
			}
		}
		if !p.Seedable() {
			continue
		}
		ok := s.knows(deref(p.Currency))
		switch {
		case !designer(*p.Designer):
			return fmt.Errorf("post %q: %q is not a designer", p.Key, *p.Designer)
		case p.TurnaroundDays == nil || p.Currency == nil || !ok:
			return fmt.Errorf("post %q: turnaround or currency is missing", p.Key)
		case *p.Currency != acc[*p.Designer].Currency:
			return fmt.Errorf("post %q: priced in %s, not its designer's %s", p.Key, *p.Currency, acc[*p.Designer].Currency)
		case p.PriceMinor != nil && *p.PriceMinor <= 0, len(p.Caption) > 500:
			return fmt.Errorf("post %q: price or caption out of range", p.Key)
		}
	}
	reels := map[string]bool{}
	for _, v := range s.Reels {
		look := posts[v.Look]
		switch {
		case reels[v.Key] || v.Key == "":
			return fmt.Errorf("reel %q is listed twice or has no key", v.Key)
		case !designer(v.Designer), look == nil, look.Designer == nil, *look.Designer != v.Designer, !look.Seedable():
			return fmt.Errorf("reel %q: designer %q or look %q is not valid", v.Key, v.Designer, v.Look)
		case v.Caption == "", len(v.Caption) > 500, v.Views <= 0, v.AgeHours <= 0:
			return fmt.Errorf("reel %q: caption, views or age out of range", v.Key)
		}
		reels[v.Key] = true
		for _, u := range append(append([]string{}, v.Likers...), v.RepostedBy...) {
			if acc[u] == nil {
				return fmt.Errorf("reel %q: unknown account %q", v.Key, u)
			}
		}
		for _, c := range v.Comments {
			if acc[c.Author] == nil {
				return fmt.Errorf("reel %q: comment by unknown account %q", v.Key, c.Author)
			}
		}
	}
	for _, f := range s.Follows {
		if acc[f.Follower] == nil || !designer(f.Designer) || f.Follower == f.Designer {
			return fmt.Errorf("follow %s -> %s is not valid", f.Follower, f.Designer)
		}
	}
	for _, l := range s.Likes {
		if posts[l.Post] == nil {
			return fmt.Errorf("likes on unknown post %q", l.Post)
		}
		for _, u := range l.Likers {
			if acc[u] == nil {
				return fmt.Errorf("post %q liked by unknown account %q", l.Post, u)
			}
		}
	}
	for _, v := range s.Saves {
		if acc[v.Account] == nil {
			return fmt.Errorf("saves by unknown account %q", v.Account)
		}
		for _, k := range v.Posts {
			if posts[k] == nil {
				return fmt.Errorf("account %q saves unknown post %q", v.Account, k)
			}
		}
	}
	seen := map[string]bool{}
	for _, m := range s.Measurements {
		want := map[string]int{"women": 18, "men": 14}[m.Template]
		switch {
		case acc[m.Account] == nil || seen[m.Account]:
			return fmt.Errorf("measurements for unknown or repeated account %q", m.Account)
		case want == 0 || len(m.Values) != want:
			return fmt.Errorf("measurements of %q: template %q has %d values, want %d", m.Account, m.Template, len(m.Values), want)
		case m.HeightCM < 100 || m.HeightCM > 230:
			return fmt.Errorf("measurements of %q: height %.0f is out of range", m.Account, m.HeightCM)
		}
		seen[m.Account] = true
	}
	keys := map[string]bool{}
	for _, o := range s.Orders {
		p := posts[o.Post]
		switch {
		case keys[o.Key], p == nil, acc[o.Shopper] == nil, !seen[o.Shopper]:
			return fmt.Errorf("order %q: duplicate, or its post, shopper or shopper's measurements are missing", o.Key)
		case !statuses[o.Status] || len(o.Events) == 0 || o.Events[len(o.Events)-1].Kind != o.Status:
			return fmt.Errorf("order %q: events do not end in status %q", o.Key, o.Status)
		case p.Designer == nil || *p.Designer != o.Designer || deref(p.Currency) != o.PostCurrency:
			return fmt.Errorf("order %q: does not match its post's designer or currency", o.Key)
		case o.Status != "requested" && o.Status != "declined" && o.QuoteMinor == nil:
			return fmt.Errorf("order %q: %s without a quote", o.Key, o.Status)
		}
		keys[o.Key] = true
	}
	return nil
}

func deref(s *string) string {
	if s == nil {
		return ""
	}
	return *s
}
