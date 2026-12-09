package handler

import "net/http"

// providersCacheControl lets a browser or proxy reuse the answer for a minute.
const providersCacheControl = "public, max-age=60"

// Providers says which sign-in methods this deployment runs:
// GET /api/v1/auth/providers answers {"google": bool, "apple": bool, "email": bool, "phone": bool}
// and nothing else. Apple is true only when the Apple routes are live, so a
// client can hide a button whose flow would answer apple_unavailable.
func (h *AuthHandler) Providers(w http.ResponseWriter, _ *http.Request) {
	w.Header().Set("Cache-Control", providersCacheControl)
	writeJSON(w, http.StatusOK, struct {
		Google bool `json:"google"`
		Apple  bool `json:"apple"`
		Email  bool `json:"email"`
		Phone  bool `json:"phone"`
	}{
		Google: h.cfg.Auth.GoogleClientID != "",
		Apple:  h.apple != nil,
		Email:  true,
		Phone:  h.svc != nil && h.svc.PhoneEnabled(),
	})
}
