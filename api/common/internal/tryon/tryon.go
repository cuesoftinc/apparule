// Package tryon is the HTTP client for the tryon worker (api/tryon): it
// fits a shopper's body to a 3D garment (POST {TRYON_URL}/v1/fit).
package tryon

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strings"
	"sync"
	"time"
)

// FitRequest is the body of POST /v1/fit.
type FitRequest struct {
	PostID        string             `json:"post_id"`
	GarmentGLBKey string             `json:"garment_glb_key"`
	Wearer        string             `json:"wearer"`
	Measures      map[string]float64 `json:"measures"`
	MeasuresHash  string             `json:"measures_hash"`
}

// FitResult is the worker's answer: Status is ready (GLBKey names the body
// wearing the garment) or processing.
type FitResult struct {
	Status string `json:"status"`
	GLBKey string `json:"glb_key,omitempty"`
}

// Client fits a body to a garment.
type Client interface {
	Fit(ctx context.Context, req FitRequest) (*FitResult, error)
}

// ErrUnavailable is any failure to get an answer from the worker.
var ErrUnavailable = errors.New("tryon worker unavailable")

// HTTP calls the worker at BaseURL.
type HTTP struct {
	BaseURL string
	Client  *http.Client
}

// NewHTTP is a client with a bounded timeout.
func NewHTTP(baseURL string) *HTTP {
	return &HTTP{BaseURL: strings.TrimRight(baseURL, "/"), Client: &http.Client{Timeout: 30 * time.Second}}
}

// Fit posts the request and reads {status, glb_key}.
func (h *HTTP) Fit(ctx context.Context, req FitRequest) (*FitResult, error) {
	body, err := json.Marshal(req)
	if err != nil {
		return nil, err
	}
	r, err := http.NewRequestWithContext(ctx, http.MethodPost, h.BaseURL+"/v1/fit", bytes.NewReader(body))
	if err != nil {
		return nil, err
	}
	r.Header.Set("Content-Type", "application/json")
	resp, err := h.Client.Do(r)
	if err != nil {
		return nil, fmt.Errorf("%w: %v", ErrUnavailable, err)
	}
	defer resp.Body.Close()
	raw, err := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	if err != nil {
		return nil, fmt.Errorf("%w: %v", ErrUnavailable, err)
	}
	if resp.StatusCode != http.StatusOK && resp.StatusCode != http.StatusAccepted {
		return nil, fmt.Errorf("%w: status %d", ErrUnavailable, resp.StatusCode)
	}
	var out FitResult
	if err := json.Unmarshal(raw, &out); err != nil {
		return nil, fmt.Errorf("%w: unreadable answer", ErrUnavailable)
	}
	switch {
	case out.Status == "ready" && out.GLBKey != "":
	case out.Status == "processing":
		out.GLBKey = ""
	default:
		return nil, fmt.Errorf("%w: unexpected answer %q", ErrUnavailable, out.Status)
	}
	return &out, nil
}

// Fake answers from a script, for tests: Answer is called per request, and
// Calls records them.
type Fake struct {
	mu     sync.Mutex
	Answer func(FitRequest) (*FitResult, error)
	calls  []FitRequest
}

// Fit records the request and returns Answer's result (ready with a key
// derived from the hash when Answer is nil).
func (f *Fake) Fit(_ context.Context, req FitRequest) (*FitResult, error) {
	f.mu.Lock()
	f.calls = append(f.calls, req)
	answer := f.Answer
	f.mu.Unlock()
	if answer == nil {
		return &FitResult{Status: "ready", GLBKey: "fit/" + req.PostID + "/" + req.MeasuresHash + ".glb"}, nil
	}
	return answer(req)
}

// Calls is every request seen so far.
func (f *Fake) Calls() []FitRequest {
	f.mu.Lock()
	defer f.mu.Unlock()
	return append([]FitRequest(nil), f.calls...)
}
