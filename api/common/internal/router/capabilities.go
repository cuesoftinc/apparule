package router

import (
	"net/http"
	"strings"

	"github.com/cuesoftinc/apparule/api/common/internal/middleware"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// Capability is what a route asks of the caller before its handler runs
// (engineering.md §2).
type Capability string

const (
	// Open is served without signing in: the anonymous reads, the parent's approval page, the client's copy page and the shop customer's consent page.
	Open Capability = "open"
	// Account is any signed-in account; the finer rule (party, host, owner) lives in the service.
	Account Capability = "account"
	// Designer needs a designer profile.
	Designer Capability = "designer"
	// Staff needs a staff account.
	Staff Capability = "staff"
)

// restricted is every route that needs more than a signed-in account and is
// refused before its handler. A route not listed is Open when
// middleware.AnonymousRead serves it and Account otherwise.
var restricted = map[string]Capability{
	"GET /api/v1/designer/banks":                             Designer,
	"GET /api/v1/designer/clients":                           Designer,
	"POST /api/v1/designer/clients":                          Designer,
	"GET /api/v1/designer/clients/{id}":                      Designer,
	"PATCH /api/v1/designer/clients/{id}":                    Designer,
	"DELETE /api/v1/designer/clients/{id}":                   Designer,
	"POST /api/v1/designer/clients/{id}/share":               Designer,
	"DELETE /api/v1/designer/clients/{id}/share":             Designer,
	"POST /api/v1/designer/clients/{id}/copy":                Designer,
	"DELETE /api/v1/designer/clients/{id}/copy":              Designer,
	"POST /api/v1/designer/clients/{id}/consent":             Designer,
	"DELETE /api/v1/designer/clients/{id}/consent":           Designer,
	"GET /api/v1/designer/cueprise-store":                    Designer,
	"PUT /api/v1/designer/cueprise-store":                    Designer,
	"DELETE /api/v1/designer/cueprise-store":                 Designer,
	"GET /api/v1/designer/earnings":                          Designer,
	"GET /api/v1/designer/garment-sketches":                  Designer,
	"POST /api/v1/designer/garment-sketches":                 Designer,
	"GET /api/v1/designer/payout-account":                    Designer,
	"POST /api/v1/designer/payout-account":                   Designer,
	"POST /api/v1/designer/payout-account/connect":           Designer,
	"POST /api/v1/designer/payout-account/connect/dashboard": Designer,
	"POST /api/v1/designer/payout-account/resolve":           Designer,
	"GET /api/v1/me/wholesale":                               Designer,
	"PUT /api/v1/me/wholesale":                               Designer,
	"PUT /api/v1/me/wholesale/looks/{post_id}":               Designer,
	"PUT /api/v1/me/press-kit":                               Designer,
	"GET /api/v1/me/ship-from":                               Designer,
	"PUT /api/v1/me/ship-from":                               Designer,
	"POST /api/v1/posts/{id}/garment-3d":                     Designer,
	"PUT /api/v1/posts/{id}/press-early-access":              Designer,
	"PUT /api/v1/posts/{id}/hidden":                          Designer,
	"PUT /api/v1/posts/{id}/try-on":                          Designer,

	"POST /api/v1/ads/audience-size":                 Designer,
	"GET /api/v1/ads/campaigns":                      Designer,
	"POST /api/v1/ads/campaigns":                     Designer,
	"PATCH /api/v1/ads/campaigns/{id}":               Designer,
	"POST /api/v1/ads/campaigns/{id}/pay":            Designer,
	"POST /api/v1/ads/campaigns/{id}/submit":         Designer,
	"POST /api/v1/ads/campaigns/{id}/verify-payment": Designer,
	"POST /api/v1/ads/estimate":                      Designer,
	"GET /api/v1/ads/rate-card":                      Designer,
	"GET /api/v1/ads/receipts":                       Designer,
	"GET /api/v1/ads/receipts/{id}":                  Designer,

	"GET /api/v1/moderation/disputes":                         Staff,
	"POST /api/v1/moderation/ads/{creative_id}/decision":      Staff,
	"POST /api/v1/moderation/live/{id}/cut":                   Staff,
	"GET /api/v1/moderation/queue":                            Staff,
	"POST /api/v1/moderation/reports/{id}/action":             Staff,
	"POST /api/v1/moderation/requests/{id}/resolve":           Staff,
	"POST /api/v1/moderation/consents/{id}/uphold":            Staff,
	"POST /api/v1/moderation/consents/{id}/void":              Staff,
	"POST /api/v1/staff/fashion-weeks":                        Staff,
	"PATCH /api/v1/staff/fashion-weeks/{id}":                  Staff,
	"PUT /api/v1/staff/fashion-weeks/{id}/pictures/{kind}":    Staff,
	"DELETE /api/v1/staff/fashion-weeks/{id}/pictures/{kind}": Staff,
	"GET /api/v1/staff/shipping-variance":                     Staff,
	"GET /api/v1/staff/verifications":                         Staff,
	"POST /api/v1/staff/verifications/{kind}/{username}":      Staff,
}

// CapabilityOf is what a route pattern asks of the caller.
func CapabilityOf(pattern string) Capability {
	if c, ok := restricted[pattern]; ok {
		return c
	}
	if openRead(pattern) {
		return Open
	}
	return Account
}

// openRead reports whether the pattern is served without a session: the
// anonymous reads of middleware.AnonymousRead, the parent's approval page, the client's copy page and the shop customer's consent page.
func openRead(pattern string) bool {
	method, path, ok := strings.Cut(pattern, " ")
	if !ok {
		return false
	}
	path = strings.NewReplacer("{id}", "x", "{username}", "x").Replace(path)
	r, err := http.NewRequest(method, path, nil)
	return err == nil && (middleware.AnonymousRead(r) || middleware.ParentConsentPath(r) || middleware.ClientCopyPath(r) || middleware.ClientConsentPath(r))
}

// refusal is the error a caller without the capability gets, in the shape the
// route's own service has always answered with.
func refusal(pattern string, c Capability) func(*repository.Principal) error {
	switch c {
	case Staff:
		return func(p *repository.Principal) error {
			if p.IsStaff {
				return nil
			}
			return &service.Error{Status: http.StatusForbidden, Code: "forbidden", Message: "This is for staff only"}
		}
	case Designer:
		return func(p *repository.Principal) error {
			if p.DesignerID != nil {
				return nil
			}
			switch {
			case strings.Contains(pattern, "/api/v1/ads/"):
				return &service.Error{Status: http.StatusForbidden, Code: "forbidden", Message: "Ads are for designer accounts",
					Details: map[string]any{"reason": "designer_required"}}
			case strings.HasSuffix(pattern, "/me/ship-from"):
				return service.ErrForbidden
			}
			return &service.Error{Status: http.StatusForbidden, Code: "designer_profile_required", Message: "Enable a designer profile first"}
		}
	}
	return nil
}
