package handler

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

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
