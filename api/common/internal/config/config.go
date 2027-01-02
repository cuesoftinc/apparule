// Package config is the typed environment config (CueLABS standard: fail
// fast on missing settings). Names follow docs/system-design.md §10.3.
// Nothing else in the service reads the environment.
package config

import (
	"crypto/ed25519"
	"encoding/base64"
	"errors"
	"fmt"
	"github.com/cuesoftinc/apparule/api/common/internal/shipping"
	"log/slog"
	"net/url"
	"os"
	"slices"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/logging"
	"github.com/cuesoftinc/apparule/api/common/internal/sms"
)

// defaultRefundTermsFrom is midnight in Lagos on 25 January 2027, the day the Apparule terms change.
const defaultRefundTermsFrom = "2027-01-24T23:00:00Z"

type Config struct {
	// RefundTermsFrom (REFUND_TERMS_FROM) is the moment the terms on part refunds and Paystack's fee begin; an order paid before it keeps the
	// earlier ones. The zero time means they always apply.
	RefundTermsFrom time.Time

	Port        string
	CORSOrigins []string
	DatabaseURL string

	// BusDriver picks the message bus: DriverKafka (default; compose, Helm,
	// self-host) or DriverPubSub (hosted). Kafka and the settle half of Wake
	// are read only on DriverKafka; PubSub only on DriverPubSub.
	BusDriver string
	Kafka     Kafka
	PubSub    PubSub
	Redis     Redis
	Storage   Storage
	Wake      Wake
	// Playback serves Reel playlists from this API with signed segments.
	Playback Playback
	// LiveSigning is the Cloudflare Stream signing key common signs playback tokens with.
	LiveSigning LiveSigning

	// WebURL is where the browser lands after Google sign-in (the web app).
	WebURL string
	// WebOrigins are further first-party origins of the web app (exact scheme
	// and host) trusted like WebURL by the cookie CSRF check.
	WebOrigins []string
	// AppReturnURLs are the exact mobile return URLs sign-in may hand back to.
	AppReturnURLs []string
	Auth          Auth
	HumanProof    HumanProof
	Mail          Mail

	Ticket Ticket
	// UploadsURL is the public URL of POST /api/v1/uploads, returned with
	// every ticket so clients needn't know the routing (§7.1).
	UploadsURL string
	// RealtimeURL is the public wss URL of api/realtime, returned with every
	// ws_ticket; empty means no sockets and the app polls (api.md §2.5).
	RealtimeURL string

	Paystack Paystack
	// Shipping picks the carrier of cross-border orders; empty turns shipping quotes off.
	Shipping Shipping

	// Ads is the ads domain's settings (flows/ads.md §5, api.md §2.11).
	Ads Ads

	// Capabilities are the switches for the parts a deployment may leave out
	// (GET /api/v1/capabilities).
	Capabilities Capabilities
	// TryOn is the tryon worker (api/tryon) behind POST /posts/{id}/try-on/fit.
	TryOn TryOn
	// Tagging reads a post's pictures into its category tags (R120).
	Tagging Tagging

	Limits Limits

	// Cloud Scheduler OIDC for POST /internal/jobs/{name}: unset fails closed.
	SchedulerAudience     string
	SchedulerInvokerEmail string
	// SettleInvokerEmails are the other service accounts (uploads) that may
	// call POST /internal/settle, on top of the scheduler's.
	SettleInvokerEmails []string
	// PushInvokers are the service accounts (the Pub/Sub push subscriptions'
	// identity) that may call POST /internal/pubsub/* with an ID token for
	// SchedulerAudience. Used only with DriverPubSub.
	PushInvokers []string
	// PushConcurrency bounds the push handlers running at once in one
	// instance, so push fan-in stays inside the Postgres connection budget.
	PushConcurrency int
	// RealtimeInvokerEmail is api/realtime's service account, the only caller of
	// POST /internal/realtime/audience; unset fails the route closed.
	RealtimeInvokerEmail string

	// OnCloudRun is true where CPU is allocated only while a request runs
	// (S-14): nothing publishes or consumes in the background there.
	OnCloudRun bool
}

// Auth is Google SSO plus the API's own session: Google proves the identity,
// the API signs the session token with JWTSecret and seals handoffs with
// SessionSecret. Required by the server only (RequireAuth).
type Auth struct {
	GoogleClientID     string
	GoogleClientSecret string
	GoogleRedirectURI  string
	JWTSecret          string
	// JWTAccessTTL is the session token and cookie lifetime.
	JWTAccessTTL      time.Duration
	SessionSecret     string
	SessionCookieName string
	OAuthStateCookie  string

	// SSO start limits (per source and global), and the proxy hops trusted
	// when reading the caller's address from X-Forwarded-For.
	StartSourceRate    int
	StartGlobalRate    int
	StartSourcePending int
	StartGlobalPending int
	TrustedProxyHops   int

	// Sign in with Apple. The web flow authorizes as the Services ID
	// (AppleClientID); AppleAudiences adds native bundle ids. All of
	// ClientID, TeamID, KeyID, PrivateKey and RedirectURI are set together
	// or Apple sign-in is off. AppleAuthBaseURL points at the local test
	// issuer; it defaults to Apple.
	AppleClientID    string
	AppleTeamID      string
	AppleKeyID       string
	ApplePrivateKey  string
	AppleRedirectURI string
	AppleAuthBaseURL string
	AppleAudiences   []string

	// Email one-time codes: a code lives EmailCodeTTL and is spent by one
	// correct submission; a new request leaves the newest earlier codes valid.
	EmailCodeTTL time.Duration
	// Request limits per hour: per address, per requester (one source asking
	// for one address), per source, overall; per address over a day, and per
	// requester over a day (so one source cannot fill the address's daily cap
	// alone); and the wait before the same requester may ask again.
	EmailCodePerEmailHour     int
	EmailCodePerEmailDay      int
	EmailCodePerRequesterHour int
	EmailCodePerRequesterDay  int
	EmailCodePerSourceHour    int
	EmailCodeGlobalHour       int
	EmailCodeResendGap        time.Duration
	// Wrong guesses: a code is spent after EmailCodeMaxAttempts of them, and a
	// client binding whose codes have taken EmailCodeDailyFailures wrong guesses
	// in a day stops trying any code that already took one (a code with no wrong
	// guess yet still gets its first). Another client's guesses never count.
	EmailCodeMaxAttempts   int
	EmailCodeDailyFailures int
	// ReviewSignInFailureLimit is how many wrong guesses at a fixed-code address (REVIEW_SIGNIN_EMAIL), over all client
	// bindings in 24 hours, switch the fixed code off for the rest of the window; zero takes the default (10). Fixed-code
	// addresses send no email, so they have no per-address or per-requester request caps.
	ReviewSignInFailureLimit int
	// Verify calls per hour: a source with EmailVerifySourceHour calls that did
	// not redeem a code (counted when each call arrives) is refused until the
	// hour ends (a right code from any other source still redeems), and every
	// call counts toward EmailVerifyGlobalHour, a high circuit breaker.
	EmailVerifySourceHour int
	EmailVerifyGlobalHour int
	// ClientAddressSecret authenticates the client address the web app's /api/v1
	// proxy forwards in X-Apparule-Client; a caller that cannot sign it is read
	// from X-Forwarded-For as TrustedProxyHops says. Required on Cloud Run.
	ClientAddressSecret string
	// TrustedProxyHopsSet is whether TRUSTED_PROXY_HOPS was set at all, so a
	// deployment that never decided can be warned.
	TrustedProxyHopsSet bool
	// ReviewSignInEmail and ReviewSignInCode are the one address a store
	// reviewer signs in with and the fixed code it takes in place of an emailed
	// one (REVIEW_SIGNIN_EMAIL, REVIEW_SIGNIN_CODE; flows/auth.md "Store review
	// sign-in"). Both set, or both empty, which leaves the feature off.
	ReviewSignInEmail string
	ReviewSignInCode  string
	// ReviewSignUpEmail and ReviewSignUpCode are the one address the App Review
	// recording registers with and the fixed code it takes in place of an
	// emailed one (REVIEW_SIGNUP_EMAIL, REVIEW_SIGNUP_CODE; flows/auth.md "Store
	// review sign-up"). The account at that address can never be a designer,
	// hold payout details, sell or pay. Both set, or both empty (off).
	ReviewSignUpEmail string
	ReviewSignUpCode  string
	// TestDesignerEmail and TestDesignerCode are the one address a test designer signs in with, and the fixed code it
	// takes in place of an emailed one (TEST_DESIGNER_SIGNIN_EMAIL, TEST_DESIGNER_SIGNIN_CODE; flows/auth.md "Test
	// designer sign-in"). Both are empty in production, where the feature is refused whatever they hold.
	TestDesignerEmail string
	TestDesignerCode  string
	// Production is true when the service runs as production (logging.Env); the test designer is never on there.
	Production bool
}

// MinClientAddressSecret is the shortest CLIENT_ADDRESS_SECRET accepted on Cloud Run.
const MinClientAddressSecret = 32

// MinSessionSecret is the shortest JWT_SECRET and SESSION_SECRET accepted on Cloud Run.
const MinSessionSecret = 32

// Mail is the transactional email sender: Brevo's REST API, or a logging stub
// a local run opts into with MAIL_LOG_ONLY and that never runs on Cloud Run.
type Mail struct {
	BrevoAPIKey    string
	BrevoFromEmail string
	BrevoFromName  string
	// BrevoURL overrides Brevo's endpoint (tests).
	BrevoURL string
	// BrevoSMSSender is the name phone sign-in codes arrive from: up to 11
	// letters and digits. Some countries only deliver from a registered name.
	BrevoSMSSender string
	// BrevoSMSURL overrides Brevo's SMS endpoint (tests).
	BrevoSMSURL string
	// LogOnly logs messages, sign-in codes included, instead of sending them.
	LogOnly bool
}

// AppleEnabled reports whether Sign in with Apple is configured.
func (a Auth) AppleEnabled() bool { return a.AppleClientID != "" }

// The bus drivers BUS_DRIVER accepts.
const (
	DriverKafka  = "kafka"
	DriverPubSub = "pubsub"
)

// PubSub names the Google Pub/Sub topics: <TopicPrefix>-uploads, -requests and
// -results in Project. The runtime service account is the identity; there is
// no credential setting (PUBSUB_EMULATOR_HOST is read by the Google client).
type PubSub struct {
	Project     string
	TopicPrefix string
}

type Kafka struct {
	Brokers  []string
	Username string
	Password string
	SSLCA    string
}

// LiveSigning is CLOUDFLARE_STREAM_SIGNING_KEY_ID and CLOUDFLARE_STREAM_SIGNING_KEY_PEM
// (the key Stream's POST /stream/keys returns: its id and its base64 PEM); both empty leaves live playback unsigned.
type LiveSigning struct {
	KeyID string
	PEM   string
}

// Wake holds the base URLs of the services to settle after publishing for
// them (scale to zero, shared-messaging.md). Empty where every service
// always runs (compose, Helm).
type Wake struct {
	Segmentation string
	Commerce     string
	// Live is the live channel provider, which the live webhook is passed to.
	Live string
	// TryOn is the try on worker, which consumes the try on requests and sleeps between them.
	TryOn string
	// Media is api/media, settled after common publishes a transcode request for it.
	Media string
}

type Redis struct {
	Host     string
	Port     string
	Username string
	Password string
	TLS      bool
	DB       int

	// KeyPrefix leads every key: the Valkey ACL allows apparule:* only.
	KeyPrefix string
}

type Storage struct {
	Driver    string // gcs | s3
	Bucket    string
	Prefix    string // e.g. apparule/stg
	Endpoint  string
	AccessKey string
	SecretKey string
	UseSSL    bool
}

// Playback: API_PUBLIC_URL (https://api.apparule.com) turns on API-served playlists; CDN_HOST, CDN_KEY_NAME and
// CDN_SIGNING_KEY (base64url, 128 bit) then sign their segments for Cloud CDN, else the store signs each one.
// CDN_IMAGES=true also serves pictures under media/ from that CDN (one prefix signature per picture and its
// ladder); set it only once the CDN may fill from media/ (cuesoft-iac), else pictures take the store's URLs.
type Playback struct {
	APIURL     string
	CDNHost    string
	CDNKeyName string
	CDNKey     []byte
	CDNImages  bool
}

type Ticket struct {
	KeyID      string
	PrivateKey ed25519.PrivateKey
	TTL        time.Duration
}

// Shipping: SHIPPING_CARRIER is fake or a live carrier's name; the webhook secret signs its tracking events.
type Shipping struct {
	// Carrier is one adapter name or a comma list; the settings below are the single carrier's,
	// and With holds each named adapter's own (SHIPPING_<NAME>_API_KEY and the rest).
	Carrier       string
	With          map[string]ShippingCarrier
	WebhookSecret string
	// APIKey and APISecret are the carrier's credentials; AccountNumber is DHL Express's account, or the Terminal
	// user whose wallet pays for labels; BaseURL points an adapter at a sandbox.
	APIKey        string
	APISecret     string
	AccountNumber string
	BaseURL       string
	// WalletLowBelow (SHIPPING_WALLET_LOW_BELOW, the currency's major unit) is the label wallet balance under which
	// the hourly read logs "carrier wallet low"; unset, it warns only once the wallet is empty.
	WalletLowBelow float64
}

// Adapters is the shipping package's view of these settings, which Open and LiveSettings resolve.
func (s Shipping) Adapters() shipping.Config {
	c := shipping.Config{Carrier: s.Carrier, APIKey: s.APIKey, APISecret: s.APISecret, AccountNumber: s.AccountNumber,
		BaseURL: s.BaseURL, WebhookSecret: s.WebhookSecret, With: map[string]shipping.Credentials{}}
	for name, w := range s.With {
		c.With[name] = shipping.Credentials{APIKey: w.APIKey, APISecret: w.APISecret, AccountNumber: w.AccountNumber,
			BaseURL: w.BaseURL, WebhookSecret: w.WebhookSecret, Origins: w.Origins}
	}
	return c
}

// ShippingCarrier is one named adapter's settings; Origins is a comma list of origin countries.
type ShippingCarrier struct {
	APIKey, APISecret, AccountNumber, BaseURL, WebhookSecret string
	Origins                                                  []string
}

// Paystack: common verifies webhook signatures and hands the public key to clients for checkout (§8 "Money").
// WebhookSecrets (PAYSTACK_WEBHOOK_SECRETS, comma-separated) are the whsec_ signing secrets that verify the
// Paystack-Signature header: one, or two while a rotation overlaps. X-Paystack-Signature (HMAC of the body with
// the secret key) is accepted only while PAYSTACK_SECRET_KEY is set. APIKey is the key every API call sends:
// PAYSTACK_API_KEY (a restricted key) or, while that is unset, the secret key.
type Paystack struct {
	SecretKey      string
	APIKey         string
	PublicKey      string
	WebhookSecrets []string
}

// publicWebURL is where a person is sent back to from a payment or onboarding
// page: PUBLIC_WEB_URL, else the deployment's own web app (WEB_URL, which is
// apparule.com in production), so staging sends people back to staging.
func publicWebURL(webURL string) string {
	return strings.TrimRight(or(os.Getenv("PUBLIC_WEB_URL"), webURL), "/")
}

// Ads: which currencies Paystack takes (every other one is Stripe's, D76), whether
// Stripe checkouts exist yet (the owner's keys, C37) and where the text policy
// runs. No ModerationURL means an ad cannot be submitted: it is never approved
// unchecked.
type Ads struct {
	PaystackCurrencies []string
	Stripe             Stripe
	// AppleIAP is Apple In-App Purchase, how an iOS build pays for promotion (R109).
	AppleIAP        AppleIAP
	PublicWebURL    string
	ModerationURL   string
	CampaignsPerDay int
	EstimatesPerMin int
	EventsPerMin    int
}

// Capabilities are the deployment switches behind the capability report beyond
// MODERATION_URL and REALTIME_URL: VIDEO_UPLOADS_ENABLED (on unless false; set
// the same on api/uploads), TRANSCODER (the api/media adapter; empty means
// api/media is not deployed), LIVE_PROVIDER (empty means no live channel
// provider answers) and PROMOTION_PURCHASE_STORES (the app stores whose builds
// may buy promotion, app_store and play; empty means only the web sells it).
type Capabilities struct {
	VideoUploads    bool
	Transcoder      string
	LiveProvider    string
	PromotionStores []string
}

// Tagging is the model that tags posts: APIKey is ANTHROPIC_API_KEY (empty
// means posts are not tagged by the server and suggestions are empty) and
// Model is TAGGER_MODEL (empty means the tagging package's default).
type Tagging struct {
	APIKey string
	Model  string
	// BackfillWrite is POST_TAGS_BACKFILL=write (or requeue): the
	// post_tags_backfill job queues posts and the captures job queues a few
	// each pass; anything else only counts them.
	BackfillWrite bool
	// BackfillRequeue is POST_TAGS_BACKFILL=requeue: the post_tags_backfill
	// job first queues again the posts whose tagging left them with no
	// audience tag. The captures job never does.
	BackfillRequeue bool
}

// Enabled reports whether a model is configured.
func (t Tagging) Enabled() bool { return t.APIKey != "" }

// TryOn is the tryon worker: URL is TRYON_URL (empty means the worker is not
// deployed and Try On in 3D is off). Render is TRYON_RENDER (on turns the
// try_on_render capability on: the photo-realistic picture of the shopper in
// a look); RendersPerDay (TRYON_RENDERS_PER_DAY, 20) caps the pictures one
// account asks for in 24 hours and RendersPerPostHour (TRYON_RENDERS_PER_POST_HOUR,
// 5) the pictures it asks for of one post in an hour; portraits count in the
// day limit too, with RendersPerPortraitHour (TRYON_RENDERS_PER_PORTRAIT_HOUR, 3)
// of their own.
type TryOn struct {
	URL                    string
	Render                 string
	RendersPerDay          int
	RendersPerPostHour     int
	RendersPerPortraitHour int
	// RequeueGarments is GARMENT3D_BACKFILL_REQUEUE: "queued" makes the garment3d_backfill job also queue again every post whose garment is still queued or processing (requests the worker never answered), "failed" adds the posts whose garment failed, and "ready" adds the ready ones too, so every photo post's garment is drafted and draped again after the pipeline is fixed (the shopper's cached fits key on the garment's model, so they are redone as well).
	RequeueGarments string
}

// requeueMode reads GARMENT3D_BACKFILL_REQUEUE: queued, failed, ready or nothing.
func requeueMode(v string) string {
	switch v = strings.TrimSpace(v); v {
	case "queued", "failed", "ready":
		return v
	}
	return ""
}

// Stripe is the Stripe account behind ad payments in the currencies Paystack
// does not take (C37, L22): hosted Checkout, signed webhooks and refunds. APIBase
// is only ever set to a local emulator; empty means Stripe's own API.
type Stripe struct {
	SecretKey     string
	WebhookSecret string
	// ConnectWebhookSecret signs the endpoint that receives connected-account events (account.updated).
	ConnectWebhookSecret string
	APIBase              string
	// ConnectRecipientAgreement opens designers' Connect accounts under
	// Stripe's recipient service agreement, which cross-border payouts need
	// when the platform is in another region than the designer.
	ConnectRecipientAgreement bool
}

// AppleIAP is the App Store side of promotion: APPLE_IAP_ENABLED switches it
// on, APPLE_IAP_BUNDLE_ID (io.cuesoft.apparule) is the app whose transactions
// count and APPLE_IAP_ALLOW_SANDBOX lets Sandbox and Xcode transactions
// through (staging and TestFlight); production takes Production only.
type AppleIAP struct {
	Enabled      bool
	BundleID     string
	AllowSandbox bool
	// IssuerID, KeyID and PrivateKey are the App Store Server API (In-App
	// Purchase) key that looks a transaction up at Apple before it is credited.
	IssuerID, KeyID, PrivateKey string
}

// Enabled reports whether Stripe is switched on: the secret key (test or live)
// and the webhook signing secret are both set, as in Cueprise. Hosted Checkout
// needs no publishable key.
func (s Stripe) Enabled() bool { return s.SecretKey != "" && s.WebhookSecret != "" }

// PaystackTakes reports whether Paystack settles currency.
func (a Ads) PaystackTakes(currency string) bool {
	return slices.Contains(a.PaystackCurrencies, strings.ToUpper(currency))
}

// Limits cover request safeguards and bounded scheduled work.
type Limits struct {
	ImageMaxBytes                int64
	UploadBytesDay               int64
	CapturesPerMin               int
	CapturesPerDay               int
	SocialPerMin                 int
	PublicReadsPerMin            int // per caller address, for the reads open without signing in
	CommentsPerMin               int
	AppealsPerHour               int
	RefusalsPerHour              int           // refused uploads in an hour that pause an account's uploads
	RefusalPause                 time.Duration // how long the pause lasts
	RequestsPerDay               int
	OpenRequests                 int
	PostsPerDay                  int
	ProcessingResend             time.Duration
	ProcessingFail               time.Duration
	PaymentVerificationBatchSize int
}

// Load reads the environment; it returns every missing setting at once.
func Load() (*Config, error) {
	var missing []string
	backfill := strings.TrimSpace(os.Getenv("POST_TAGS_BACKFILL"))
	need := func(name string) string {
		v := strings.TrimSpace(os.Getenv(name))
		if v == "" {
			missing = append(missing, name)
		}
		return v
	}
	verificationBatchSize, verificationBatchErr := parsePaymentVerificationBatchSize(os.Getenv("PAYMENT_VERIFICATION_BATCH_SIZE"))
	if verificationBatchErr != nil {
		missing = append(missing, "PAYMENT_VERIFICATION_BATCH_SIZE (integer from 3 to 500)")
	}

	refundTermsFrom, err := time.Parse(time.RFC3339, or(strings.TrimSpace(os.Getenv("REFUND_TERMS_FROM")), defaultRefundTermsFrom))
	if err != nil {
		missing = append(missing, "REFUND_TERMS_FROM (a time like "+defaultRefundTermsFrom+")")
	}

	cfg := &Config{
		RefundTermsFrom: refundTermsFrom,

		Port:        or(os.Getenv("PORT"), "8080"),
		CORSOrigins: split(or(os.Getenv("CORS_ORIGINS"), "http://localhost:3000")),
		DatabaseURL: need("DATABASE_URL"),
		UploadsURL:  or(os.Getenv("UPLOADS_URL"), "/api/v1/uploads"),
		RealtimeURL: strings.TrimSpace(os.Getenv("REALTIME_URL")),

		SchedulerAudience:     strings.TrimRight(strings.TrimSpace(os.Getenv("SCHEDULER_AUDIENCE")), "/"),
		SchedulerInvokerEmail: strings.TrimSpace(os.Getenv("SCHEDULER_INVOKER_EMAIL")),
		SettleInvokerEmails:   split(os.Getenv("SETTLE_INVOKERS")),
		RealtimeInvokerEmail:  strings.TrimSpace(os.Getenv("REALTIME_INVOKER")),
		OnCloudRun:            os.Getenv("K_SERVICE") != "",
		Redis: Redis{
			Host:     os.Getenv("REDIS_HOST"),
			Port:     or(os.Getenv("REDIS_PORT"), "6379"),
			Username: os.Getenv("REDIS_USERNAME"),
			Password: os.Getenv("REDIS_PASSWORD"),
			TLS:      os.Getenv("REDIS_TLS") == "true",
			DB:       atoi(os.Getenv("REDIS_DB"), 0),

			KeyPrefix: strings.Trim(or(os.Getenv("REDIS_KEY_PREFIX"), "apparule"), ":"),
		},
		Storage: Storage{
			Driver:    or(os.Getenv("STORAGE_DRIVER"), "gcs"),
			Bucket:    need("STORAGE_BUCKET"),
			Prefix:    strings.TrimRight(need("STORAGE_PREFIX"), "/"),
			Endpoint:  os.Getenv("STORAGE_ENDPOINT"),
			AccessKey: os.Getenv("STORAGE_ACCESS_KEY"),
			SecretKey: os.Getenv("STORAGE_SECRET_KEY"),
			UseSSL:    os.Getenv("STORAGE_USE_SSL") != "false",
		},
		Playback: playbackFromEnv(),
		LiveSigning: LiveSigning{
			KeyID: strings.TrimSpace(os.Getenv("CLOUDFLARE_STREAM_SIGNING_KEY_ID")),
			PEM:   strings.TrimSpace(os.Getenv("CLOUDFLARE_STREAM_SIGNING_KEY_PEM")),
		},
		Shipping: Shipping{
			Carrier:        strings.ToLower(strings.TrimSpace(os.Getenv("SHIPPING_CARRIER"))),
			WebhookSecret:  strings.TrimSpace(os.Getenv("SHIPPING_WEBHOOK_SECRET")),
			APIKey:         strings.TrimSpace(os.Getenv("SHIPPING_API_KEY")),
			APISecret:      strings.TrimSpace(os.Getenv("SHIPPING_API_SECRET")),
			AccountNumber:  strings.TrimSpace(os.Getenv("SHIPPING_ACCOUNT_NUMBER")),
			BaseURL:        strings.TrimSpace(os.Getenv("SHIPPING_BASE_URL")),
			With:           shippingCarriers(os.Getenv("SHIPPING_CARRIER")),
			WalletLowBelow: envFloat("SHIPPING_WALLET_LOW_BELOW"),
		},
		Paystack: Paystack{
			SecretKey:      strings.TrimSpace(os.Getenv("PAYSTACK_SECRET_KEY")),
			APIKey:         or(strings.TrimSpace(os.Getenv("PAYSTACK_API_KEY")), strings.TrimSpace(os.Getenv("PAYSTACK_SECRET_KEY"))),
			PublicKey:      strings.TrimSpace(os.Getenv("PAYSTACK_PUBLIC_KEY")),
			WebhookSecrets: webhookSecrets(os.Getenv("PAYSTACK_WEBHOOK_SECRETS")),
		},
		Ads: Ads{
			PaystackCurrencies: split(strings.ToUpper(or(os.Getenv("PAYSTACK_CURRENCIES"), "NGN,GHS,KES,ZAR,XOF,USD"))),
			Stripe: Stripe{
				SecretKey:            strings.TrimSpace(os.Getenv("STRIPE_SECRET_KEY")),
				WebhookSecret:        strings.TrimSpace(os.Getenv("STRIPE_WEBHOOK_SECRET")),
				ConnectWebhookSecret: strings.TrimSpace(os.Getenv("STRIPE_CONNECT_WEBHOOK_SECRET")),
				APIBase:              strings.TrimRight(strings.TrimSpace(os.Getenv("STRIPE_API_BASE")), "/"),

				ConnectRecipientAgreement: os.Getenv("STRIPE_CONNECT_RECIPIENT_AGREEMENT") == "true",
			},
			AppleIAP: AppleIAP{
				Enabled:      strings.EqualFold(strings.TrimSpace(os.Getenv("APPLE_IAP_ENABLED")), "true"),
				BundleID:     or(strings.TrimSpace(os.Getenv("APPLE_IAP_BUNDLE_ID")), "io.cuesoft.apparule"),
				AllowSandbox: strings.EqualFold(strings.TrimSpace(os.Getenv("APPLE_IAP_ALLOW_SANDBOX")), "true"),
				IssuerID:     strings.TrimSpace(os.Getenv("APPLE_IAP_ISSUER_ID")),
				KeyID:        strings.TrimSpace(os.Getenv("APPLE_IAP_KEY_ID")),
				PrivateKey:   os.Getenv("APPLE_IAP_PRIVATE_KEY"),
			},
			ModerationURL:   strings.TrimRight(strings.TrimSpace(os.Getenv("MODERATION_URL")), "/"),
			CampaignsPerDay: 10,
			EstimatesPerMin: 60,
			EventsPerMin:    600,
		},
		Capabilities: Capabilities{
			VideoUploads:    !strings.EqualFold(strings.TrimSpace(os.Getenv("VIDEO_UPLOADS_ENABLED")), "false"),
			Transcoder:      strings.TrimSpace(os.Getenv("TRANSCODER")),
			LiveProvider:    strings.TrimSpace(os.Getenv("LIVE_PROVIDER")),
			PromotionStores: split(os.Getenv("PROMOTION_PURCHASE_STORES")),
		},
		Tagging: Tagging{
			APIKey:          strings.TrimSpace(os.Getenv("ANTHROPIC_API_KEY")),
			Model:           strings.TrimSpace(os.Getenv("TAGGER_MODEL")),
			BackfillWrite:   backfill == "write" || backfill == "requeue",
			BackfillRequeue: backfill == "requeue",
		},
		TryOn: TryOn{
			URL:                    strings.TrimRight(strings.TrimSpace(os.Getenv("TRYON_URL")), "/"),
			Render:                 strings.TrimSpace(os.Getenv("TRYON_RENDER")),
			RendersPerDay:          atoi(os.Getenv("TRYON_RENDERS_PER_DAY"), 20),
			RendersPerPostHour:     atoi(os.Getenv("TRYON_RENDERS_PER_POST_HOUR"), 5),
			RendersPerPortraitHour: atoi(os.Getenv("TRYON_RENDERS_PER_PORTRAIT_HOUR"), 3),
			RequeueGarments:        requeueMode(os.Getenv("GARMENT3D_BACKFILL_REQUEUE")),
		},
		Limits: Limits{
			ImageMaxBytes:                10 << 20, // flows/vault.md §1, pages.md B5
			UploadBytesDay:               int64(atoi(os.Getenv("UPLOAD_BYTES_PER_DAY"), 100<<20)),
			CapturesPerMin:               10,
			CapturesPerDay:               100,
			SocialPerMin:                 60,
			PublicReadsPerMin:            120,
			CommentsPerMin:               10,
			AppealsPerHour:               10,
			RefusalsPerHour:              5,
			RefusalPause:                 time.Hour,
			RequestsPerDay:               20,
			OpenRequests:                 10,
			PostsPerDay:                  20,
			ProcessingResend:             60 * time.Second,
			ProcessingFail:               180 * time.Second,
			PaymentVerificationBatchSize: verificationBatchSize,
		},
	}

	webURL := "http://localhost:3000"
	if len(cfg.CORSOrigins) > 0 {
		webURL = cfg.CORSOrigins[0]
	}
	cfg.WebURL = strings.TrimRight(or(os.Getenv("WEB_URL"), webURL), "/")
	cfg.Ads.PublicWebURL = publicWebURL(cfg.WebURL)
	webOrigins, webOriginsErr := parseWebOrigins(os.Getenv("WEB_ORIGINS"))
	if webOriginsErr != nil {
		missing = append(missing, "WEB_ORIGINS ("+webOriginsErr.Error()+")")
	}
	cfg.WebOrigins = webOrigins
	cfg.AppReturnURLs = split(or(os.Getenv("APP_RETURN_URLS"), "apparule://app"))
	cfg.Auth = Auth{
		GoogleClientID:     strings.TrimSpace(os.Getenv("GOOGLE_CLIENT_ID")),
		GoogleClientSecret: strings.TrimSpace(os.Getenv("GOOGLE_CLIENT_SECRET")),
		GoogleRedirectURI:  or(os.Getenv("GOOGLE_REDIRECT_URI"), "http://localhost:8080/api/v1/auth/sso/google/callback"),
		JWTSecret:          os.Getenv("JWT_SECRET"),
		JWTAccessTTL:       jwtAccessTTL(),
		SessionSecret:      os.Getenv("SESSION_SECRET"),
		SessionCookieName:  or(os.Getenv("SESSION_COOKIE_NAME"), "apparule_session"),
		OAuthStateCookie:   or(os.Getenv("OAUTH_STATE_COOKIE"), "apparule_oauth_state"),

		StartSourceRate:     atoi(os.Getenv("SSO_START_SOURCE_RATE_LIMIT"), 10),
		StartGlobalRate:     atoi(os.Getenv("SSO_START_GLOBAL_RATE_LIMIT"), 300),
		StartSourcePending:  atoi(os.Getenv("SSO_STATE_SOURCE_LIMIT"), 20),
		StartGlobalPending:  atoi(os.Getenv("SSO_STATE_GLOBAL_LIMIT"), 2000),
		TrustedProxyHops:    atoi(os.Getenv("TRUSTED_PROXY_HOPS"), 0),
		TrustedProxyHopsSet: trustedProxyHopsSet(),

		AppleClientID:    strings.TrimSpace(os.Getenv("APPLE_CLIENT_ID")),
		AppleTeamID:      strings.TrimSpace(os.Getenv("APPLE_TEAM_ID")),
		AppleKeyID:       strings.TrimSpace(os.Getenv("APPLE_KEY_ID")),
		ApplePrivateKey:  os.Getenv("APPLE_PRIVATE_KEY"),
		AppleRedirectURI: strings.TrimSpace(os.Getenv("APPLE_REDIRECT_URI")),
		AppleAuthBaseURL: strings.TrimRight(strings.TrimSpace(os.Getenv("APPLE_AUTH_BASE_URL")), "/"),
		AppleAudiences:   split(os.Getenv("APPLE_BUNDLE_IDS")),

		EmailCodeTTL:              10 * time.Minute,
		EmailCodePerEmailHour:     atoi(os.Getenv("EMAIL_CODE_EMAIL_HOURLY_LIMIT"), 10),
		EmailCodePerEmailDay:      atoi(os.Getenv("EMAIL_CODE_EMAIL_DAILY_LIMIT"), 30),
		EmailCodePerRequesterHour: atoi(os.Getenv("EMAIL_CODE_REQUESTER_HOURLY_LIMIT"), 3),
		EmailCodePerRequesterDay:  atoi(os.Getenv("EMAIL_CODE_REQUESTER_DAILY_LIMIT"), 6),
		EmailCodePerSourceHour:    atoi(os.Getenv("EMAIL_CODE_SOURCE_HOURLY_LIMIT"), 20),
		EmailCodeGlobalHour:       atoi(os.Getenv("EMAIL_CODE_GLOBAL_HOURLY_LIMIT"), 1000),
		EmailCodeResendGap:        time.Duration(atoi(os.Getenv("EMAIL_CODE_RESEND_SECONDS"), 30)) * time.Second,
		EmailCodeMaxAttempts:      atoi(os.Getenv("EMAIL_CODE_MAX_ATTEMPTS"), 5),
		EmailCodeDailyFailures:    atoi(os.Getenv("EMAIL_CODE_DAILY_FAILURE_LIMIT"), 20),
		ReviewSignInFailureLimit:  atoi(os.Getenv("REVIEW_SIGNIN_FAILURE_LIMIT"), 10),
		EmailVerifySourceHour:     atoi(os.Getenv("EMAIL_VERIFY_SOURCE_HOURLY_LIMIT"), 60),
		EmailVerifyGlobalHour:     atoi(os.Getenv("EMAIL_VERIFY_GLOBAL_HOURLY_LIMIT"), 30000),
		ClientAddressSecret:       strings.TrimSpace(os.Getenv("CLIENT_ADDRESS_SECRET")),
		ReviewSignInEmail:         strings.ToLower(strings.TrimSpace(os.Getenv("REVIEW_SIGNIN_EMAIL"))),
		ReviewSignInCode:          strings.TrimSpace(os.Getenv("REVIEW_SIGNIN_CODE")),
		ReviewSignUpEmail:         strings.ToLower(strings.TrimSpace(os.Getenv("REVIEW_SIGNUP_EMAIL"))),
		ReviewSignUpCode:          strings.TrimSpace(os.Getenv("REVIEW_SIGNUP_CODE")),
		TestDesignerEmail:         strings.ToLower(strings.TrimSpace(os.Getenv("TEST_DESIGNER_SIGNIN_EMAIL"))),
		TestDesignerCode:          strings.TrimSpace(os.Getenv("TEST_DESIGNER_SIGNIN_CODE")),
		Production:                logging.Env() == "production",
	}
	cfg.loadBus(need)
	cfg.HumanProof = loadHumanProof(cfg.WebURL)
	cfg.HumanProof.settle(cfg.OnCloudRun)
	cfg.Mail = Mail{
		BrevoAPIKey:    strings.TrimSpace(os.Getenv("BREVO_API_KEY")),
		BrevoFromEmail: strings.TrimSpace(os.Getenv("BREVO_FROM_EMAIL")),
		BrevoFromName:  or(os.Getenv("BREVO_FROM_NAME"), "Apparule"),
		BrevoURL:       strings.TrimSpace(os.Getenv("BREVO_API_URL")),
		BrevoSMSSender: or(strings.TrimSpace(os.Getenv("BREVO_SMS_SENDER")), "Apparule"),
		BrevoSMSURL:    strings.TrimSpace(os.Getenv("BREVO_SMS_URL")),
		LogOnly:        os.Getenv("MAIL_LOG_ONLY") == "true",
	}

	if cfg.Storage.Driver != "gcs" && cfg.Storage.Driver != "s3" {
		missing = append(missing, "STORAGE_DRIVER (gcs|s3)")
	}
	if cfg.Storage.Driver == "s3" && cfg.Storage.Endpoint == "" {
		missing = append(missing, "STORAGE_ENDPOINT")
	}

	ticket, err := parseTicketKey(need("UPLOAD_TICKET_PRIVATE_KEY"))
	if err != nil && !errors.Is(err, errEmpty) {
		missing = append(missing, "UPLOAD_TICKET_PRIVATE_KEY ("+err.Error()+")")
	}
	cfg.Ticket = ticket
	missing = append(missing, cfg.liveKeysOutsideProduction()...)

	if len(missing) > 0 {
		return nil, fmt.Errorf("missing or invalid configuration: %s", strings.Join(missing, ", "))
	}
	return cfg, nil
}

// loadBus reads the settings of the configured bus driver and no others, so
// pubsub needs no KAFKA_* and runs no settle wake.
func (cfg *Config) loadBus(need func(string) string) {
	cfg.BusDriver = or(strings.TrimSpace(os.Getenv("BUS_DRIVER")), DriverKafka)
	live := Wake{
		// Not bus settles: the live webhook and sampling sweep are forwarded to the live provider, and the daily
		// credit check asks the try on worker, on every driver.
		Live:  strings.TrimSpace(os.Getenv("WAKE_LIVE_URL")),
		TryOn: strings.TrimSpace(os.Getenv("WAKE_TRYON_URL")),
	}
	switch cfg.BusDriver {
	case DriverKafka:
		cfg.Kafka = Kafka{
			Brokers:  split(need("KAFKA_BROKERS")),
			Username: os.Getenv("KAFKA_USERNAME"),
			Password: os.Getenv("KAFKA_PASSWORD"),
			SSLCA:    os.Getenv("KAFKA_SSL_CA"),
		}
		cfg.Wake = live
		cfg.Wake.Segmentation = strings.TrimSpace(os.Getenv("WAKE_SEGMENTATION_URL"))
		cfg.Wake.Commerce = strings.TrimSpace(os.Getenv("WAKE_COMMERCE_URL"))
		cfg.Wake.Media = strings.TrimSpace(os.Getenv("WAKE_MEDIA_URL"))
	case DriverPubSub:
		cfg.Wake = live
		cfg.PubSub = PubSub{
			Project:     or(strings.TrimSpace(os.Getenv("PUBSUB_PROJECT")), strings.TrimSpace(os.Getenv("GOOGLE_CLOUD_PROJECT"))),
			TopicPrefix: or(strings.TrimSpace(os.Getenv("PUBSUB_TOPIC_PREFIX")), "apparule"),
		}
		if cfg.PubSub.Project == "" {
			need("PUBSUB_PROJECT (or GOOGLE_CLOUD_PROJECT)")
		}
		cfg.PushInvokers = split(os.Getenv("PUBSUB_PUSH_INVOKERS"))
		cfg.PushConcurrency = max(atoi(os.Getenv("PUBSUB_PUSH_CONCURRENCY"), 2), 1)
	default:
		need("BUS_DRIVER (kafka|pubsub, not " + strconv.Quote(cfg.BusDriver) + ")")
	}
}

const (
	minPaymentVerificationBatchSize = 3
	maxPaymentVerificationBatchSize = 500
)

func parsePaymentVerificationBatchSize(raw string) (int, error) {
	const fallback = 25
	if strings.TrimSpace(raw) == "" {
		return fallback, nil
	}
	n, err := strconv.Atoi(strings.TrimSpace(raw))
	if err != nil {
		return fallback, fmt.Errorf("must be an integer from %d to %d", minPaymentVerificationBatchSize, maxPaymentVerificationBatchSize)
	}
	if n < minPaymentVerificationBatchSize || n > maxPaymentVerificationBatchSize {
		return fallback, fmt.Errorf("must be an integer from %d to %d", minPaymentVerificationBatchSize, maxPaymentVerificationBatchSize)
	}
	return n, nil
}

// RequireAuth fails fast on the settings Google sign-in cannot run without.
func (c *Config) RequireAuth() error {
	var missing []string
	for name, v := range map[string]string{
		"GOOGLE_CLIENT_ID": c.Auth.GoogleClientID, "GOOGLE_CLIENT_SECRET": c.Auth.GoogleClientSecret,
		"JWT_SECRET": c.Auth.JWTSecret, "SESSION_SECRET": c.Auth.SessionSecret,
	} {
		if v == "" {
			missing = append(missing, name)
		}
	}
	sort.Strings(missing)
	if a := c.Auth; a.StartSourceRate < 1 || a.StartGlobalRate < 1 || a.StartSourcePending < 1 || a.StartGlobalPending < 1 ||
		a.StartSourceRate > a.StartGlobalRate || a.StartSourcePending > a.StartGlobalPending {
		missing = append(missing, "SSO start limits (positive, source at most global)")
	}
	if a := c.Auth; a.JWTAccessTTL <= 0 {
		missing = append(missing, "JWT_ACCESS_TTL (positive duration)")
	}
	if a := c.Auth; a.EmailCodePerEmailHour < 1 || a.EmailCodePerEmailDay < 1 || a.EmailCodePerRequesterHour < 1 ||
		a.EmailCodePerSourceHour < 1 || a.EmailCodeGlobalHour < 1 || a.EmailCodeResendGap < 0 || a.EmailCodeTTL <= 0 ||
		a.EmailCodeMaxAttempts < 1 || a.EmailCodeDailyFailures < 1 || a.EmailCodePerRequesterDay < 1 {
		missing = append(missing, "EMAIL_CODE_* limits (positive)")
	}
	if a := c.Auth; a.EmailCodePerEmailDay < a.EmailCodePerEmailHour {
		missing = append(missing, "EMAIL_CODE_EMAIL_DAILY_LIMIT (at least EMAIL_CODE_EMAIL_HOURLY_LIMIT)")
	}
	if a := c.Auth; a.EmailCodePerRequesterDay < a.EmailCodePerRequesterHour || a.EmailCodePerRequesterDay > a.EmailCodePerEmailDay {
		missing = append(missing, "EMAIL_CODE_REQUESTER_DAILY_LIMIT (from EMAIL_CODE_REQUESTER_HOURLY_LIMIT up to EMAIL_CODE_EMAIL_DAILY_LIMIT)")
	}
	if a := c.Auth; a.EmailVerifySourceHour < 1 || a.EmailVerifyGlobalHour < a.EmailVerifySourceHour {
		missing = append(missing, "EMAIL_VERIFY_* limits (positive, source at most global)")
	}
	if a := c.Auth; a.EmailCodePerRequesterHour >= a.EmailCodePerEmailHour {
		missing = append(missing, "EMAIL_CODE_REQUESTER_HOURLY_LIMIT (below EMAIL_CODE_EMAIL_HOURLY_LIMIT, so one requester cannot use up an address)")
	}
	if c.OnCloudRun && c.Auth.TrustedProxyHops < 1 {
		missing = append(missing, "TRUSTED_PROXY_HOPS (at least 1 on Cloud Run: without it every caller shares one source and the per-source sign-in limits cannot tell callers apart)")
	}
	if c.OnCloudRun {
		for _, s := range []struct{ name, value string }{{"JWT_SECRET", c.Auth.JWTSecret}, {"SESSION_SECRET", c.Auth.SessionSecret}} {
			if s.value != "" && len(s.value) < MinSessionSecret {
				missing = append(missing, fmt.Sprintf("%s (at least %d characters on Cloud Run: it signs or seals every session)", s.name, MinSessionSecret))
			}
		}
		if c.Auth.JWTSecret != "" && c.Auth.JWTSecret == c.Auth.SessionSecret {
			missing = append(missing, "JWT_SECRET and SESSION_SECRET (must differ on Cloud Run: one leaked key would then open both the session token and the sealed cookie)")
		}
	}
	if c.OnCloudRun && len(c.Auth.ClientAddressSecret) < MinClientAddressSecret {
		missing = append(missing, fmt.Sprintf("CLIENT_ADDRESS_SECRET (at least %d characters on Cloud Run: the web app signs the client address it forwards with it, and without it every web caller would share the web app's own source)", MinClientAddressSecret))
	}
	if a := c.Auth; a.AppleClientID != "" || a.AppleTeamID != "" || a.AppleKeyID != "" || a.ApplePrivateKey != "" || a.AppleRedirectURI != "" {
		for name, v := range map[string]string{
			"APPLE_CLIENT_ID": a.AppleClientID, "APPLE_TEAM_ID": a.AppleTeamID, "APPLE_KEY_ID": a.AppleKeyID,
			"APPLE_PRIVATE_KEY": a.ApplePrivateKey, "APPLE_REDIRECT_URI": a.AppleRedirectURI,
		} {
			if v == "" {
				missing = append(missing, name+" (Apple sign-in needs all five Apple settings)")
			}
		}
	}
	if c.Mail.BrevoAPIKey != "" && c.Mail.BrevoFromEmail == "" {
		missing = append(missing, "BREVO_FROM_EMAIL (needed with BREVO_API_KEY)")
	}
	if c.Mail.BrevoSMSSender != "" && !sms.ValidSender(c.Mail.BrevoSMSSender) {
		missing = append(missing, "BREVO_SMS_SENDER (at most 11 letters and digits)")
	}
	missing = append(missing, c.HumanProof.validate(c.OnCloudRun, c.Redis.Host != "")...)
	missing = append(missing, c.Auth.validateReviewSignIn()...)
	missing = append(missing, c.Auth.validateReviewSignUp()...)
	missing = append(missing, c.Auth.validateTestDesigner()...)
	if len(missing) > 0 {
		return fmt.Errorf("missing or invalid configuration: %s", strings.Join(missing, ", "))
	}
	return nil
}

// SecureCookies is true when the web app is served over https.
func (c *Config) SecureCookies() bool { return strings.HasPrefix(c.WebURL, "https://") }

// IsFirstPartyOrigin reports whether origin is the web app (WEB_URL or a
// WEB_ORIGINS entry); CORS_ORIGINS entries are not first party.
func (c *Config) IsFirstPartyOrigin(origin string) bool {
	origin = strings.TrimRight(origin, "/")
	return origin != "" && (origin == c.WebURL || slices.Contains(c.WebOrigins, origin))
}

// IsAllowedOrigin reports whether origin is a first-party or CORS origin.
func (c *Config) IsAllowedOrigin(origin string) bool {
	origin = strings.TrimRight(origin, "/")
	return c.IsFirstPartyOrigin(origin) || (origin != "" && slices.Contains(c.CORSOrigins, origin))
}

// parseWebOrigins reads WEB_ORIGINS: comma-separated exact http(s) origins,
// no wildcard, path, query or credentials.
func parseWebOrigins(raw string) ([]string, error) {
	var out []string
	for _, entry := range split(raw) {
		entry = strings.TrimRight(entry, "/")
		u, err := url.Parse(entry)
		if err != nil || (u.Scheme != "https" && u.Scheme != "http") || u.Host == "" || u.User != nil ||
			u.Path != "" || u.RawQuery != "" || u.Fragment != "" || strings.Contains(entry, "*") {
			return nil, fmt.Errorf("%q is not an exact http(s) origin", entry)
		}
		out = append(out, u.Scheme+"://"+u.Host)
	}
	return out, nil
}

// IsAppReturnURL reports whether raw is exactly one of the mobile return URLs.
func (c *Config) IsAppReturnURL(raw string) bool {
	return raw != "" && slices.Contains(c.AppReturnURLs, raw)
}

// IsAllowedRedirectURL accepts a mobile return URL or an absolute URL on an
// allowed origin.
func (c *Config) IsAllowedRedirectURL(raw string) bool {
	if c.IsAppReturnURL(raw) {
		return true
	}
	u, err := url.Parse(raw)
	if err != nil || u.Host == "" || (u.Scheme != "https" && u.Scheme != "http") || u.User != nil {
		return false
	}
	return c.IsAllowedOrigin(u.Scheme + "://" + u.Host)
}

// jwtAccessTTL reads JWT_ACCESS_TTL as a duration, falling back to the legacy
// JWT_EXPIRY_HOURS and then to 24h.
func jwtAccessTTL() time.Duration {
	if raw := strings.TrimSpace(os.Getenv("JWT_ACCESS_TTL")); raw != "" {
		d, err := time.ParseDuration(raw)
		if err != nil {
			return 0
		}
		return d
	}
	if hours := atoi(os.Getenv("JWT_EXPIRY_HOURS"), 0); hours > 0 {
		return time.Duration(hours) * time.Hour
	}
	return 24 * time.Hour
}

var errEmpty = errors.New("empty")

// parseTicketKey reads kid:<base64url 32-byte Ed25519 seed>.
func parseTicketKey(raw string) (Ticket, error) {
	if raw == "" {
		return Ticket{}, errEmpty
	}
	kid, encoded, ok := strings.Cut(raw, ":")
	seed, err := base64.RawURLEncoding.DecodeString(strings.TrimRight(encoded, "="))
	if !ok || kid == "" || err != nil || len(seed) != ed25519.SeedSize {
		return Ticket{}, errors.New("want kid:<base64url 32-byte seed>")
	}
	return Ticket{KeyID: kid, PrivateKey: ed25519.NewKeyFromSeed(seed), TTL: 5 * time.Minute}, nil
}

func or(v, fallback string) string {
	if strings.TrimSpace(v) == "" {
		return fallback
	}
	return strings.TrimSpace(v)
}

func split(v string) []string {
	var out []string
	for _, s := range strings.Split(v, ",") {
		if s = strings.TrimSpace(s); s != "" {
			out = append(out, s)
		}
	}
	return out
}

// AuthWarnings are sign-in settings that start but are probably not what the
// deployment meant. Off Cloud Run, where an unset TRUSTED_PROXY_HOPS is 0, a
// deployment behind a proxy or ingress would see every caller as the proxy.
func (c *Config) AuthWarnings() []string {
	var out []string
	if !c.OnCloudRun && !c.Auth.TrustedProxyHopsSet {
		out = append(out, "TRUSTED_PROXY_HOPS is not set, so it is 0 and the peer address is the caller: behind a proxy or ingress "+
			"every caller shares one source (one limit for all of them); set it to the number of proxies in front, or to 0 to say there are none")
	}
	return append(out, c.HumanProof.warnings()...)
}

func trustedProxyHopsSet() bool {
	v, ok := os.LookupEnv("TRUSTED_PROXY_HOPS")
	return ok && strings.TrimSpace(v) != ""
}

func atoi(v string, fallback int) int {
	if n, err := strconv.Atoi(strings.TrimSpace(v)); err == nil {
		return n
	}
	return fallback
}

func playbackFromEnv() Playback {
	p := Playback{
		APIURL:     strings.TrimRight(strings.TrimSpace(os.Getenv("API_PUBLIC_URL")), "/"),
		CDNHost:    strings.TrimSpace(os.Getenv("CDN_HOST")),
		CDNKeyName: strings.TrimSpace(os.Getenv("CDN_KEY_NAME")),
		CDNImages:  strings.EqualFold(strings.TrimSpace(os.Getenv("CDN_IMAGES")), "true"),
	}
	if raw := strings.TrimSpace(os.Getenv("CDN_SIGNING_KEY")); raw != "" {
		key, err := base64.URLEncoding.DecodeString(raw)
		if err != nil {
			key, err = base64.RawURLEncoding.DecodeString(raw)
		}
		if err != nil || len(key) != 16 {
			slog.Warn("CDN_SIGNING_KEY is not a base64url 128 bit key; segments are signed by the store", "step", "startup")
		} else {
			p.CDNKey = key
		}
	}
	return p
}

// shippingCarriers reads each named carrier's own settings: SHIPPING_<NAME>_API_KEY,
// _API_SECRET, _ACCOUNT_NUMBER, _BASE_URL, _WEBHOOK_SECRET and _ORIGINS (country codes, comma separated).
func shippingCarriers(list string) map[string]ShippingCarrier {
	out := map[string]ShippingCarrier{}
	for _, name := range strings.Split(strings.ToLower(list), ",") {
		if name = strings.TrimSpace(name); name == "" {
			continue
		}
		get := func(suffix string) string {
			return strings.TrimSpace(os.Getenv("SHIPPING_" + strings.ToUpper(name) + "_" + suffix))
		}
		c := ShippingCarrier{APIKey: get("API_KEY"), APISecret: get("API_SECRET"), AccountNumber: get("ACCOUNT_NUMBER"), BaseURL: get("BASE_URL"), WebhookSecret: get("WEBHOOK_SECRET")}
		for _, o := range strings.Split(get("ORIGINS"), ",") {
			if o = strings.ToUpper(strings.TrimSpace(o)); o != "" {
				c.Origins = append(c.Origins, o)
			}
		}
		out[name] = c
	}
	return out
}

// envFloat reads a non-negative number; unset or unreadable is 0.
func envFloat(name string) float64 {
	v, err := strconv.ParseFloat(strings.TrimSpace(os.Getenv(name)), 64)
	if err != nil || v < 0 {
		return 0
	}
	return v
}

// webhookSecrets lists the signing secrets in a comma-separated value.
func webhookSecrets(value string) []string {
	var out []string
	for _, v := range strings.Split(value, ",") {
		if v = strings.TrimSpace(v); v != "" {
			out = append(out, v)
		}
	}
	return out
}
