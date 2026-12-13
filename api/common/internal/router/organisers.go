package router

import (
	"net/http"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
)

// organiserRoutes are the roles, ticketing, invite, model and booking routes.
func organiserRoutes(h *handler.Handlers) map[string]http.HandlerFunc {
	return map[string]http.HandlerFunc{
		"PUT /api/v1/me/roles/{role}":                    h.SetRole(true),
		"DELETE /api/v1/me/roles/{role}":                 h.SetRole(false),
		"GET /api/v1/events/{id}/ticket-tiers":           h.TicketTiers,
		"POST /api/v1/events/{id}/ticket-tiers":          h.CreateTicketTier,
		"PATCH /api/v1/ticket-tiers/{tid}":               h.UpdateTicketTier,
		"DELETE /api/v1/ticket-tiers/{tid}":              h.DeleteTicketTier,
		"POST /api/v1/events/{id}/tickets/checkout":      h.CheckoutTickets,
		"POST /api/v1/ticket-orders/{id}/verify-payment": h.VerifyTicketPayment,
		"GET /api/v1/me/tickets":                         h.MyTickets,
		"GET /api/v1/events/{id}/sales":                  h.EventSales,
		"POST /api/v1/events/{id}/invites":               h.InviteDesigner,
		"GET /api/v1/events/{id}/invites":                h.EventInvites,
		"DELETE /api/v1/event-invites/{id}":              h.WithdrawInvite,
		"GET /api/v1/me/event-invites":                   h.MyEventInvites,
		"POST /api/v1/event-invites/{id}/accept":         h.RespondInvite(true),
		"POST /api/v1/event-invites/{id}/decline":        h.RespondInvite(false),
		"GET /api/v1/me/model-profile":                   h.MyModelProfile,
		"PUT /api/v1/me/model-profile":                   h.SaveModelProfile,
		"POST /api/v1/me/model-profile/portfolio":        h.AddPortfolioItem,
		"DELETE /api/v1/me/model-profile/portfolio/{id}": h.DeletePortfolioItem,
		"GET /api/v1/models":                             h.Models,
		"GET /api/v1/models/{username}":                  h.ModelPage,
		"GET /api/v1/models/{username}/tagged-posts":     h.ModelTaggedPosts,
		"POST /api/v1/models/{username}/bookings":        h.BookModel,
		"GET /api/v1/me/bookings":                        h.MyBookings,
		"POST /api/v1/bookings/{id}/accept":              h.RespondBooking("accept"),
		"POST /api/v1/bookings/{id}/decline":             h.RespondBooking("decline"),
		"POST /api/v1/bookings/{id}/cancel":              h.RespondBooking("cancel"),
		"PUT /api/v1/posts/{id}/model-tags":              h.SetModelTags,
		"DELETE /api/v1/posts/{id}/model-tags/me":        h.UntagModelSelf,
	}
}
