package proof

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"slices"
	"strings"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
)

// TurnstileVerifyURL is Cloudflare's siteverify endpoint.
const TurnstileVerifyURL = "https://challenges.cloudflare.com/turnstile/v0/siteverify"

const (
	// maxTurnstileToken is Cloudflare's documented token length limit.
	maxTurnstileToken = 2048
	// turnstileTimeout bounds one siteverify call.
	turnstileTimeout = 5 * time.Second
	// maxTurnstileAge is how old a solved challenge may be; Cloudflare lets a
	// token live 300 seconds.
	maxTurnstileAge = 5 * time.Minute
	// spentTokenTTL outlives a token, so a spent one is remembered for as
	// long as it could still be sent.
	spentTokenTTL = 15 * time.Minute
)

// Turnstile checks a Cloudflare Turnstile token on the server: the secret
// never leaves it, the token must be one Cloudflare just issued for this
// site's host and the email-code action, and each token is accepted once.
type Turnstile struct {
	Secret    string
	Hostnames []string
	URL       string
	Client    *http.Client
	Guard     ratelimit.ProofGuard
}

type siteverify struct {
	Success     bool     `json:"success"`
	ChallengeTS string   `json:"challenge_ts"`
	Hostname    string   `json:"hostname"`
	ErrorCodes  []string `json:"error-codes"`
	Action      string   `json:"action"`
}

func (t *Turnstile) Check(ctx context.Context, r Request, now time.Time) (string, error) {
	token := strings.TrimSpace(r.Token)
	switch {
	case token == "":
		return ReasonTokenMissing, nil
	case len(token) > maxTurnstileToken:
		return ReasonTokenTooLong, nil
	}
	endpoint, client := t.URL, t.Client
	if endpoint == "" {
		endpoint = TurnstileVerifyURL
	}
	if client == nil {
		client = &http.Client{Timeout: turnstileTimeout}
	}
	ctx, cancel := context.WithTimeout(ctx, turnstileTimeout)
	defer cancel()
	form := url.Values{"secret": {t.Secret}, "response": {token}}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, strings.NewReader(form.Encode()))
	if err != nil {
		return "", fmt.Errorf("%w: %w", ErrUnavailable, err)
	}
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	resp, err := client.Do(req)
	if err != nil {
		return "", fmt.Errorf("%w: siteverify: %w", ErrUnavailable, err)
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, 64<<10))
	if err != nil || resp.StatusCode != http.StatusOK {
		return "", fmt.Errorf("%w: siteverify answered %d", ErrUnavailable, resp.StatusCode)
	}
	var v siteverify
	if err := json.Unmarshal(body, &v); err != nil {
		return "", fmt.Errorf("%w: siteverify body: %w", ErrUnavailable, err)
	}
	if !v.Success {
		return t.rejected(v.ErrorCodes)
	}
	if !slices.Contains(t.Hostnames, strings.ToLower(v.Hostname)) {
		return ReasonHostnameMismatch, nil
	}
	if v.Action != TurnstileAction {
		return ReasonActionMismatch, nil
	}
	if ts, err := time.Parse(time.RFC3339, v.ChallengeTS); err != nil || now.Sub(ts) > maxTurnstileAge || ts.Sub(now) > maxTurnstileAge {
		return ReasonTimestampStale, nil
	}
	if t.Guard != nil {
		first, err := t.Guard.ClaimOnce(ctx, "turnstile:"+hashOf(token), spentTokenTTL)
		if err != nil {
			return "", fmt.Errorf("%w: %w", ErrUnavailable, err)
		}
		if !first {
			return ReasonTokenReused, nil
		}
	}
	return "", nil
}

// rejected reads Cloudflare's error codes: a token it does not accept is the
// caller's, a secret it does not accept is ours.
func (t *Turnstile) rejected(codes []string) (string, error) {
	for _, c := range codes {
		switch c {
		case "missing-input-secret", "invalid-input-secret", "internal-error", "bad-request":
			return "", fmt.Errorf("%w: siteverify refused the request: %s", ErrUnavailable, strings.Join(codes, ","))
		case "timeout-or-duplicate":
			return ReasonTokenReused, nil
		}
	}
	return ReasonTokenRejected, nil
}
