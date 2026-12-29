// Package router maps the HTTP surface (system-design.md §7). Paths follow
// the web contract (web/src/app/api/mock/v1, web/src/models/repositories)
// under /api/v1; POST /api/v1/uploads belongs to api/uploads.
package router

import (
	"context"
	"encoding/json"
	"maps"
	"net/http"
	"strings"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/logging"
	"github.com/cuesoftinc/apparule/api/common/internal/middleware"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// Readiness reports whether the instance can serve: Postgres reachable and,
// on kafka, consumers running.
type Readiness func(ctx context.Context) error

// Routes is every route pattern the API serves behind the session, for the
// checks that sort them.
func Routes(h *handler.Handlers) []string {
	routes := apiRoutes(h)
	out := make([]string, 0, len(routes))
	for pattern := range routes {
		out = append(out, pattern)
	}
	return out
}

// ParentOpen reports whether a route stays open to a held account: one its
// Parent Approval screen needs. Every other route refuses it.
func ParentOpen(pattern string) bool { return parentOpen[pattern] }

// Internal is an extra service-to-service route, guarded by its own caller
// check: the Pub/Sub push endpoints.
type Internal struct {
	Pattern string // "POST /internal/pubsub/uploads"
	Handler http.Handler
}

func New(h *handler.Handlers, sso *handler.AuthHandler, auth func(http.Handler) http.Handler, corsOrigins []string, ready Readiness, jobs *handler.Jobs, settle *handler.Settle, internal ...Internal) http.Handler {
	api := http.NewServeMux()
	for pattern, fn := range apiRoutes(h) {
		if check := refusal(pattern, CapabilityOf(pattern)); check != nil {
			fn = h.Refusing(check, fn)
		}
		if !parentOpen[pattern] {
			fn = h.AwaitingParent(fn)
		}
		api.Handle(pattern, middleware.Route(fn))
	}

	mux := http.NewServeMux()
	root := routedMux{mux}
	root.HandleFunc("GET /health", func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte(`{"status":"healthy"}`))
	})
	root.HandleFunc("GET /version", versionHandler(logging.ServiceCommon))
	root.HandleFunc("GET /ready", func(w http.ResponseWriter, r *http.Request) {
		ctx, cancel := context.WithTimeout(r.Context(), 3*time.Second)
		defer cancel()
		w.Header().Set("Content-Type", "application/json")
		if err := ready(ctx); err != nil {
			w.WriteHeader(http.StatusServiceUnavailable)
			_, _ = w.Write([]byte(`{"status":"not_ready"}`))
			return
		}
		// The cache is reported and never fails readiness: the pages work without it.
		body := map[string]string{"status": "ready"}
		if h != nil && h.S != nil {
			if cache := h.S.Limiter.State(ctx); cache != "" {
				body["cache"] = cache
			}
		}
		_ = json.NewEncoder(w).Encode(body)
	})
	// Which optional parts this deployment runs: public, booleans only.
	root.HandleFunc("GET /api/v1/capabilities", h.Capabilities)
	// Sign-in is public: the session does not exist yet.
	if sso != nil {
		root.HandleFunc("GET /api/v1/auth/sso/google", sso.GoogleLogin)
		root.HandleFunc("GET /api/v1/auth/sso/google/callback", sso.GoogleCallback)
		root.HandleFunc("GET /api/v1/auth/sso/apple", sso.AppleLogin)
		root.HandleFunc("POST /api/v1/auth/sso/apple/callback", sso.AppleCallback)
		root.HandleFunc("POST /api/v1/auth/sso/apple/native/start", sso.AppleNativeStart)
		root.HandleFunc("POST /api/v1/auth/sso/apple/native", sso.AppleNativeFinish)
		root.HandleFunc("POST /api/v1/auth/proof/challenge", sso.ProofChallenge)
		root.HandleFunc("POST /api/v1/auth/proof/attest", sso.ProofAttest)
		root.HandleFunc("POST /api/v1/auth/email/code", sso.EmailCodeRequest)
		root.HandleFunc("POST /api/v1/auth/email/verify", sso.EmailCodeVerify)
		root.HandleFunc("POST /api/v1/auth/phone/code", sso.PhoneCodeRequest)
		root.HandleFunc("POST /api/v1/auth/phone/verify", sso.PhoneCodeVerify)
		root.HandleFunc("GET /api/v1/auth/client-address", sso.ClientAddressCheck)
		root.HandleFunc("GET /api/v1/auth/providers", sso.Providers)
		root.HandleFunc("POST /api/v1/auth/sso/exchange", sso.ExchangeSSOHandoff)
		root.HandleFunc("POST /api/v1/auth/logout", sso.Logout)
	}
	// A webhook can confirm a payment or a ticket and change what a reader may see: the read cache drops after it.
	dropCache := middleware.InvalidateReadCache(h.ReadCache())
	// A Reel's playlists carry their own signed token in the path, so a player's relative variant URL stays authorised.
	root.HandleFunc("GET /api/v1/hls/{post}/{token}/{file}", h.HLSPlaylist)
	// Paystack signs its webhooks; no user token (S-12).
	root.Handle("POST /webhooks/payments", dropCache(http.HandlerFunc(h.PaymentsWebhook)))
	// Apple signs its App Store Server Notifications (v2); no user token.
	root.Handle("POST /webhooks/apple", dropCache(http.HandlerFunc(h.AppleNotification)))
	// The carrier signs its tracking events; no user token.
	root.Handle("POST /webhooks/shipping", dropCache(http.HandlerFunc(h.ShippingWebhook)))
	root.Handle("POST /webhooks/shipping/{carrier}", dropCache(http.HandlerFunc(h.ShippingWebhook)))
	// Cloudflare Stream signs its live webhooks; the live provider checks the signature.
	root.Handle("POST /webhooks/live", dropCache(http.HandlerFunc(h.LiveWebhook)))
	// Cloud Scheduler signs an OIDC token; no user token.
	root.Handle("POST /internal/jobs/{name}", jobs.Guard(http.HandlerFunc(jobs.Handle)))
	// Cloud Scheduler's invoker and the other services' accounts; it answers
	// once common has handled what is waiting (S-14).
	if settle != nil {
		root.Handle("POST /internal/settle", settle.Guard(http.HandlerFunc(settle.Handle)))
	}
	for _, route := range internal {
		root.Handle(route.Pattern, route.Handler)
	}
	// api/realtime asks who may see a typing frame; only its own account may.
	if h.RealtimeGuard != nil {
		root.Handle("POST /internal/realtime/audience", h.RealtimeGuard(http.HandlerFunc(h.RealtimeAudience)))
		root.Handle("POST /internal/realtime/live-access", h.RealtimeGuard(http.HandlerFunc(h.RealtimeLiveAccess)))
	}
	root.Handle("/api/v1/", auth(middleware.InvalidateReadCache(h.ReadCache())(api)))

	return middleware.Chain(limitDatabaseCalls(mux), middleware.Recover, middleware.RequestID, middleware.Logger, middleware.Language, middleware.CORS(corsOrigins))
}

// limitDatabaseCalls bounds the database calls of a visitor's request, of realtime's
// questions and of a webhook, whose sender asks again. Jobs
// and pushed messages keep their own deadlines: their statements may rightly take longer.
func limitDatabaseCalls(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if strings.HasPrefix(r.URL.Path, "/api/v1/") || strings.HasPrefix(r.URL.Path, "/webhooks/") || strings.HasPrefix(r.URL.Path, "/internal/realtime/") {
			r = r.WithContext(repository.WithCallLimit(r.Context()))
		}
		next.ServeHTTP(w, r)
	})
}

// routedMux records every route it serves for the request line (middleware.Route).
type routedMux struct{ *http.ServeMux }

func (m routedMux) Handle(pattern string, h http.Handler) {
	m.ServeMux.Handle(pattern, middleware.Route(h))
}

func (m routedMux) HandleFunc(pattern string, h func(http.ResponseWriter, *http.Request)) {
	m.Handle(pattern, http.HandlerFunc(h))
}

func apiRoutes(h *handler.Handlers) map[string]http.HandlerFunc {
	routes := map[string]http.HandlerFunc{
		"GET /api/v1/me":                 h.Me,
		"PATCH /api/v1/me":               h.UpdateMe,
		"PATCH /api/v1/me/language":      h.SetLanguage,
		"GET /api/v1/me/export":          h.ExportData,
		"POST /api/v1/me/deletion":       h.RequestDeletion,
		"GET /api/v1/me/saved":           h.Saved,
		"POST /api/v1/me/devices":        h.SetDevice,
		"DELETE /api/v1/me/devices":      h.RemoveDevice,
		"GET /api/v1/consent":            h.Consent,
		"POST /api/v1/consent":           h.RecordConsent,
		"GET /api/v1/instance-requests":  h.InstanceRequests,
		"POST /api/v1/instance-requests": h.RequestInstance,

		// The vault (data-model.md §6.1) and asynchronous capture (§6.1).
		"GET /api/v1/me/body":                            h.BodyModel,
		"GET /api/v1/me/body/look":                       h.BodyLook,
		"PUT /api/v1/me/body/look":                       h.SetBodyLook,
		"GET /api/v1/me/sessions":                        h.Sessions,
		"GET /api/v1/me/order-measurements":              h.OrderMeasurements,
		"POST /api/v1/me/sessions":                       h.CreateSession,
		"GET /api/v1/sessions/{id}":                      h.Session,
		"DELETE /api/v1/sessions/{id}":                   h.DeleteSession,
		"POST /api/v1/sessions/{id}/save":                h.SaveSession,
		"POST /api/v1/sessions/{id}/poses/{pose}/ticket": h.RetakeTicket,
		"PATCH /api/v1/sessions/{id}/measurements":       h.Corrections,
		"POST /api/v1/sessions/{id}/exports":             h.ExportSession,

		// Social.
		"GET /api/v1/feed":                          h.Feed,
		"GET /api/v1/explore":                       h.Explore,
		"POST /api/v1/posts":                        h.CreatePost,
		"POST /api/v1/posts/tag-suggestions":        h.TagSuggestions,
		"GET /api/v1/posts/{id}":                    h.Post,
		"PATCH /api/v1/posts/{id}":                  h.UpdatePost,
		"DELETE /api/v1/posts/{id}":                 h.DeletePost,
		"POST /api/v1/posts/{id}/like":              h.Like(true),
		"DELETE /api/v1/posts/{id}/like":            h.Like(false),
		"POST /api/v1/posts/{id}/save":              h.Save(true),
		"DELETE /api/v1/posts/{id}/save":            h.Save(false),
		"POST /api/v1/posts/{id}/not-interested":    h.NotInterested(true),
		"DELETE /api/v1/posts/{id}/not-interested":  h.NotInterested(false),
		"GET /api/v1/posts/{id}/comments":           h.Comments,
		"POST /api/v1/posts/{id}/comments":          h.AddComment,
		"POST /api/v1/posts/{id}/share":             h.Share,
		"DELETE /api/v1/comments/{id}":              h.DeleteComment,
		"POST /api/v1/comments/{id}/like":           h.CommentLike(true),
		"DELETE /api/v1/comments/{id}/like":         h.CommentLike(false),
		"POST /api/v1/follows/{designer}":           h.Follow(true),
		"DELETE /api/v1/follows/{designer}":         h.Follow(false),
		"POST /api/v1/blocks/{account}":             h.Block(true),
		"DELETE /api/v1/blocks/{account}":           h.Block(false),
		"GET /api/v1/profiles/{username}":           h.Profile,
		"GET /api/v1/profiles/{username}/posts":     h.ProfilePosts,
		"GET /api/v1/public/index":                  h.PublicIndex,
		"GET /api/v1/profiles/{username}/followers": h.Followers,
		"GET /api/v1/profiles/{username}/following": h.Following,
		"GET /api/v1/designers":                     h.SearchDesigners,
		"GET /api/v1/designers/suggested":           h.SuggestedDesigners,
		"POST /api/v1/media/tickets":                h.StartPostMedia,
		"GET /api/v1/media/batches/{id}":            h.MediaBatch,
		"POST /api/v1/media/warm":                   h.WarmUploadGate,
		"POST /api/v1/media/appeals":                h.AskForReview,

		// Client book (R21) and measurement shares (R5).
		"GET /api/v1/designer/clients":                   h.Clients,
		"POST /api/v1/designer/clients":                  h.CreateClient,
		"GET /api/v1/designer/clients/{id}":              h.Client,
		"PATCH /api/v1/designer/clients/{id}":            h.UpdateClient,
		"DELETE /api/v1/designer/clients/{id}":           h.DeleteClient,
		"POST /api/v1/designer/clients/{id}/sessions":    h.CreateClientSession,
		"POST /api/v1/designer/clients/{id}/share":       h.RequestClientShare,
		"DELETE /api/v1/designer/clients/{id}/share":     h.StopClientShare,
		"POST /api/v1/designer/clients/{id}/copy":        h.SendClientCopy,
		"DELETE /api/v1/designer/clients/{id}/copy":      h.RevokeClientCopies,
		"POST /api/v1/designer/clients/{id}/consent":     h.AskClientConsent,
		"DELETE /api/v1/designer/clients/{id}/consent":   h.CancelClientConsent,
		"POST /api/v1/client-consent/open":               h.ClientConsentOpen,
		"POST /api/v1/client-consent/decision":           h.ClientConsentDecide,
		"POST /api/v1/client-copy/open":                  h.ClientCopyOpen,
		"POST /api/v1/client-copy/opt-out":               h.ClientCopyOptOut,
		"GET /api/v1/me/measurement-shares":              h.MyShares,
		"POST /api/v1/me/measurement-shares":             h.ShareWith,
		"POST /api/v1/me/measurement-shares/{id}/accept": h.AcceptShare,
		"DELETE /api/v1/me/measurement-shares/{id}":      h.RevokeShare,

		// Try On (docs/api.md §2.12).
		"GET /api/v1/posts/{id}/try-on":        h.TryOn,
		"PUT /api/v1/posts/{id}/try-on":        h.SetTryOnGarment,
		"PUT /api/v1/posts/{id}/try-on/choice": h.SaveTryOnChoice,

		// Post to 3D and Try On (docs/api.md §2.12).
		"POST /api/v1/posts/{id}/try-on/fit":      h.FitTryOn,
		"POST /api/v1/posts/{id}/try-on/render":   h.RenderTryOn,
		"DELETE /api/v1/posts/{id}/try-on/render": h.DeleteTryOnRender,
		"POST /api/v1/me/measure/portrait":        h.RenderPortrait,
		"GET /api/v1/me/measure/portrait":         h.Portrait,
		"DELETE /api/v1/me/measure/portrait":      h.DeletePortrait,
		"GET /api/v1/me/try-on-consent":           h.TryOnConsent,
		"PUT /api/v1/me/try-on-consent":           h.SetTryOnConsent,
		"POST /api/v1/posts/{id}/garment-3d":      h.AttachGarment3D,
		"POST /api/v1/designer/garment-sketches":  h.CreateGarmentSketch,
		"GET /api/v1/designer/garment-sketches":   h.GarmentSketches,

		// Reference data (docs/api.md §2.12).
		"GET /api/v1/countries": h.Countries,
		"GET /api/v1/fx-rates":  h.FxRates,

		// Stories and Reels (docs/api.md §2.6, §2.7).
		"POST /api/v1/stories":                    h.CreateStory,
		"GET /api/v1/stories/tray":                h.StoryTray,
		"POST /api/v1/stories/views":              h.StoryViews,
		"GET /api/v1/stories/{id}/viewers":        h.StoryViewers,
		"DELETE /api/v1/stories/{id}":             h.DeleteStory,
		"POST /api/v1/stories/{id}/reply":         h.ReplyToStory,
		"GET /api/v1/profiles/{username}/stories": h.ProfileStories,
		"GET /api/v1/profiles/{username}/reels":   h.ProfileReels,
		"GET /api/v1/reels":                       h.ForYouReels,
		"GET /api/v1/reels/following":             h.FollowingReels,
		"POST /api/v1/posts/{id}/views":           h.ReelViews,

		// Orders (order-lifecycle.md).
		"GET /api/v1/requests":                           h.Orders,
		"POST /api/v1/posts/{id}/requests":               h.CreateRequest,
		"GET /api/v1/requests/{id}":                      h.Order,
		"POST /api/v1/requests/{id}/cancel":              h.Cancel,
		"POST /api/v1/requests/{id}/quote":               h.Quote,
		"POST /api/v1/requests/{id}/decline":             h.Decline,
		"POST /api/v1/requests/{id}/status":              h.SetStatus,
		"PUT /api/v1/requests/{id}/delivery":             h.UpdateDelivery,
		"POST /api/v1/requests/{id}/shipping/quotes":     h.ShippingQuotes,
		"POST /api/v1/requests/{id}/shipping/select":     h.SelectShipping,
		"PUT /api/v1/requests/{id}/shipping/parcel":      h.SetShippingParcel,
		"PUT /api/v1/requests/{id}/shipping/customs":     h.SetShippingCustoms,
		"GET /api/v1/shipping/garments":                  h.ShippingGarments,
		"GET /api/v1/staff/shipping-variance":            h.ShippingVariance,
		"GET /api/v1/me/ship-from":                       h.ShipFrom,
		"PUT /api/v1/me/ship-from":                       h.SetShipFrom,
		"POST /api/v1/requests/{id}/pay":                 h.Pay,
		"POST /api/v1/requests/{id}/verify-payment":      h.VerifyPayment,
		"POST /api/v1/requests/{id}/confirm-delivery":    h.ConfirmDelivery,
		"POST /api/v1/requests/{id}/dispute":             h.Dispute,
		"GET /api/v1/requests/{id}/messages":             h.Messages,
		"POST /api/v1/requests/{id}/messages":            h.AddMessage,
		"POST /api/v1/requests/{id}/attachments/tickets": h.StartAttachment,

		// Reviews (R48).
		"POST /api/v1/requests/{id}/review":                h.CreateReview,
		"POST /api/v1/requests/{id}/review-photos/tickets": h.StartReviewPhoto,
		"POST /api/v1/reviews/{id}/reply":                  h.ReplyToReview,
		"GET /api/v1/profiles/{username}/reviews":          h.DesignerReviews,
		"GET /api/v1/posts/{id}/reviews":                   h.PostReviews,

		// Designer.
		"POST /api/v1/designer-profile":                          h.EnableDesigner,
		"GET /api/v1/designer/earnings":                          h.Earnings,
		"GET /api/v1/designer/payout-account":                    h.PayoutAccount,
		"POST /api/v1/designer/payout-account":                   h.SubmitPayoutAccount,
		"POST /api/v1/designer/payout-account/resolve":           h.SubmitPayoutAccount,
		"POST /api/v1/designer/payout-account/connect":           h.StartConnectOnboarding,
		"POST /api/v1/designer/payout-account/connect/dashboard": h.ConnectDashboard,
		"GET /api/v1/designer/banks":                             h.PayoutBanks,
		"GET /api/v1/designer/cueprise-store":                    h.MyCuepriseStore,
		"PUT /api/v1/designer/cueprise-store":                    h.ConnectCuepriseStore,
		"DELETE /api/v1/designer/cueprise-store":                 h.DisconnectCuepriseStore,
		"GET /api/v1/profiles/{username}/shop":                   h.Shop,

		// Notifications, trust and safety.
		"GET /api/v1/notifications":                     h.Notifications,
		"POST /api/v1/notifications/read":               h.MarkRead,
		"DELETE /api/v1/notifications/{id}":             h.DismissNotification,
		"POST /api/v1/reports":                          h.FileReport,
		"GET /api/v1/moderation/queue":                  h.ModerationQueue,
		"POST /api/v1/moderation/reports/{id}/action":   h.ActOnReport,
		"POST /api/v1/moderation/requests/{id}/resolve": h.ResolveDispute,
		"POST /api/v1/moderation/consents/{id}/uphold":  h.UpholdClientConsent,
		"POST /api/v1/moderation/consents/{id}/void":    h.VoidClientConsent,
		"GET /api/v1/moderation/disputes":               h.Disputes,

		// Designer pause (flows/designer.md §3): staff list and clear it.
		"GET /api/v1/moderation/paused-designers":                  h.PausedDesigners,
		"POST /api/v1/moderation/designers/{username}/clear-pause": h.ClearDesignerPause,

		// Live, events and fashion weeks (api.md §2.9). The event page, its
		// calendar and the fashion weeks are readable without signing in
		// (middleware.Authenticate lets those reads through).
		"GET /api/v1/live":                                        h.LiveList,
		"POST /api/v1/live":                                       h.CreateLive,
		"POST /api/v1/live/{id}/ingest":                           h.LiveIngest,
		"POST /api/v1/live/{id}/start":                            h.StartLive,
		"POST /api/v1/live/{id}/end":                              h.EndLive,
		"GET /api/v1/live/{id}":                                   h.Live,
		"GET /api/v1/live/{id}/summary":                           h.LiveSummary,
		"POST /api/v1/live/{id}/join":                             h.JoinLive,
		"GET /api/v1/live/{id}/comments":                          h.LiveComments,
		"POST /api/v1/live/{id}/comments":                         h.PostLiveComment,
		"POST /api/v1/live/{id}/pin":                              h.PinLiveComment,
		"POST /api/v1/live/{id}/reactions":                        h.LiveReact,
		"POST /api/v1/live/{id}/slow-mode":                        h.LiveSlowMode,
		"POST /api/v1/live/{id}/replay":                           h.PublishReplay,
		"PUT /api/v1/posts/{id}/hidden":                           h.SetReplayHidden,
		"POST /api/v1/moderation/live/{id}/cut":                   h.CutLive,
		"GET /api/v1/events":                                      h.Events,
		"POST /api/v1/events":                                     h.CreateEvent,
		"GET /api/v1/events/{id}":                                 h.Event, // also {id}.ics
		"PATCH /api/v1/events/{id}":                               h.UpdateEvent,
		"DELETE /api/v1/events/{id}":                              h.DeleteEvent,
		"POST /api/v1/events/{id}/rsvp":                           h.SetRsvp,
		"DELETE /api/v1/events/{id}/rsvp":                         h.ClearRsvp,
		"GET /api/v1/events/{id}/attendees":                       h.Attendees,
		"GET /api/v1/fashion-weeks":                               h.FashionWeeks,
		"GET /api/v1/fashion-weeks/{slug}":                        h.FashionWeek,
		"POST /api/v1/staff/fashion-weeks":                        h.CreateFashionWeek,
		"PATCH /api/v1/staff/fashion-weeks/{id}":                  h.UpdateFashionWeek,
		"PUT /api/v1/staff/fashion-weeks/{id}/pictures/{kind}":    h.SetFashionWeekPicture,
		"DELETE /api/v1/staff/fashion-weeks/{id}/pictures/{kind}": h.ClearFashionWeekPicture,
		// Ads (flows/ads.md, api.md §2.10).
		"GET /api/v1/ads/rate-card":                          h.AdRateCard,
		"POST /api/v1/ads/estimate":                          h.AdEstimate,
		"POST /api/v1/ads/audience-size":                     h.AdAudienceSize,
		"POST /api/v1/ads/campaigns":                         h.CreateAdCampaign,
		"GET /api/v1/ads/campaigns":                          h.AdCampaigns,
		"GET /api/v1/ads/campaigns/{id}":                     h.AdCampaign,
		"PATCH /api/v1/ads/campaigns/{id}":                   h.PatchAdCampaign,
		"DELETE /api/v1/ads/campaigns/{id}":                  h.DeleteAdCampaign,
		"POST /api/v1/ads/campaigns/{id}/submit":             h.SubmitAdCampaign,
		"POST /api/v1/ads/campaigns/{id}/pay":                h.PayAdCampaign,
		"POST /api/v1/ads/campaigns/{id}/verify-payment":     h.VerifyAdPayment,
		"GET /api/v1/ads/iap/products":                       h.AdIAPProducts,
		"GET /api/v1/ads/credit":                             h.AdCredit,
		"POST /api/v1/ads/iap/transactions":                  h.VerifyAppleTransaction,
		"POST /api/v1/ads/campaigns/{id}/pause":              h.PauseAdCampaign,
		"POST /api/v1/ads/campaigns/{id}/appeal":             h.AppealAdCampaign,
		"POST /api/v1/ads/campaigns/{id}/resume":             h.ResumeAdCampaign,
		"POST /api/v1/ads/campaigns/{id}/end":                h.EndAdCampaign,
		"POST /api/v1/ads/campaigns/{id}/cancel":             h.CancelAdCampaign,
		"GET /api/v1/ads/campaigns/{id}/report":              h.AdCampaignReport,
		"GET /api/v1/ads/receipts":                           h.AdReceipts,
		"GET /api/v1/ads/receipts/{id}":                      h.AdReceipt,
		"POST /api/v1/ads/events":                            h.AdEvents,
		"GET /api/v1/ads/preferences":                        h.AdPreferences,
		"PUT /api/v1/ads/preferences":                        h.SetAdPreferences,
		"POST /api/v1/ads/serves/{serve_id}/hide":            h.HideAd,
		"GET /api/v1/ads/serves/{serve_id}/why":              h.WhyAd,
		"POST /api/v1/moderation/ads/{creative_id}/decision": h.DecideAd,
	}
	maps.Copy(routes, messagingRoutes(h))
	maps.Copy(routes, liveScaleRoutes(h))
	maps.Copy(routes, glueRoutes(h))
	maps.Copy(routes, organiserRoutes(h))
	maps.Copy(routes, pressBuyerRoutes(h))
	maps.Copy(routes, staffMoneyRoutes(h))
	maps.Copy(routes, instanceRequestRoutes(h))
	withReadCache(h, routes)
	return routes
}
