package proof

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
)

type fakeChecker struct {
	reason string
	err    error
	calls  int
}

func (f *fakeChecker) Check(context.Context, Request, time.Time) (string, error) {
	f.calls++
	return f.reason, f.err
}

func newVerifier(web, android, ios string, c Checker) (*Verifier, *bytes.Buffer) {
	var logs bytes.Buffer
	log := slog.New(slog.NewTextHandler(&logs, &slog.HandlerOptions{Level: slog.LevelDebug}))
	return New(Options{WebMode: web, AndroidMode: android, IOSMode: ios, Web: c, Android: c, IOS: c, Log: log,
		Guard: ratelimit.NewMemoryProofGuard(), SourceHourly: 5}), &logs
}

func refusal(t *testing.T, err error) *Refusal {
	t.Helper()
	var r *Refusal
	if !errors.As(err, &r) {
		t.Fatalf("err = %v, want a refusal", err)
	}
	return r
}

func TestOffChecksNothing(t *testing.T) {
	c := &fakeChecker{reason: ReasonTokenRejected}
	v, _ := newVerifier("off", "off", "off", c)
	out, err := v.Check(context.Background(), Request{Platform: Web})
	if err != nil || out.Status != StatusNotChecked || c.calls != 0 {
		t.Fatalf("off: %+v %v, checker called %d times", out, err, c.calls)
	}
}

func TestEnforceRefusesAFailedProof(t *testing.T) {
	c := &fakeChecker{reason: ReasonTokenRejected}
	v, logs := newVerifier("enforce", "enforce", "enforce", c)
	for _, platform := range []string{Web, Android, IOS} {
		out, err := v.Check(context.Background(), Request{Platform: platform})
		r := refusal(t, err)
		if r.Status != http.StatusForbidden || r.Code != CodeRequired || out.Status != StatusFailed {
			t.Fatalf("%s enforce: %+v %+v", platform, out, r)
		}
	}
	if !strings.Contains(logs.String(), "decision=rejected") || !strings.Contains(logs.String(), "reason=token_rejected") {
		t.Fatalf("the refusal is not logged: %s", logs)
	}
}

func TestMonitorLogsAndNeverRefuses(t *testing.T) {
	c := &fakeChecker{reason: ReasonTokenRejected}
	v, logs := newVerifier("monitor", "monitor", "monitor", c)
	for _, platform := range []string{Web, Android, IOS, "", "toaster"} {
		out, err := v.Check(context.Background(), Request{Platform: platform})
		if err != nil {
			t.Fatalf("%q monitor refused: %v", platform, err)
		}
		if out.Status == StatusPassed {
			t.Fatalf("%q monitor passed a failed proof", platform)
		}
	}
	if n := strings.Count(logs.String(), "decision=allowed"); n != 5 {
		t.Fatalf("monitor logged %d allowed decisions, want 5:\n%s", n, logs)
	}
	if !strings.Contains(logs.String(), "reason=token_rejected") || !strings.Contains(logs.String(), "level=WARN") {
		t.Fatalf("monitor does not log the reason at warn: %s", logs)
	}
}

func TestEnforceAndMonitorDifferOnlyInTheRefusal(t *testing.T) {
	c := &fakeChecker{reason: ReasonAppNotRecognized}
	enforce, _ := newVerifier("enforce", "enforce", "enforce", c)
	monitor, _ := newVerifier("monitor", "monitor", "monitor", c)
	oe, errE := enforce.Check(context.Background(), Request{Platform: Android})
	om, errM := monitor.Check(context.Background(), Request{Platform: Android})
	if errE == nil || errM != nil || oe.Status != om.Status {
		t.Fatalf("enforce %+v %v, monitor %+v %v", oe, errE, om, errM)
	}
}

func TestPassedProofPasses(t *testing.T) {
	v, _ := newVerifier("enforce", "enforce", "enforce", &fakeChecker{})
	out, err := v.Check(context.Background(), Request{Platform: Android})
	if err != nil || out.Status != StatusPassed || out.CheckedAt == nil {
		t.Fatalf("%+v %v", out, err)
	}
}

func TestEachPlatformRunsInItsOwnMode(t *testing.T) {
	c := &fakeChecker{reason: ReasonTokenRejected}
	v, _ := newVerifier("enforce", "monitor", "off", c)
	if _, err := v.Check(context.Background(), Request{Platform: Web}); err == nil {
		t.Fatal("web enforce let a failed proof through")
	}
	if _, err := v.Check(context.Background(), Request{Platform: Android}); err != nil {
		t.Fatalf("android monitor refused: %v", err)
	}
	c.calls = 0
	if out, err := v.Check(context.Background(), Request{Platform: IOS}); err != nil || out.Status != StatusNotChecked || c.calls != 0 {
		t.Fatalf("ios off: %+v %v, %d calls", out, err, c.calls)
	}
}

func TestMissingOrUnknownPlatformIsJudgedByTheStrictestMode(t *testing.T) {
	c := &fakeChecker{}
	v, _ := newVerifier("off", "enforce", "off", c)
	for _, platform := range []string{"", "toaster"} {
		r := refusal(t, func() error { _, err := v.Check(context.Background(), Request{Platform: platform}); return err }())
		if r.Code != CodeRequired {
			t.Fatalf("%q: %+v", platform, r)
		}
	}
	if c.calls != 0 {
		t.Fatal("a request naming no platform reached a checker")
	}
	allOff, _ := newVerifier("off", "off", "off", c)
	if out, err := allOff.Check(context.Background(), Request{}); err != nil || out.Status != StatusNotChecked {
		t.Fatalf("all off: %+v %v", out, err)
	}
	monitor, _ := newVerifier("off", "monitor", "off", c)
	if _, err := monitor.Check(context.Background(), Request{Platform: "toaster"}); err != nil {
		t.Fatalf("monitor refused an unknown platform: %v", err)
	}
}

func TestAnUnreadableCheckIsUnavailableInEnforceAndAllowedInMonitor(t *testing.T) {
	c := &fakeChecker{err: errors.Join(ErrUnavailable, errors.New("google down"))}
	enforce, logs := newVerifier("enforce", "enforce", "enforce", c)
	_, err := enforce.Check(context.Background(), Request{Platform: Android})
	if r := refusal(t, err); r.Status != http.StatusServiceUnavailable || r.Code != CodeUnavailable {
		t.Fatalf("%+v", r)
	}
	if !strings.Contains(logs.String(), "level=ERROR") {
		t.Fatalf("an outage is not logged at error level: %s", logs)
	}
	monitor, _ := newVerifier("monitor", "monitor", "monitor", c)
	if out, err := monitor.Check(context.Background(), Request{Platform: Android}); err != nil || out.Status != StatusUnverified {
		t.Fatalf("monitor: %+v %v", out, err)
	}
}

func TestAPlatformWithNoCheckerIsAnOutage(t *testing.T) {
	v := New(Options{WebMode: "enforce", Guard: ratelimit.NewMemoryProofGuard()})
	_, err := v.Check(context.Background(), Request{Platform: Web})
	if r := refusal(t, err); r.Code != CodeUnavailable {
		t.Fatalf("%+v", r)
	}
}

func TestASourceOverItsHourlyCapIsRefusedWithoutReachingACheck(t *testing.T) {
	c := &fakeChecker{}
	v, _ := newVerifier("enforce", "enforce", "enforce", c)
	for i := 0; i < 5; i++ {
		if _, err := v.Check(context.Background(), Request{Platform: Android, Source: "s1"}); err != nil {
			t.Fatalf("call %d: %v", i, err)
		}
	}
	_, err := v.Check(context.Background(), Request{Platform: Android, Source: "s1"})
	r := refusal(t, err)
	if r.Status != http.StatusTooManyRequests || r.RetryAfter <= 0 || c.calls != 5 {
		t.Fatalf("%+v after %d checks", r, c.calls)
	}
	if _, err := v.Check(context.Background(), Request{Platform: Android, Source: "s2"}); err != nil {
		t.Fatalf("another source: %v", err)
	}
}

func TestAnUnknownModeRunsAsEnforce(t *testing.T) {
	v, _ := newVerifier("enfroce", "off", "off", &fakeChecker{reason: ReasonTokenRejected})
	if _, err := v.Check(context.Background(), Request{Platform: Web}); err == nil {
		t.Fatal("a mistyped mode let a failed proof through")
	}
}

func TestANilVerifierChecksNothing(t *testing.T) {
	var v *Verifier
	if out, err := v.Check(context.Background(), Request{}); err != nil || out.Status != StatusNotChecked {
		t.Fatalf("%+v %v", out, err)
	}
}

func TestRequestHashIsThePurposeAndSecretHash(t *testing.T) {
	// base64url without padding of SHA-256("apparule-email-code\nsecret"), from openssl
	const want = "AZOB2WvZT96N1VfiTc-ih4MRiLyC3s85U60qHhAF6dc"
	got := RequestHash(Purpose, "secret")
	if got != want {
		t.Fatalf("hash %q, want %q", got, want)
	}
	if RequestHash(Purpose, "secret") != got || RequestHash(Purpose, "other") == got || RequestHash("other", "secret") == got {
		t.Fatal("the hash does not depend on purpose and secret")
	}
}

func TestIssueChallengeIsOneTimeAndCounted(t *testing.T) {
	store := ratelimit.NewMemorySSOStore()
	v := New(Options{IOSMode: "enforce", Challenges: store, Guard: ratelimit.NewMemoryProofGuard(), SourceHourly: 2})
	c1, err := v.IssueChallenge(context.Background(), "s")
	if err != nil || len(c1.Value) != 43 || c1.ExpiresIn != ChallengeTTL {
		t.Fatalf("%+v %v", c1, err)
	}
	c2, _ := v.IssueChallenge(context.Background(), "s")
	if c1.Value == c2.Value {
		t.Fatal("two challenges are equal")
	}
	if _, err := v.IssueChallenge(context.Background(), "s"); refusal(t, err).Status != http.StatusTooManyRequests {
		t.Fatalf("a third challenge in the hour: %v", err)
	}
	ok, _ := takeChallenge(context.Background(), store, c1.Value)
	again, _ := takeChallenge(context.Background(), store, c1.Value)
	if !ok || again {
		t.Fatalf("a challenge is spent once: first %v, second %v", ok, again)
	}
}
