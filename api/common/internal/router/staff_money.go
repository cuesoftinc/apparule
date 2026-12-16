package router

import (
	"net/http"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
)

// staffMoneyRoutes are the staff routes for money outcomes and disputed orders.
func staffMoneyRoutes(h *handler.Handlers) map[string]http.HandlerFunc {
	return map[string]http.HandlerFunc{
		"GET /api/v1/moderation/money":                     h.MoneyOutcomes,
		"POST /api/v1/moderation/money/{id}/resolve":       h.ResolveMoney,
		"POST /api/v1/moderation/money/{id}/resend-payout": h.ResendPayout,

		"GET /api/v1/moderation/requests/{id}":           h.StaffOrder,
		"GET /api/v1/moderation/requests/{id}/messages":  h.StaffMessages,
		"POST /api/v1/moderation/requests/{id}/messages": h.StaffPostMessage,
	}
}
