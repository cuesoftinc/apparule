package wake

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strings"
	"time"
)

// Answer is what a forwarded call got back, whatever its status.
type Answer struct {
	Status      int
	ContentType string
	Body        []byte
}

// Forward posts body to base+path with the given headers, signed like the other
// internal calls, and returns the service's answer whatever its status: the
// caller passes it on. An unreachable service is the error.
func (w *Waker) Forward(ctx context.Context, base, path string, body []byte, header http.Header, timeout time.Duration) (*Answer, error) {
	if base == "" {
		return nil, errors.New("no service url")
	}
	base = strings.TrimRight(base, "/")
	ctx, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, base+path, bytes.NewReader(body))
	if err != nil {
		return nil, err
	}
	for k, v := range header {
		req.Header[k] = v
	}
	if w.idTokens {
		token, err := w.idToken(ctx, base)
		if err != nil {
			return nil, fmt.Errorf("id token: %w", err)
		}
		req.Header.Set("Authorization", "Bearer "+token)
	}
	res, err := w.client.Do(req)
	if err != nil {
		return nil, err
	}
	defer res.Body.Close()
	data, err := io.ReadAll(io.LimitReader(res.Body, 64<<10))
	if err != nil {
		return nil, err
	}
	return &Answer{Status: res.StatusCode, ContentType: res.Header.Get("Content-Type"), Body: data}, nil
}
