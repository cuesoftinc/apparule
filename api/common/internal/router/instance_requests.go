package router

import (
	"net/http"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
)

// instanceRequestRoutes are the staff side of the cloud instance requests
// (the requester's own are GET and POST /instance-requests).
func instanceRequestRoutes(h *handler.Handlers) map[string]http.HandlerFunc {
	return map[string]http.HandlerFunc{
		"GET /api/v1/moderation/instance-requests":              h.StaffInstanceRequests,
		"POST /api/v1/moderation/instance-requests/{id}/status": h.SetInstanceRequestStatus,
	}
}
