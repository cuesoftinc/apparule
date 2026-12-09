package service

import (
	"net/http"

	"github.com/cuesoftinc/apparule/api/common/internal/capability"
)

// CapabilityReport is the body of GET /api/v1/capabilities.
func (s *Services) CapabilityReport() capability.Report {
	if s == nil || s.Capabilities == nil {
		return capability.All()
	}
	return *s.Capabilities
}

// CapabilityReportFor is the report a build published through store sees
// (the StoreHeader value; empty for a browser).
func (s *Services) CapabilityReportFor(store string) capability.Report {
	var sellIn []string
	if s != nil && s.Config != nil {
		sellIn = s.Config.Capabilities.PromotionStores
	}
	return s.CapabilityReport().ForStore(store, sellIn)
}

// RequireBuyingFor is nil unless store names an app store that may not sell
// promotion, where it is the typed refusal for buy_promotion. A browser
// (empty store) is answered by the checkout's own rules.
func (s *Services) RequireBuyingFor(store string) error {
	if store == "" || s.CapabilityReportFor(store).Has(capability.BuyPromotion) {
		return nil
	}
	return CapabilityUnavailable(capability.BuyPromotion)
}

// CapabilityUnavailable is the typed refusal for a part this deployment does
// not run: 503 capability_unavailable, details.capability naming it. It is
// not retried; the capability report tells a client to hide the entry point.
func CapabilityUnavailable(n capability.Name) *Error {
	return &Error{
		Status:  http.StatusServiceUnavailable,
		Code:    "capability_unavailable",
		Message: n.Message(),
		Details: map[string]any{"capability": string(n)},
	}
}

// require is nil when n is on and the typed refusal when it is off.
func (s *Services) require(n capability.Name) error {
	if s.CapabilityReport().Has(n) {
		return nil
	}
	return CapabilityUnavailable(n)
}
