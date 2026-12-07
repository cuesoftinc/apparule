package router

import (
	"net/http"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
)

// messagingRoutes is the messaging domain's slice of the surface (api.md §2.8,
// §2.5): the Inbox, conversations, messages, requests, members and the
// realtime ticket.
func messagingRoutes(h *handler.Handlers) map[string]http.HandlerFunc {
	return map[string]http.HandlerFunc{
		"GET /api/v1/inbox":                                                h.Inbox,
		"GET /api/v1/inbox/unread":                                         h.InboxUnread,
		"GET /api/v1/inbox/recipients":                                     h.InboxRecipients,
		"POST /api/v1/conversations":                                       h.CreateConversation,
		"GET /api/v1/conversations/{id}":                                   h.Conversation,
		"PATCH /api/v1/conversations/{id}":                                 h.PatchConversation,
		"GET /api/v1/conversations/{id}/messages":                          h.ConversationMessages,
		"POST /api/v1/conversations/{id}/messages":                         h.SendConversationMessage,
		"DELETE /api/v1/conversations/{id}/messages/{message_id}":          h.DeleteConversationMessage,
		"PUT /api/v1/conversations/{id}/messages/{message_id}/reaction":    h.ReactToMessage,
		"DELETE /api/v1/conversations/{id}/messages/{message_id}/reaction": h.ReactToMessage,
		"POST /api/v1/conversations/{id}/read":                             h.ReadConversation,
		"POST /api/v1/conversations/{id}/accept":                           h.AcceptConversation,
		"POST /api/v1/conversations/{id}/decline":                          h.DeclineConversation,
		"POST /api/v1/conversations/{id}/members":                          h.AddConversationMembers,
		"DELETE /api/v1/conversations/{id}/members/{account}":              h.RemoveConversationMember,
		"POST /api/v1/conversations/{id}/attachments/tickets":              h.ConversationAttachmentTicket,
		"POST /api/v1/realtime/ticket":                                     h.RealtimeTicket,
	}
}
