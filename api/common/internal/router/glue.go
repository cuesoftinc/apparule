package router

import (
	"net/http"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
)

// glueRoutes are the safety-feed-glue routes that are new (docs/social-contract.md §2).
func glueRoutes(h *handler.Handlers) map[string]http.HandlerFunc {
	return map[string]http.HandlerFunc{
		"PUT /api/v1/me/age-band":                 h.SetAgeBand,
		"POST /api/v1/me/parent-consent":          h.RequestParentConsent,
		"GET /api/v1/parent-consent/{token}":      h.ParentConsentLink,
		"POST /api/v1/parent-consent/{token}":     h.DecideParentConsent,
		"GET /api/v1/profiles/{username}/tagged":  h.Tagged,
		"DELETE /api/v1/posts/{id}/tags/me":       h.UntagSelf,
		"GET /api/v1/me/under-review":             h.UnderReview,
		"GET /api/v1/me/under-review/{id}":        h.UnderReviewItem,
		"POST /api/v1/me/restriction/review":      h.AskRestrictionReview,
		"GET /api/v1/blocks":                      h.Blocks,
		"POST /api/v1/posts/{id}/repost":          h.Repost(true),
		"DELETE /api/v1/posts/{id}/repost":        h.Repost(false),
		"GET /api/v1/profiles/{username}/reposts": h.Reposts,
	}
}
