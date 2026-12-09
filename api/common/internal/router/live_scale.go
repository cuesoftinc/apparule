package router

import (
	"net/http"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
)

// liveScaleRoutes are the live room's access, running order, moderation and highlight routes.
func liveScaleRoutes(h *handler.Handlers) map[string]http.HandlerFunc {
	return map[string]http.HandlerFunc{
		"PATCH /api/v1/live/{id}/settings":             h.LiveSettings,
		"GET /api/v1/live/{id}/looks":                  h.LiveLooks,
		"PUT /api/v1/live/{id}/looks":                  h.SetLiveLooks,
		"POST /api/v1/live/{id}/looks/{look}/show":     h.ShowLiveLook,
		"POST /api/v1/live/{id}/comments/{cid}/hide":   h.HideLiveComment,
		"POST /api/v1/live/{id}/mutes":                 h.MuteLiveViewer,
		"DELETE /api/v1/live/{id}/mutes/{account}":     h.UnmuteLiveViewer,
		"GET /api/v1/live/{id}/highlights":             h.LiveHighlights,
		"POST /api/v1/live/{id}/highlights":            h.CreateHighlight,
		"POST /api/v1/live/{id}/highlights/{hid}/post": h.PostHighlight,
		"DELETE /api/v1/live/{id}/highlights/{hid}":    h.DiscardHighlight,
	}
}
