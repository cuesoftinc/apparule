// Package handler holds thin HTTP handlers: decode, call a service, encode.
package handler

import (
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/middleware"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// writeJSON encodes v with status.
func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

// writeError writes the ecosystem envelope {"error": {code, message, details}}.
func writeError(w http.ResponseWriter, status int, code, message string, details map[string]any) {
	if details == nil {
		details = map[string]any{}
	}
	writeJSON(w, status, map[string]any{"error": map[string]any{"code": code, "message": message, "details": details}})
}

// fail maps service and repository errors onto HTTP responses.
func fail(w http.ResponseWriter, r *http.Request, err error) {
	var apiErr *service.Error
	switch {
	case errors.As(err, &apiErr):
		if apiErr.RetryAfter > 0 {
			w.Header().Set("Retry-After", strconv.Itoa(max(1, int(apiErr.RetryAfter/time.Second))))
		}
		writeError(w, apiErr.Status, apiErr.Code, apiErr.Message, apiErr.Details)
	case errors.Is(err, repository.ErrNotFound):
		writeError(w, http.StatusNotFound, "not_found", "Not found", nil)
	case errors.Is(err, repository.ErrConflict):
		writeError(w, http.StatusConflict, "conflict", "That already exists", nil)
	default:
		route, path := middleware.RouteOf(r)
		slog.ErrorContext(r.Context(), "request failed", "route", route, "path", path, "error", err)
		writeError(w, http.StatusInternalServerError, "internal", "Something went wrong", nil)
	}
}

// decode reads a JSON body into v. Unknown fields are ignored: the web and
// app send the mock's shapes, which can carry presentation-only fields.
func decode(w http.ResponseWriter, r *http.Request, v any) bool {
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1<<20))
	if err := dec.Decode(v); err != nil {
		writeError(w, http.StatusUnprocessableEntity, "validation_failed", "Body must be JSON for this endpoint", nil)
		return false
	}
	return true
}

// decodeStrict is decode for the endpoints that move money: a field the
// endpoint does not read is refused, so a caller never believes a value it sent
// (a quote's currency, say) was honoured when it was dropped.
func decodeStrict(w http.ResponseWriter, r *http.Request, v any) bool {
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1<<20))
	dec.DisallowUnknownFields()
	if err := dec.Decode(v); err != nil {
		msg := "Body must be JSON for this endpoint"
		if strings.HasPrefix(err.Error(), "json: unknown field") {
			msg = "Body has a field this endpoint does not take: " + strings.TrimPrefix(err.Error(), "json: unknown field ")
		}
		writeError(w, http.StatusUnprocessableEntity, "validation_failed", msg, nil)
		return false
	}
	return true
}

// pageLimit reads ?limit= (api.md §4: default 20, max 50).
func pageLimit(r *http.Request) int {
	return service.ClampLimit(r.URL.Query().Get("limit"))
}

// paging reads ?cursor= and ?limit=.
func paging(r *http.Request) service.Paging {
	offset, anchor := service.DecodeCursor(r.URL.Query().Get("cursor"))
	if anchor.IsZero() {
		anchor = time.Now().UTC()
	}
	return service.Paging{Offset: offset, Limit: pageLimit(r), Anchor: anchor}
}

// respond writes a service result, signing every avatar key in it first.
func (h *Handlers) respond(w http.ResponseWriter, r *http.Request, status int, v any, err error) {
	if err != nil {
		fail(w, r, err)
		return
	}
	writeJSON(w, status, h.S.SignAvatars(r.Context(), v))
}

func noContent(w http.ResponseWriter, r *http.Request, err error) {
	if err != nil {
		fail(w, r, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// decodeQuiet reads a JSON body into v and reports whether it could, for the
// routes that answer 204 whatever the body says.
func decodeQuiet(r *http.Request, v any) bool {
	return json.NewDecoder(http.MaxBytesReader(nil, r.Body, 1<<20)).Decode(v) == nil
}
