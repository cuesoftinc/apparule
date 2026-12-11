package handler

import (
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// TestFailMapsDocumentedErrors verifies that the response mapper (fail in
// respond.go) translates each documented service error into the correct
// HTTP status and stable error code in the standard envelope.
func TestFailMapsDocumentedErrors(t *testing.T) {
	tests := []struct {
		name       string
		err        error
		wantStatus int
		wantCode   string
	}{
		{
			name:       "unauthenticated",
			err:        &service.Error{Status: http.StatusUnauthorized, Code: "unauthenticated", Message: "Sign in to continue"},
			wantStatus: http.StatusUnauthorized,
			wantCode:   "unauthenticated",
		},
		{
			name:       "token_expired",
			err:        &service.Error{Status: http.StatusUnauthorized, Code: "token_expired", Message: "Your session expired; sign in again"},
			wantStatus: http.StatusUnauthorized,
			wantCode:   "token_expired",
		},
		{
			name:       "forbidden",
			err:        &service.Error{Status: http.StatusForbidden, Code: "forbidden", Message: "You can't do that"},
			wantStatus: http.StatusForbidden,
			wantCode:   "forbidden",
		},
		{
			name:       "idempotency_conflict",
			err:        &service.Error{Status: http.StatusConflict, Code: "idempotency_conflict", Message: "Idempotency key reused with a different payload"},
			wantStatus: http.StatusConflict,
			wantCode:   "idempotency_conflict",
		},
		{
			name:       "account_has_active_orders",
			err:        &service.Error{Status: http.StatusConflict, Code: "account_has_active_orders", Message: "Finish or cancel your open orders before deleting your account"},
			wantStatus: http.StatusConflict,
			wantCode:   "account_has_active_orders",
		},
		{
			name:       "snapshot_invalid",
			err:        &service.Error{Status: http.StatusUnprocessableEntity, Code: "snapshot_invalid", Message: "The selected measurement session is not usable"},
			wantStatus: http.StatusUnprocessableEntity,
			wantCode:   "snapshot_invalid",
		},
		{
			name:       "internal",
			err:        errors.New("unexpected internal failure"),
			wantStatus: http.StatusInternalServerError,
			wantCode:   "internal",
		},
		{
			name:       "repository_not_found_maps_to_404",
			err:        repository.ErrNotFound,
			wantStatus: http.StatusNotFound,
			wantCode:   "not_found",
		},
		{
			name:       "repository_conflict_maps_to_409",
			err:        repository.ErrConflict,
			wantStatus: http.StatusConflict,
			wantCode:   "conflict",
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			rec := httptest.NewRecorder()
			req := httptest.NewRequest(http.MethodGet, "/test", nil)
			fail(rec, req, tt.err)

			if rec.Code != tt.wantStatus {
				t.Fatalf("status = %d, want %d", rec.Code, tt.wantStatus)
			}

			var body map[string]any
			if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
				t.Fatalf("response body is not JSON: %v", err)
			}
			errObj, ok := body["error"].(map[string]any)
			if !ok {
				t.Fatalf("response body has no error object: %v", body)
			}
			if got := errObj["code"]; got != tt.wantCode {
				t.Fatalf("code = %q, want %q", got, tt.wantCode)
			}
		})
	}
}

// TestDecodeInvalidJSONReturnsValidationFailed verifies that a malformed
// JSON request body produces 422 validation_failed.
func TestDecodeInvalidJSONReturnsValidationFailed(t *testing.T) {
	rec := httptest.NewRecorder()
	req := httptest.NewRequest(http.MethodPost, "/test", strings.NewReader("not valid json{{"))
	req.Header.Set("Content-Type", "application/json")

	var v any
	ok := decode(rec, req, &v)
	if ok {
		t.Fatal("decode should return false for invalid JSON")
	}

	if rec.Code != http.StatusUnprocessableEntity {
		t.Fatalf("status = %d, want %d", rec.Code, http.StatusUnprocessableEntity)
	}

	var body map[string]any
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatalf("response body is not JSON: %v", err)
	}
	errObj, ok := body["error"].(map[string]any)
	if !ok {
		t.Fatalf("response body has no error object: %v", body)
	}
	if got := errObj["code"]; got != "validation_failed" {
		t.Fatalf("code = %q, want validation_failed", got)
	}
}
