package handler

import "net/http"

// AuthProviders is the set of sign-in methods this server has configured.
type AuthProviders struct {
	Google bool `json:"google"`
	Apple  bool `json:"apple"`
	Email  bool `json:"email"`
}

// Providers answers GET /api/v1/auth/providers: which sign-in methods work on
// this server, so a client shows only controls that can finish. It reads no
// state and holds no secret.
func (h *AuthHandler) Providers(w http.ResponseWriter, _ *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	writeJSON(w, http.StatusOK, AuthProviders{
		Google: h.cfg.Auth.GoogleEnabled(),
		Apple:  h.apple != nil,
		Email:  h.cfg.Mail.CanSend(h.cfg.OnCloudRun),
	})
}
