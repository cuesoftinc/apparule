package handler

import (
	"net/http"
	"net/url"
)

// providersCacheControl lets a browser or proxy reuse the answer for a minute.
const providersCacheControl = "public, max-age=60"

// Providers says which sign-in methods this deployment runs:
// GET /api/v1/auth/providers answers {"google": bool, "apple": bool, "email": bool, "phone": bool}
// plus "callback_origin", the origin (scheme and host) the Google callback
// returns to, so a web client opened on any other host can move to it before
// it starts a sign-in (the state the flow saves is kept per host). It is the
// origin of GOOGLE_REDIRECT_URI, a public address, and is left out when that
// is not a web address. Nothing else. Apple is true only when the Apple routes are live, so a
// client can hide a button whose flow would answer apple_unavailable.
func (h *AuthHandler) Providers(w http.ResponseWriter, _ *http.Request) {
	w.Header().Set("Cache-Control", providersCacheControl)
	writeJSON(w, http.StatusOK, struct {
		Google bool `json:"google"`
		Apple  bool `json:"apple"`
		Email  bool `json:"email"`
		Phone  bool `json:"phone"`
		// CallbackOrigin is where the provider callbacks land.
		CallbackOrigin string `json:"callback_origin,omitempty"`
	}{
		Google: h.cfg.Auth.GoogleClientID != "",
		Apple:  h.apple != nil,
		Email:  true,
		Phone:  h.svc != nil && h.svc.PhoneEnabled(),

		CallbackOrigin: originOf(h.cfg.Auth.GoogleRedirectURI),
	})
}

// originOf is the scheme and host of an http(s) address, or "" for anything else.
func originOf(raw string) string {
	u, err := url.Parse(raw)
	if err != nil || (u.Scheme != "https" && u.Scheme != "http") || u.Host == "" {
		return ""
	}
	return u.Scheme + "://" + u.Host
}
