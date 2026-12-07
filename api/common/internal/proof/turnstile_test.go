package proof

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
)

var fixedNow = time.Date(2026, 12, 4, 10, 0, 0, 0, time.UTC)

// siteverifyServer answers like Cloudflare: it takes the secret and token as a
// form, and answers what answer says for that token.
type siteverifyServer struct {
	*httptest.Server
	mu      sync.Mutex
	calls   int
	secrets []string
	tokens  []string
	answer  func(token string) (int, siteverify)
}

func newSiteverify(t *testing.T, answer func(token string) (int, siteverify)) *siteverifyServer {
	s := &siteverifyServer{answer: answer}
	s.Server = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_ = r.ParseForm()
		s.mu.Lock()
		s.calls++
		s.secrets = append(s.secrets, r.PostForm.Get("secret"))
		s.tokens = append(s.tokens, r.PostForm.Get("response"))
		s.mu.Unlock()
		status, body := s.answer(r.PostForm.Get("response"))
		w.WriteHeader(status)
		_ = json.NewEncoder(w).Encode(body)
	}))
	t.Cleanup(s.Close)
	return s
}

func goodAnswer(string) (int, siteverify) {
	return 200, siteverify{Success: true, ChallengeTS: fixedNow.Add(-time.Minute).Format(time.RFC3339), Hostname: "app.example.com", Action: TurnstileAction}
}

func turnstileFor(s *siteverifyServer) *Turnstile {
	return &Turnstile{Secret: "the-secret", Hostnames: []string{"app.example.com"}, URL: s.URL, Guard: ratelimit.NewMemoryProofGuard()}
}

func runCheck(t *testing.T, c Checker, r Request) (string, error) {
	t.Helper()
	return c.Check(context.Background(), r, fixedNow)
}

func TestTurnstileAcceptsAGoodToken(t *testing.T) {
	s := newSiteverify(t, goodAnswer)
	reason, err := runCheck(t, turnstileFor(s), Request{Token: "tok"})
	if reason != "" || err != nil {
		t.Fatalf("%q %v", reason, err)
	}
	if s.secrets[0] != "the-secret" {
		t.Fatalf("siteverify got secret %q", s.secrets[0])
	}
}

func TestTurnstileRefusesAMissingToken(t *testing.T) {
	s := newSiteverify(t, goodAnswer)
	for _, token := range []string{"", "   "} {
		reason, err := runCheck(t, turnstileFor(s), Request{Token: token})
		if reason != ReasonTokenMissing || err != nil {
			t.Fatalf("token %q: %q %v", token, reason, err)
		}
	}
	if s.calls != 0 {
		t.Fatalf("siteverify called %d times for a missing token", s.calls)
	}
}

func TestTurnstileRefusesAnOversizedTokenWithoutCallingCloudflare(t *testing.T) {
	s := newSiteverify(t, goodAnswer)
	reason, _ := runCheck(t, turnstileFor(s), Request{Token: string(make([]byte, maxTurnstileToken+1))})
	if reason != ReasonTokenTooLong || s.calls != 0 {
		t.Fatalf("%q after %d calls", reason, s.calls)
	}
}

func TestTurnstileRefusesTheWrongAction(t *testing.T) {
	s := newSiteverify(t, func(string) (int, siteverify) {
		status, v := goodAnswer("")
		v.Action = "login"
		return status, v
	})
	if reason, err := runCheck(t, turnstileFor(s), Request{Token: "tok"}); reason != ReasonActionMismatch || err != nil {
		t.Fatalf("%q %v", reason, err)
	}
	s2 := newSiteverify(t, func(string) (int, siteverify) {
		status, v := goodAnswer("")
		v.Action = ""
		return status, v
	})
	if reason, _ := runCheck(t, turnstileFor(s2), Request{Token: "tok"}); reason != ReasonActionMismatch {
		t.Fatalf("a token with no action: %q", reason)
	}
}

func TestTurnstileRefusesAnotherHostname(t *testing.T) {
	s := newSiteverify(t, func(string) (int, siteverify) {
		status, v := goodAnswer("")
		v.Hostname = "evil.example.net"
		return status, v
	})
	if reason, err := runCheck(t, turnstileFor(s), Request{Token: "tok"}); reason != ReasonHostnameMismatch || err != nil {
		t.Fatalf("%q %v", reason, err)
	}
}

func TestTurnstileHostnameMatchIgnoresCase(t *testing.T) {
	s := newSiteverify(t, func(string) (int, siteverify) {
		status, v := goodAnswer("")
		v.Hostname = "APP.Example.COM"
		return status, v
	})
	if reason, _ := runCheck(t, turnstileFor(s), Request{Token: "tok"}); reason != "" {
		t.Fatalf("%q", reason)
	}
}

func TestTurnstileRefusesAReusedToken(t *testing.T) {
	// Cloudflare would refuse the second siteverify; this one does not, so the
	// server's own single-use claim is what stops the replay.
	s := newSiteverify(t, goodAnswer)
	ts := turnstileFor(s)
	if reason, _ := runCheck(t, ts, Request{Token: "tok"}); reason != "" {
		t.Fatalf("first use: %q", reason)
	}
	if reason, err := runCheck(t, ts, Request{Token: "tok"}); reason != ReasonTokenReused || err != nil {
		t.Fatalf("second use: %q %v", reason, err)
	}
	if reason, _ := runCheck(t, ts, Request{Token: "other"}); reason != "" {
		t.Fatalf("another token: %q", reason)
	}
}

func TestTurnstileReadsCloudflaresOwnDuplicateAnswer(t *testing.T) {
	s := newSiteverify(t, func(string) (int, siteverify) {
		return 200, siteverify{Success: false, ErrorCodes: []string{"timeout-or-duplicate"}}
	})
	if reason, err := runCheck(t, turnstileFor(s), Request{Token: "tok"}); reason != ReasonTokenReused || err != nil {
		t.Fatalf("%q %v", reason, err)
	}
}

func TestTurnstileRefusesAFailedToken(t *testing.T) {
	s := newSiteverify(t, func(string) (int, siteverify) {
		return 200, siteverify{Success: false, ErrorCodes: []string{"invalid-input-response"}}
	})
	if reason, err := runCheck(t, turnstileFor(s), Request{Token: "tok"}); reason != ReasonTokenRejected || err != nil {
		t.Fatalf("%q %v", reason, err)
	}
}

func TestTurnstileRefusesAStaleChallenge(t *testing.T) {
	for _, ts := range []string{fixedNow.Add(-6 * time.Minute).Format(time.RFC3339), "", "yesterday"} {
		s := newSiteverify(t, func(string) (int, siteverify) {
			status, v := goodAnswer("")
			v.ChallengeTS = ts
			return status, v
		})
		if reason, _ := runCheck(t, turnstileFor(s), Request{Token: "tok"}); reason != ReasonTimestampStale {
			t.Fatalf("challenge_ts %q: %q", ts, reason)
		}
	}
}

func TestTurnstileOurOwnSecretBeingWrongIsAnOutageNotTheCallers(t *testing.T) {
	s := newSiteverify(t, func(string) (int, siteverify) {
		return 200, siteverify{Success: false, ErrorCodes: []string{"invalid-input-secret"}}
	})
	_, err := runCheck(t, turnstileFor(s), Request{Token: "tok"})
	if !errors.Is(err, ErrUnavailable) {
		t.Fatalf("err = %v, want unavailable", err)
	}
}

func TestTurnstileUnreachableOrBrokenIsAnOutage(t *testing.T) {
	down := newSiteverify(t, func(string) (int, siteverify) { return 503, siteverify{} })
	if _, err := runCheck(t, turnstileFor(down), Request{Token: "tok"}); !errors.Is(err, ErrUnavailable) {
		t.Fatalf("503: %v", err)
	}
	gone := turnstileFor(down)
	down.Close()
	if _, err := runCheck(t, gone, Request{Token: "tok"}); !errors.Is(err, ErrUnavailable) {
		t.Fatalf("connection refused: %v", err)
	}
}

func TestTurnstileDoesNotSpendAFailedTokenAsUsed(t *testing.T) {
	answers := map[string]bool{}
	s := newSiteverify(t, func(token string) (int, siteverify) {
		if !answers[token] {
			return 200, siteverify{Success: false, ErrorCodes: []string{"invalid-input-response"}}
		}
		return goodAnswer(token)
	})
	ts := turnstileFor(s)
	if reason, _ := runCheck(t, ts, Request{Token: "tok"}); reason != ReasonTokenRejected {
		t.Fatalf("%q", reason)
	}
	answers["tok"] = true
	if reason, _ := runCheck(t, ts, Request{Token: "tok"}); reason != "" {
		t.Fatalf("a token that failed once is not used up: %q", reason)
	}
}

func TestTurnstileRefusesAChallengeFromTheFuture(t *testing.T) {
	for _, ahead := range []time.Duration{6 * time.Minute, time.Hour} {
		s := newSiteverify(t, func(string) (int, siteverify) {
			status, v := goodAnswer("")
			v.ChallengeTS = fixedNow.Add(ahead).Format(time.RFC3339)
			return status, v
		})
		if reason, _ := runCheck(t, turnstileFor(s), Request{Token: "tok"}); reason != ReasonTimestampStale {
			t.Fatalf("a challenge %v ahead: %q", ahead, reason)
		}
	}
	s := newSiteverify(t, func(string) (int, siteverify) {
		status, v := goodAnswer("")
		v.ChallengeTS = fixedNow.Add(4 * time.Minute).Format(time.RFC3339)
		return status, v
	})
	if reason, _ := runCheck(t, turnstileFor(s), Request{Token: "tok"}); reason != "" {
		t.Fatalf("a little clock skew is refused: %q", reason)
	}
}

func TestTurnstileWithItsClaimStoreDownIsAnOutageNotAPass(t *testing.T) {
	s := newSiteverify(t, goodAnswer)
	ts := turnstileFor(s)
	ts.Guard = brokenGuard{}
	if reason, err := runCheck(t, ts, Request{Token: "tok"}); reason != "" || !errors.Is(err, ErrUnavailable) {
		t.Fatalf("%q %v", reason, err)
	}
}

func TestTurnstileSendsTheSecretAndTheTokenTrimmed(t *testing.T) {
	s := newSiteverify(t, goodAnswer)
	if reason, _ := runCheck(t, turnstileFor(s), Request{Token: "  tok \n"}); reason != "" {
		t.Fatalf("%q", reason)
	}
	if len(s.secrets) != 1 || s.secrets[0] != "the-secret" {
		t.Fatalf("secrets sent %v", s.secrets)
	}
	if len(s.tokens) != 1 || s.tokens[0] != "tok" {
		t.Fatalf("tokens sent %q", s.tokens)
	}
	if reason, _ := runCheck(t, turnstileFor(s), Request{Token: "   "}); reason != ReasonTokenMissing {
		t.Fatalf("a blank token: %q", reason)
	}
}
