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
	"net/url"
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
	Look          *Look              `json:"look,omitempty"`
	MeasuresHash  string             `json:"measures_hash"`
}

// Look is who the fitted body is: the hair it wears (a style id and a hair colour,
// a fabric colour for a hijab or head wrap) and its skin tone, as the shopper's
// Measure body has them.
type Look struct {
	Hair       string `json:"hair"`
	HairColour string `json:"hair_colour"`
	SkinTone   string `json:"skin_tone"`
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

// ErrRefused is the worker's 422 answer: this fit failed or cannot be made (no draped garment), so asking again
// within its window gets the same answer and a later ask starts a new fit job.
var ErrRefused = errors.New("tryon worker refused the fit")

// HTTP calls the worker at BaseURL. When Token is set, each request carries
// the Google ID token it returns for the worker's URL, which the worker checks.
type HTTP struct {
	BaseURL string
	Client  *http.Client
	Token   func(ctx context.Context, audience string) (string, error)
	// Wait overrides FitWait when set.
	Wait time.Duration
}

const metadataIdentity = "http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/identity"

// NewAuthenticated is NewHTTP with this service's own identity: its ID token
// for the worker's URL, from the metadata server.
func NewAuthenticated(baseURL string) *HTTP {
	h := NewHTTP(baseURL)
	h.Token = func(ctx context.Context, audience string) (string, error) {
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, metadataIdentity+"?audience="+url.QueryEscape(audience), nil)
		if err != nil {
			return "", err
		}
		req.Header.Set("Metadata-Flavor", "Google")
		resp, err := h.Client.Do(req)
		if err != nil {
			return "", err
		}
		defer resp.Body.Close()
		raw, err := io.ReadAll(io.LimitReader(resp.Body, 64<<10))
		if err != nil || resp.StatusCode != http.StatusOK {
			return "", fmt.Errorf("metadata status %d", resp.StatusCode)
		}
		return strings.TrimSpace(string(raw)), nil
	}
	return h
}

// FitWait is how long one Fit call waits for the worker before it answers processing: the worker scales to zero and a
// cold start takes about 30 s, more than the app waits for one answer (its receive timeout is 20 s), so a request that
// outlasts it fails in the app though the fit goes on. The app asks again and the next call finds the worker up.
const FitWait = 12 * time.Second

// NewHTTP is a client with a bounded timeout.
func NewHTTP(baseURL string) *HTTP {
	return &HTTP{BaseURL: strings.TrimRight(baseURL, "/"), Client: &http.Client{Timeout: 30 * time.Second}}
}

type waitKey struct{}

// WithWait makes the Fit calls made with ctx wait at most d for the worker before answering processing, over FitWait
// and HTTP.Wait: the sweep asks with a short wait, as nobody is waiting on its answer.
func WithWait(ctx context.Context, d time.Duration) context.Context {
	return context.WithValue(ctx, waitKey{}, d)
}

// waitOf is the wait WithWait set on ctx, or 0.
func waitOf(ctx context.Context) time.Duration {
	d, _ := ctx.Value(waitKey{}).(time.Duration)
	return d
}

// Fit posts the request and reads {status, glb_key}; a worker that has not answered within FitWait (h.Wait when set,
// the WithWait of ctx over both) is answered as processing.
func (h *HTTP) Fit(ctx context.Context, req FitRequest) (*FitResult, error) {
	wait := FitWait
	if h.Wait > 0 {
		wait = h.Wait
	}
	if d := waitOf(ctx); d > 0 {
		wait = d
	}
	waited, cancel := context.WithTimeout(ctx, wait)
	defer cancel()
	out, err := h.fit(waited, req)
	if err != nil && ctx.Err() == nil && waited.Err() != nil {
		return &FitResult{Status: "processing"}, nil
	}
	return out, err
}

func (h *HTTP) fit(ctx context.Context, req FitRequest) (*FitResult, error) {
	body, err := json.Marshal(req)
	if err != nil {
		return nil, err
	}
	r, err := http.NewRequestWithContext(ctx, http.MethodPost, h.BaseURL+"/v1/fit", bytes.NewReader(body))
	if err != nil {
		return nil, err
	}
	r.Header.Set("Content-Type", "application/json")
	if h.Token != nil {
		token, err := h.Token(ctx, h.BaseURL)
		if err != nil {
			return nil, fmt.Errorf("%w: no identity token", ErrUnavailable)
		}
		r.Header.Set("Authorization", "Bearer "+token)
	}
	resp, err := h.Client.Do(r)
	if err != nil {
		return nil, fmt.Errorf("%w: %v", ErrUnavailable, err)
	}
	defer resp.Body.Close()
	raw, err := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	if err != nil {
		return nil, fmt.Errorf("%w: %v", ErrUnavailable, err)
	}
	if resp.StatusCode == http.StatusUnprocessableEntity {
		return nil, fmt.Errorf("%w: status %d", ErrRefused, resp.StatusCode)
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
