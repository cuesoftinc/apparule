// Package service holds the CRUD rules: authorization, lookups, writes and
// hand-offs (system-design.md §4). Every decision about images belongs to
// segmentation and every money decision to commerce; services here store
// what they return.
package service

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"log/slog"
	"net/http"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/capability"
	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/hls"
	"github.com/cuesoftinc/apparule/api/common/internal/iap"
	"github.com/cuesoftinc/apparule/api/common/internal/liveprovider"
	"github.com/cuesoftinc/apparule/api/common/internal/mail"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/readcache"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/shipping"
	"github.com/cuesoftinc/apparule/api/common/internal/sms"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
	"github.com/cuesoftinc/apparule/api/common/internal/tagging"
	"github.com/cuesoftinc/apparule/api/common/internal/ticket"
	"github.com/cuesoftinc/apparule/api/common/internal/tryon"
	"github.com/cuesoftinc/apparule/api/common/internal/wake"
)

// Error is a client-facing error with a stable code (engineering.md §1).
type Error struct {
	Status     int
	Code       string
	Message    string
	Details    map[string]any
	RetryAfter time.Duration
}

func (e *Error) Error() string { return fmt.Sprintf("%d %s: %s", e.Status, e.Code, e.Message) }

func newErr(status int, code, message string) *Error {
	return &Error{Status: status, Code: code, Message: message}
}

var (
	ErrForbidden = newErr(http.StatusForbidden, "forbidden", "You can't do that")
	ErrNotFound  = newErr(http.StatusNotFound, "not_found", "Not found")
)

func invalid(message string) *Error {
	return newErr(http.StatusUnprocessableEntity, "validation_failed", message)
}

func conflict(code, message string) *Error { return newErr(http.StatusConflict, code, message) }

func rateLimited(wait time.Duration, message string) *Error {
	return &Error{Status: http.StatusTooManyRequests, Code: "rate_limited", Message: message, RetryAfter: wait}
}

// Principal is the authenticated caller.
type Principal = repository.Principal

// Services is every domain service, sharing one set of dependencies.
type Services struct {
	// fanouts maps a running transaction of `as` to what it reached among non-followers (messaging_fanout.go).
	fanouts sync.Map
	DB      *repository.DB
	Store   storage.Store
	// HLS serves Reel playlists with signed segments; nil keeps a single signed URL of the master.
	HLS *hls.Gateway
	// ImageCDN serves pictures under media/ from Cloud CDN when it is enabled
	// (CDN_IMAGES); otherwise the store signs each one.
	ImageCDN storage.CDN
	Tickets  *ticket.Signer
	Limiter  *ratelimit.Limiter
	// ReadCache is the Valkey read cache for the hot reads (N280); nil where Valkey is off.
	ReadCache *readcache.Cache
	Config    *config.Config
	// Mailer sends the sign-in code; nil where no sender is configured.
	Mailer mail.Sender
	// SMS texts the phone sign-in code; nil until a provider is chosen.
	SMS sms.Sender
	// Apple revokes Apple authorizations on account deletion; nil where Apple
	// sign-in is off.
	Apple AppleRevoker
	// Pings sends the realtime pointer after a message; nil where there is no Redis.
	Pings Pinger
	// Presence counts live viewers and carries pings to api/realtime; nil uses a
	// process-local one (no Redis).
	Presence Presence
	// SettleLive applies the live provider's answers waiting on the results lane, within a few seconds; nil
	// where the consumers run on their own.
	SettleLive func(ctx context.Context)
	// Slotter is the ads domain's feed seam; nil serves no sponsored cards.
	Slotter Slotter
	// ServeCampaign turns an ad's serve id into its campaign id for a report;
	// nil accepts campaign and creative ids only.
	ServeCampaign func(ctx context.Context, viewerID, serveID string) (string, error)
	Now           func() time.Time
	// PaystackHTTPClient and PaystackBaseURL allow deterministic provider
	// tests; production uses the bounded default client and official API URL.
	PaystackHTTPClient *http.Client
	PaystackBaseURL    string
	// Tagger reads a post's pictures into its category tags (R120); nil means none are suggested or added.
	Tagger *tagging.Tagger
	// Shipping is the carrier seam of cross-border orders; nil means shipping quotes are off.
	Shipping shipping.Carrier
	// Connect is the Stripe Connect seam of designer payouts; nil uses Stripe's own API.
	Connect ConnectAPI
	// StripeHTTPClient is the same seam for Stripe.
	StripeHTTPClient *http.Client
	// IAPVerifier checks Apple's signed transactions; nil builds the production
	// one from the AppleIAP settings.
	IAPVerifier *iap.Verifier
	// IAPLookup reads a transaction's current state from Apple; nil builds it
	// from the App Store Server API key in the config.
	IAPLookup iap.Lookup
	// Ads is the ads domain's outside parts (counters, serve tokens, text policy).
	Ads AdsDeps
	// Capabilities says which optional parts this deployment runs; nil means
	// every part is on (tests, fakes), and app.New always sets it.
	Capabilities *capability.Report
	// TryOnFitter fits a shopper's body to a 3D garment; nil where TRYON_URL is
	// not set (POST /posts/{id}/try-on/fit then answers capability_unavailable).
	TryOnFitter tryon.Client

	// Cueprise reads a connected Cueprise store; nil uses its public HTTP API.
	Cueprise CuepriseClient

	// LiveWebhook passes the channel provider's webhook (raw body and signature) to the live provider service;
	// nil where there is none.
	LiveWebhook func(ctx context.Context, body []byte, auth http.Header) (*wake.Answer, error)
	// LiveSweep asks the live provider to sample one window of every connected stream and waits for it (POST
	// /internal/live/sweep); nil where there is no provider.
	LiveSweep func(ctx context.Context) error
	// TryOnCredits asks the try on worker to read the photo render provider's balance and log it (POST /internal/credits);
	// nil where there is no worker to wake.
	TryOnCredits func(ctx context.Context) error
	// LiveSigner signs Cloudflare Stream playback tokens; nil leaves live playback unsigned.
	LiveSigner *liveprovider.Signer
	// LiveTickets decides who enters a ticketed live room; nil reads the ticket table.
	LiveTickets TicketGate
	// LiveLoad sets where a live room starts to degrade; zero values use the defaults.
	LiveLoad LiveLoadPolicy
	// joins spreads a surge of viewers joining one room.
	joins joinBuckets

	// pace is how long sign-in emails take to send, which a review code
	// request waits out (review_signin.go).
	pace sendPace
	// banks keeps the provider's payout bank lists for a few hours.
	banks bankCache
}

// mediaTTL is how long a signed image URL stays valid.
const mediaTTL = time.Hour

// mediaURL signs post images: every object is private (system-design.md I-8).
func (s *Services) mediaURL(ctx context.Context) func(string) string {
	return func(key string) string {
		// The local seed stores public avatar URLs where a key goes.
		if strings.HasPrefix(key, "http://") || strings.HasPrefix(key, "https://") {
			return key
		}
		if u, ok := s.cdnPicture(key, key); ok {
			return u
		}
		u, err := s.Store.SignedURL(ctx, key, mediaTTL)
		if err != nil {
			slog.WarnContext(ctx, "media url not signed", "key", key, "error", err)
			return ""
		}
		return u
	}
}

// signPosts signs the image keys a post read left in PostMedia.URL, and the
// ladder beside each; it runs after the transaction closes.
func (s *Services) signPosts(ctx context.Context, posts []model.Post) {
	var media []*model.PostMedia
	for i := range posts {
		for j := range posts[i].Media {
			media = append(media, &posts[i].Media[j])
		}
	}
	s.signPostMedia(ctx, media)
}

// dropUnreferenced deletes copies a failed transaction left behind, except the
// ones a row now points at (a commit whose answer was lost, or a concurrent
// request that saved the same object). Objects it cannot check are kept for
// the retention sweep.
func (s *Services) dropUnreferenced(ctx context.Context, keys ...string) {
	if len(keys) == 0 {
		return
	}
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 10*time.Second)
	defer cancel()
	var held map[string]bool
	if err := s.DB.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		held, err = repository.ReferencedKeys(ctx, tx, keys)
		return err
	}); err != nil {
		slog.WarnContext(ctx, "copies kept: could not check what references them", "error", err)
		return
	}
	for _, k := range keys {
		if !held[k] {
			_ = s.Store.Delete(ctx, k)
		}
	}
}

// thumb signs an optional image key.
func (s *Services) thumb(ctx context.Context, key *string) *string {
	if key == nil || *key == "" {
		return nil
	}
	u := s.mediaURL(ctx)(*key)
	return &u
}

// orderOut signs the order's frozen post image for the response.
func (s *Services) orderOut(ctx context.Context, o *repository.OrderRow) *model.Order {
	if o.PostThumbKey != "" {
		o.Post.ThumbURL = s.mediaURL(ctx)(o.PostThumbKey)
	}
	o.RefundOpen = refundOpen(o)
	o.FeeRefunded = o.Status == "quoted" && s.now().Before(s.Config.RefundTermsFrom)
	unmarked := markPlaced(&o.Snapshot.Values)
	o.Snapshot.Values.ConfirmBeforeCut = unmarked && slices.Contains(beforeShipping, o.Status)
	if sh := o.Shipping; sh != nil {
		sh.LabelURL, sh.InvoiceURL = s.documentLink(ctx, sh.LabelURL), s.documentLink(ctx, sh.InvoiceURL)
	}
	if o.Status == "shipped" {
		if start := ReleaseClockStart(o.ShippedAt, o.CarrierDeliveredAt); start != nil {
			at := start.Add(AutoReleaseAfter)
			o.AutoReleaseAt = &at
		}
	}
	return &o.Order
}

// reportOut signs the report preview's image for the response.
func (s *Services) reportOut(ctx context.Context, r *model.Report) *model.Report {
	if r != nil {
		r.SubjectPreview.ThumbURL = s.thumb(ctx, r.SubjectPreview.ThumbKey)
	}
	return r
}

// as runs fn as the caller (row-level security on).
func (s *Services) as(ctx context.Context, p *Principal, fn func(pgx.Tx) error) error {
	fan := &fanout{targets: map[string]bool{}}
	err := s.DB.AsAccount(ctx, p.AccountID, func(tx pgx.Tx) error {
		s.fanouts.Store(tx, fan)
		defer s.fanouts.Delete(tx)
		return fn(tx)
	})
	// Whatever the outcome, and even when the request was cancelled, what the call reached or tried is counted.
	s.flushFanout(ctx, p, fan)
	return err
}

// take applies rate-limit rules for the caller.
func (s *Services) take(ctx context.Context, p *Principal, rules ...ratelimit.Rule) error {
	if ok, wait := s.Limiter.Take(ctx, p.AccountID, 1, rules...); !ok {
		return rateLimited(wait, "Too many requests; try again shortly")
	}
	return nil
}

// active blocks social and commerce actions for accounts on their way out
// (flows/auth.md §4).
func active(p *Principal) error {
	if p.DeletionPending {
		return newErr(http.StatusForbidden, "account_disabled", "This account is being deleted")
	}
	return nil
}

// Idempotent replays a stored response for (scope, key) or runs fn and
// stores its result (api.md §4). Same key with a different payload is 409.
func Idempotent[T any](ctx context.Context, s *Services, p *Principal, scope, key string, payload any, fn func() (T, error)) (T, error) {
	var zero T
	if key == "" {
		return fn()
	}
	raw, _ := json.Marshal(payload)
	sum := sha256.Sum256(raw)
	hash := hex.EncodeToString(sum[:])
	var replay *repository.Replay
	if err := s.as(ctx, p, func(tx pgx.Tx) error {
		var err error
		replay, err = repository.FindIdempotent(ctx, tx, p.AccountID, scope, key)
		return err
	}); err != nil {
		return zero, err
	}
	if replay != nil {
		if replay.PayloadHash != hash {
			return zero, conflict("idempotency_conflict", "Idempotency key reused with a different payload")
		}
		var out T
		return out, json.Unmarshal(replay.Response, &out)
	}
	out, err := fn()
	if err != nil {
		return zero, err
	}
	// A concurrent duplicate loses on the primary key and still returns its
	// own (identical) result.
	_ = s.as(ctx, p, func(tx pgx.Tx) error {
		return repository.SaveIdempotent(ctx, tx, p.AccountID, scope, key, hash, http.StatusOK, out)
	})
	return out, nil
}

// Page sizes (api.md §4): default 20, max 50.
const (
	DefaultPageLimit = 20
	MaxPageLimit     = 50
)

// ClampN returns the default for a missing or non-positive size and the
// maximum for an oversized one.
func ClampN(n int) int {
	if n <= 0 {
		return DefaultPageLimit
	}
	return min(n, MaxPageLimit)
}

// ClampLimit reads a ?limit= value through ClampN.
func ClampLimit(raw string) int {
	n, _ := strconv.Atoi(raw)
	return ClampN(n)
}

// Paging reads ?cursor= and ?limit=. The cursor is an opaque offset for
// unranked lists.
type Paging struct {
	Offset int
	Limit  int
	// Anchor is when the scroll began: a newest-first list drops rows made
	// after it, so an insert mid-scroll never shifts a later page. Zero
	// means no bound.
	Anchor time.Time
}

func page[T any](items []T, p Paging) (out struct {
	Items      []T     `json:"items"`
	NextCursor *string `json:"next_cursor"`
}) {
	if items == nil {
		items = []T{}
	}
	if len(items) > p.Limit {
		items = items[:p.Limit]
		next := encodeCursor(p.Offset+p.Limit, p.Anchor)
		out.NextCursor = &next
	}
	out.Items = items
	return out
}

// Constructors for the handler tests, which cannot reach the unexported ones.

func NewValidationError(message string) *Error { return invalid(message) }

func NewRateLimitError(wait time.Duration) *Error { return rateLimited(wait, "Too many requests") }

func NewUnavailableError() *Error {
	return newErr(http.StatusServiceUnavailable, "email_unavailable", "Email sign-in is not available right now")
}
