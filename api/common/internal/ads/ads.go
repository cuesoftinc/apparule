// Package ads holds what the ads domain shares with the feed and the story
// tray: the Slotter seam (api.md §2.11), the single-use serve token, and the
// counters that live in Redis (data-model.md §7.7). It imports no service.
package ads

import (
	"context"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"strings"
	"time"
)

const (
	PlacementFeed  = "feed"
	PlacementStory = "story"

	EventImpression = "impression"
	EventClick      = "click"

	// Label is on every sponsored item and cannot be hidden (D77).
	Label = "Sponsored"
)

// Sponsored is one ad the feed or the tray interleaves. AfterOrganic is how
// many organic items precede it (5, then 10, ...; never among the first 3).
type Sponsored struct {
	ServeID      string     `json:"serve_id"`
	Label        string     `json:"label"`
	Advertiser   Advertiser `json:"advertiser"`
	CTA          string     `json:"cta,omitempty"`
	ExpiresAt    time.Time  `json:"expires_at"`
	Kind         string     `json:"kind"`
	CampaignID   string     `json:"-"`
	PostID       string     `json:"post_id,omitempty"`
	MediaKey     string     `json:"-"`
	MediaURL     string     `json:"media_url,omitempty"`
	Headline     string     `json:"headline,omitempty"`
	AfterOrganic int        `json:"-"`
}

type Advertiser struct {
	AccountID   string  `json:"account_id"`
	Username    string  `json:"username"`
	DisplayName string  `json:"display_name"`
	AvatarURL   *string `json:"avatar_url"`
}

// Slotter returns the sponsored items for one page of organic items. It
// fails closed: an empty slice for a viewer of 13 to 17 or with no age band,
// an advertiser's own view, a blocked pair, an unknown campaign state, or a
// Redis that cannot count (D77). The feed and the tray only interleave what
// it returns; they never decide ads.
type Slotter interface {
	Slot(ctx context.Context, viewerAccountID, placement string, organicCount int) ([]Sponsored, error)
}

// Serve is what a serve token says; the token is the only handle for events,
// hide and why (D80).
type Serve struct {
	CampaignID string `json:"c"`
	ViewerID   string `json:"v"`
	Placement  string `json:"p"`
	ExpiresAt  int64  `json:"e"`
	Nonce      string `json:"n"`
}

// HideGrace is how long after expiry the token still names its campaign for
// Hide and Why: the card can be open on screen well after its events closed.
const HideGrace = 23 * time.Hour

var ErrBadServe = errors.New("serve id is not valid")

// Signer signs and checks serve tokens: s1.<payload>.<mac>.
type Signer struct{ key []byte }

// NewSigner derives the HMAC key from secret; an empty secret makes no signer.
func NewSigner(secret []byte) *Signer {
	if len(secret) == 0 {
		return nil
	}
	sum := sha256.Sum256(append([]byte("apparule-ads-serve/v1:"), secret...))
	return &Signer{key: sum[:]}
}

func (s *Signer) Issue(campaignID, viewerID, placement string, ttl time.Duration, now time.Time) (string, Serve) {
	nonce := make([]byte, 12)
	_, _ = rand.Read(nonce)
	sv := Serve{CampaignID: campaignID, ViewerID: viewerID, Placement: placement,
		ExpiresAt: now.Add(ttl).Unix(), Nonce: hex.EncodeToString(nonce)}
	payload, _ := json.Marshal(sv) // plain struct; cannot fail
	head := "s1." + base64.RawURLEncoding.EncodeToString(payload)
	return head + "." + s.mac(head), sv
}

func (s *Signer) mac(head string) string {
	m := hmac.New(sha256.New, s.key)
	m.Write([]byte(head))
	return base64.RawURLEncoding.EncodeToString(m.Sum(nil))
}

// Parse checks the signature only; expiry is the caller's rule.
func (s *Signer) Parse(token string) (Serve, error) {
	var sv Serve
	if s == nil {
		return sv, ErrBadServe
	}
	parts := strings.Split(token, ".")
	if len(parts) != 3 || parts[0] != "s1" {
		return sv, ErrBadServe
	}
	head := parts[0] + "." + parts[1]
	if !hmac.Equal([]byte(parts[2]), []byte(s.mac(head))) {
		return sv, ErrBadServe
	}
	raw, err := base64.RawURLEncoding.DecodeString(parts[1])
	if err != nil || json.Unmarshal(raw, &sv) != nil || sv.CampaignID == "" || sv.ViewerID == "" {
		return Serve{}, ErrBadServe
	}
	return sv, nil
}

// Delta is what one flush takes out of the counters for a campaign-day-placement.
type Delta struct {
	CampaignID  string
	Placement   string
	Day         string // yyyy-mm-dd, UTC
	Impressions int64
	Clicks      int64
	Reach       int64 // distinct viewers seen so far that day, estimated
}

// Counters is the Redis side of serving and counting (data-model.md §7.7).
// Any error means "cannot count": serving fails closed and a lost count
// under-bills, never over-bills (D80).
type Counters interface {
	// Claim takes the single use of (serve id, kind); first is false when it was taken.
	Claim(ctx context.Context, serveID, kind string, ttl time.Duration) (first bool, err error)
	// Frequency adds one to the viewer's count for the campaign and day and returns the new count.
	Frequency(ctx context.Context, viewerID, campaignID, placement, day string) (int, error)
	// Count adds an impression or a click for the campaign-day-placement.
	Count(ctx context.Context, campaignID, placement, day, kind, viewerID string) error
	// Drain takes every count since the last drain; each count is taken once.
	Drain(ctx context.Context) ([]Delta, error)
	Ping(ctx context.Context) error
}

// Day is the counter day of t.
func Day(t time.Time) string { return t.UTC().Format("2006-01-02") }
