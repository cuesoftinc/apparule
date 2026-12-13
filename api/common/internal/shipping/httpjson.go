package shipping

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"regexp"
	"time"
)

// apiError is a carrier's refusal, with the status it came with.
type apiError struct {
	Status int
	Body   string
}

func (e *apiError) Error() string {
	return fmt.Sprintf("shipping: carrier answered %d: %s", e.Status, e.Body)
}

func (e *apiError) Unwrap() error { return ErrUnavailable }

var defaultClient = &http.Client{Timeout: 20 * time.Second}

// doJSON sends a JSON request and decodes a JSON answer. A non-2xx answer is an
// *apiError carrying a bounded copy of the body.
func doJSON(ctx context.Context, c *http.Client, method, url string, headers map[string]string, in, out any) error {
	var body io.Reader
	if in != nil {
		raw, err := json.Marshal(in)
		if err != nil {
			return err
		}
		body = bytes.NewReader(raw)
	}
	req, err := http.NewRequestWithContext(ctx, method, url, body)
	if err != nil {
		return err
	}
	req.Header.Set("Accept", "application/json")
	if in != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	for k, v := range headers {
		req.Header.Set(k, v)
	}
	if c == nil {
		c = defaultClient
	}
	res, err := c.Do(req)
	if err != nil {
		return fmt.Errorf("%w: %v", ErrUnavailable, err)
	}
	defer res.Body.Close()
	raw, err := io.ReadAll(io.LimitReader(res.Body, 8<<20))
	if err != nil {
		return fmt.Errorf("%w: %v", ErrUnavailable, err)
	}
	if res.StatusCode < 200 || res.StatusCode > 299 {
		snippet := string(raw)
		if len(snippet) > 300 {
			snippet = snippet[:300]
		}
		return &apiError{Status: res.StatusCode, Body: snippet}
	}
	if out == nil {
		return nil
	}
	if err := json.Unmarshal(raw, out); err != nil {
		return fmt.Errorf("%w: unreadable answer: %v", ErrUnavailable, err)
	}
	return nil
}

var rateGone = regexp.MustCompile(`(?i)rate|shipment.*(not found|expired|invalid)|expired`)

// gone says a purchase failed because the draft or its rate is no longer there.
func gone(err error) bool {
	ae, ok := err.(*apiError)
	if !ok {
		return false
	}
	switch ae.Status {
	case http.StatusNotFound, http.StatusGone:
		return true
	case http.StatusBadRequest, http.StatusUnprocessableEntity:
		return rateGone.MatchString(ae.Body)
	}
	return false
}
