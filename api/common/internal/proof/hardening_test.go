package proof

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"log/slog"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
)

// brokenGuard is a proof guard whose store is down.
type brokenGuard struct{}

func (brokenGuard) ClaimOnce(context.Context, string, time.Duration) (bool, error) {
	return false, errors.New("redis down")
}
func (brokenGuard) Hit(context.Context, string, int, time.Duration) (bool, error) {
	return false, errors.New("redis down")
}

// brokenChallenges is a challenge store that is down.
type brokenChallenges struct{}

func (brokenChallenges) Set(context.Context, string, any, time.Duration) error {
	return errors.New("redis down")
}
func (brokenChallenges) Take(context.Context, string, any) error { return errors.New("redis down") }

func TestANilVerifierFailsClosed(t *testing.T) {
	var v *Verifier
	for name, call := range map[string]func() (Outcome, error){
		"Check":  func() (Outcome, error) { return v.Check(context.Background(), Request{Platform: Web, Token: "t"}) },
		"Attest": func() (Outcome, error) { return v.Attest(context.Background(), Request{}) },
	} {
		out, err := call()
		if r := refusal(t, err); r.Status != http.StatusServiceUnavailable || r.Code != CodeUnavailable || out.Status == StatusPassed {
			t.Fatalf("%s: %+v %+v", name, out, r)
		}
	}
	if _, err := v.IssueChallenge(context.Background(), "s"); refusal(t, err).Code != CodeUnavailable {
		t.Fatal("a nil verifier issued a challenge")
	}
	if v.Mode(Web) != ModeEnforce {
		t.Fatal("a nil verifier is not enforce")
	}
}

func TestReadyAcceptsTheVerifierTheSettingsDescribe(t *testing.T) {
	c := config.HumanProof{TurnstileMode: config.ProofEnforce, PlayIntegrityMode: config.ProofMonitor, AppAttestMode: config.ProofOff, SourceHourly: 7}
	v := New(Options{WebMode: ModeEnforce, AndroidMode: ModeMonitor, IOSMode: ModeOff, Web: &fakeChecker{}, Android: &fakeChecker{},
		Guard: ratelimit.NewMemoryProofGuard(), Challenges: ratelimit.NewMemorySSOStore(), SourceHourly: 7})
	if err := v.Ready(c); err != nil {
		t.Fatal(err)
	}
}

func TestReadyRefusesAVerifierThatIsNotTheOneTheSettingsDescribe(t *testing.T) {
	guard, chal, check := ratelimit.NewMemoryProofGuard(), ratelimit.NewMemorySSOStore(), &fakeChecker{}
	good := Options{WebMode: ModeEnforce, AndroidMode: ModeMonitor, IOSMode: ModeEnforce, Web: check, Android: check, IOS: check, Guard: guard, Challenges: chal, SourceHourly: 7}
	c := config.HumanProof{TurnstileMode: config.ProofEnforce, PlayIntegrityMode: config.ProofMonitor, AppAttestMode: config.ProofEnforce, SourceHourly: 7}
	if err := New(good).Ready(c); err != nil {
		t.Fatalf("the good one: %v", err)
	}
	for name, tc := range map[string]struct {
		mutate func(*Options)
		cfg    func(*config.HumanProof)
		want   string
	}{
		"a mode off where the settings enforce": {func(o *Options) { o.WebMode = ModeOff }, nil, "web runs in off"},
		"a mode weaker than the settings":       {nil, func(c *config.HumanProof) { c.PlayIntegrityMode = config.ProofEnforce }, "android runs in monitor"},
		"no web checker":                        {func(o *Options) { o.Web = nil }, nil, "web is enforce with no checker"},
		"no android checker":                    {func(o *Options) { o.Android = nil }, nil, "android is monitor with no checker"},
		"no ios checker":                        {func(o *Options) { o.IOS = nil }, nil, "ios is enforce with no checker"},
		"no guard":                              {func(o *Options) { o.Guard = nil }, nil, "no proof guard"},
		"no challenge store":                    {func(o *Options) { o.Challenges = nil }, nil, "no challenge store"},
		"another hourly cap":                    {func(o *Options) { o.SourceHourly = 8 }, nil, "hourly cap per source is 8"},
	} {
		o, cfg := good, c
		if tc.mutate != nil {
			tc.mutate(&o)
		}
		if tc.cfg != nil {
			tc.cfg(&cfg)
		}
		err := New(o).Ready(cfg)
		if err == nil || !strings.Contains(err.Error(), tc.want) {
			t.Fatalf("%s: %v", name, err)
		}
	}
	var none *Verifier
	if err := none.Ready(c); err == nil {
		t.Fatal("a nil verifier is ready")
	}
}

func TestReadyAllowsNoGuardOrChallengesWhileEverythingIsOff(t *testing.T) {
	c := config.HumanProof{TurnstileMode: config.ProofOff, PlayIntegrityMode: config.ProofOff, AppAttestMode: config.ProofOff, SourceHourly: 120}
	v := New(Options{WebMode: ModeOff, AndroidMode: ModeOff, IOSMode: ModeOff, SourceHourly: 120})
	if err := v.Ready(c); err != nil {
		t.Fatal(err)
	}
}

func TestReadyReadsAMistypedModeAsEnforceAsTheVerifierDoes(t *testing.T) {
	c := config.HumanProof{TurnstileMode: "enfroce", PlayIntegrityMode: config.ProofOff, AppAttestMode: config.ProofOff, SourceHourly: 1}
	v := New(Options{WebMode: "enfroce", AndroidMode: ModeOff, IOSMode: ModeOff, Web: &fakeChecker{}, Guard: ratelimit.NewMemoryProofGuard(), SourceHourly: 1})
	if err := v.Ready(c); err != nil {
		t.Fatal(err)
	}
}

func TestARefusedSourceIsToldWhatIsLeftOfTheHour(t *testing.T) {
	v, _ := newVerifier("enforce", "enforce", "enforce", &fakeChecker{})
	v.perHour, v.chal = 1, ratelimit.NewMemorySSOStore()
	v.now = func() time.Time { return time.Date(2026, 12, 4, 10, 45, 0, 0, time.UTC) }
	v.guard = &stubGuard{hit: false}
	_, err := v.Check(context.Background(), Request{Platform: Web, Source: "s"})
	if r := refusal(t, err); r.Status != http.StatusTooManyRequests || r.RetryAfter != 15*time.Minute {
		t.Fatalf("check: %+v", r)
	}
	_, err = v.IssueChallenge(context.Background(), "s")
	if r := refusal(t, err); r.Status != http.StatusTooManyRequests || r.RetryAfter != 15*time.Minute {
		t.Fatalf("challenge: %+v", r)
	}
	v.now = func() time.Time { return time.Date(2026, 12, 4, 11, 0, 0, 0, time.UTC) }
	_, err = v.Check(context.Background(), Request{Platform: Web, Source: "s"})
	if r := refusal(t, err); r.RetryAfter != time.Hour {
		t.Fatalf("on the hour: %+v", r)
	}
}

type stubGuard struct{ hit bool }

func (s *stubGuard) ClaimOnce(context.Context, string, time.Duration) (bool, error) { return true, nil }
func (s *stubGuard) Hit(context.Context, string, int, time.Duration) (bool, error)  { return s.hit, nil }

func TestASourceCapThatCannotBeRecordedIsAnOutageInEnforceAndAllowedInMonitor(t *testing.T) {
	c := &fakeChecker{}
	for name, call := range map[string]func(*Verifier) error{
		"check": func(v *Verifier) error {
			_, err := v.Check(context.Background(), Request{Platform: Web, Source: "s"})
			return err
		},
		"attest":    func(v *Verifier) error { _, err := v.Attest(context.Background(), Request{Source: "s"}); return err },
		"challenge": func(v *Verifier) error { _, err := v.IssueChallenge(context.Background(), "s"); return err },
	} {
		v := New(Options{WebMode: ModeEnforce, IOSMode: ModeEnforce, Web: c, IOS: &fakeAttest{}, Guard: brokenGuard{}, Challenges: ratelimit.NewMemorySSOStore(), SourceHourly: 5})
		if r := refusal(t, call(v)); r.Status != http.StatusServiceUnavailable || r.Code != CodeUnavailable {
			t.Fatalf("%s: %+v", name, r)
		}
	}
	if c.calls != 0 {
		t.Fatalf("a check ran with its cap unrecorded: %d", c.calls)
	}
	monitor := New(Options{WebMode: ModeMonitor, Web: c, Guard: brokenGuard{}, SourceHourly: 5})
	if out, err := monitor.Check(context.Background(), Request{Platform: Web, Source: "s"}); err != nil || out.Status != StatusUnverified {
		t.Fatalf("monitor: %+v %v", out, err)
	}
}

// fakeAttest is an iOS checker that registers keys.
type fakeAttest struct {
	fakeChecker
	registers int
}

func (f *fakeAttest) Register(context.Context, Request, time.Time) (string, error) {
	f.registers++
	return f.reason, f.err
}

func TestAnAttestOverTheSourceCapIsRefusedWithoutRegistering(t *testing.T) {
	ios := &fakeAttest{}
	v := New(Options{IOSMode: ModeEnforce, IOS: ios, Guard: ratelimit.NewMemoryProofGuard(), Challenges: ratelimit.NewMemorySSOStore(), SourceHourly: 2})
	for i := 0; i < 2; i++ {
		if _, err := v.Attest(context.Background(), Request{Source: "s"}); err != nil {
			t.Fatalf("attest %d: %v", i, err)
		}
	}
	_, err := v.Attest(context.Background(), Request{Source: "s"})
	if r := refusal(t, err); r.Status != http.StatusTooManyRequests || ios.registers != 2 {
		t.Fatalf("%+v after %d registers", r, ios.registers)
	}
}

func TestAChallengeStoreThatIsDownIsAnOutageNeverAPass(t *testing.T) {
	v := New(Options{IOSMode: ModeEnforce, Challenges: brokenChallenges{}})
	if _, err := v.IssueChallenge(context.Background(), "s"); refusal(t, err).Code != CodeUnavailable {
		t.Fatal("a challenge was issued without being stored")
	}
	if _, err := takeChallenge(context.Background(), brokenChallenges{}, "c"); !errors.Is(err, ErrUnavailable) {
		t.Fatalf("a failed take: %v", err)
	}
	if ok, err := takeChallenge(context.Background(), nil, "c"); ok || !errors.Is(err, ErrUnavailable) {
		t.Fatalf("no store: %v %v", ok, err)
	}
	e := newAttestEnv(t)
	e.check.Challenges = brokenChallenges{}
	if _, err := e.check.Check(context.Background(), Request{KeyID: "k", Challenge: "c", Assertion: "AAAA"}, fixedNow); !errors.Is(err, ErrUnavailable) {
		t.Fatalf("an assertion with the store down: %v", err)
	}
	if _, err := e.check.Register(context.Background(), Request{KeyID: "k", Challenge: "c", Attestation: "AAAA"}, fixedNow); !errors.Is(err, ErrUnavailable) {
		t.Fatalf("an attestation with the store down: %v", err)
	}
}

func TestAChallengeLivesUnderItsOwnKeyInTheStore(t *testing.T) {
	store := ratelimit.NewMemorySSOStore()
	v := New(Options{IOSMode: ModeEnforce, Challenges: store})
	c, err := v.IssueChallenge(context.Background(), "s")
	if err != nil {
		t.Fatal(err)
	}
	if ok, _ := takeChallenge(context.Background(), store, c.Value); !ok {
		t.Fatal("a challenge is not found under its key")
	}
	if err := store.Set(context.Background(), c.Value, true, time.Minute); err != nil {
		t.Fatal(err)
	}
	if ok, _ := takeChallenge(context.Background(), store, c.Value); ok {
		t.Fatal("any value in the store counts as a challenge: the key carries no prefix")
	}
	if challengePrefix != "proof-challenge:" {
		t.Fatalf("prefix %q", challengePrefix)
	}
}

func TestTheClientDataHashesArePinnedByVector(t *testing.T) {
	// sha256 of the strings below, from shasum -a 256
	if got := hex.EncodeToString(AttestClientDataHash("chal")); got != "367ca7d9b7b67168605996ef05962cc7c8d5dbc00d115d2b44d9ac6184db16dd" {
		t.Fatalf("attest hash %s", got)
	}
	if got := hex.EncodeToString(ClientDataHash(Purpose, "bind", "chal")); got != "c5385c03b168c984f52fb8b90fcc0ddb5a3c28b4496b8891450a47e3b98a112e" {
		t.Fatalf("assertion hash %s", got)
	}
	if Purpose != "apparule-email-code" || AttestPurpose != "apparule-app-attest" {
		t.Fatal("a purpose changed")
	}
	sum := sha256.Sum256([]byte("apparule-email-code\nsecret"))
	if len(RequestHash(Purpose, "secret")) != 43 || RequestHash(Purpose, "secret") == hex.EncodeToString(sum[:]) {
		t.Fatal("request hash is not base64url")
	}
}

func TestAnExpiredChallengeTellsTheClientToAskForAnother(t *testing.T) {
	e := newAttestEnv(t)
	v := New(Options{IOSMode: ModeEnforce, IOS: e.check, Challenges: e.store})
	r := e.assertRequest(t, 1)
	r.Challenge = "never-issued"
	_, err := v.Check(context.Background(), r)
	if got := refusal(t, err); got.Details["reason"] != ReasonChallengeStale || got.Code != CodeRequired {
		t.Fatalf("%+v", got)
	}
	// every other reason keeps its detail to the log
	_, err = v.Check(context.Background(), Request{Platform: IOS, KeyID: "k", Challenge: "c"})
	if got := refusal(t, err); got.Details != nil {
		t.Fatalf("a reason the client cannot act on was sent back: %+v", got)
	}
}

func TestAnAndroidCheckLogsTheVerdictFieldForField(t *testing.T) {
	var logs bytes.Buffer
	log := slog.New(slog.NewTextHandler(&logs, &slog.HandlerOptions{Level: slog.LevelDebug}))
	verdict := goodVerdict()
	verdict.AppLicensing = "UNLICENSED"
	verdict.TestingResponse = true
	d := &fakeDecoder{verdict: verdict}
	v := New(Options{AndroidMode: ModeEnforce, Android: playFor(d), Log: log, Guard: ratelimit.NewMemoryProofGuard(), SourceHourly: 5})
	v.now = func() time.Time { return fixedNow }
	if _, err := v.Check(context.Background(), Request{Platform: Android, Token: "secret-play-token", Binding: testBinding, Source: "s"}); err != nil {
		t.Fatal(err)
	}
	line := logs.String()
	for _, want := range []string{
		"event=human_proof.checked", "mode=enforce", "purpose=apparule-email-code", "platform=android", "outcome=passed", "decision=allowed",
		"app_recognition_verdict=PLAY_RECOGNIZED", "device_recognition_verdict=MEETS_BASIC_INTEGRITY,MEETS_DEVICE_INTEGRITY",
		"app_licensing_verdict=UNLICENSED", "request_package_name=io.cuesoft.apparule", "token_age_ms=10000", "testing_response=true",
	} {
		if !strings.Contains(line, want) {
			t.Fatalf("log line lacks %s:\n%s", want, line)
		}
	}
	if strings.Contains(line, "secret-play-token") {
		t.Fatalf("the token is logged: %s", line)
	}
}

func TestAnAndroidVerdictThatFailsIsStillLoggedWithItsReason(t *testing.T) {
	var logs bytes.Buffer
	log := slog.New(slog.NewTextHandler(&logs, nil))
	verdict := goodVerdict()
	verdict.RequestPackageName = "com.evil.clone"
	v := New(Options{AndroidMode: ModeMonitor, Android: playFor(&fakeDecoder{verdict: verdict}), Log: log})
	v.now = func() time.Time { return fixedNow }
	if _, err := v.Check(context.Background(), Request{Platform: Android, Token: "t", Binding: testBinding}); err != nil {
		t.Fatal(err)
	}
	line := logs.String()
	for _, want := range []string{"reason=package_mismatch", "request_package_name=com.evil.clone", "decision=allowed", "level=WARN", "app_recognition_verdict=PLAY_RECOGNIZED"} {
		if !strings.Contains(line, want) {
			t.Fatalf("log line lacks %s:\n%s", want, line)
		}
	}
	if strings.Contains(line, "testing_response") {
		t.Fatalf("testing_response is logged when false: %s", line)
	}
}

func TestAnAndroidTokenGoogleRefusedLogsGooglesErrorAndThePlayErrorName(t *testing.T) {
	var logs bytes.Buffer
	log := slog.New(slog.NewTextHandler(&logs, nil))
	d := &fakeDecoder{err: errors.Join(ErrTokenRejected, errors.New("token is invalid"))}
	v := New(Options{AndroidMode: ModeMonitor, Android: playFor(d), Log: log})
	_, _ = v.Check(context.Background(), Request{Platform: Android, Token: "t", Binding: testBinding, ClientError: "API_NOT_AVAILABLE"})
	line := logs.String()
	for _, want := range []string{"reason=token_rejected", "token is invalid", "token_error=API_NOT_AVAILABLE"} {
		if !strings.Contains(line, want) {
			t.Fatalf("log line lacks %s:\n%s", want, line)
		}
	}
	if strings.Contains(line, "client_error") {
		t.Fatalf("the old field name is still logged: %s", line)
	}
}

func TestOtherPlatformsLogNoVerdictFields(t *testing.T) {
	var logs bytes.Buffer
	log := slog.New(slog.NewTextHandler(&logs, nil))
	v := New(Options{WebMode: ModeMonitor, Web: &fakeChecker{}, Log: log})
	_, _ = v.Check(context.Background(), Request{Platform: Web, Token: "t"})
	if strings.Contains(logs.String(), "verdict") || strings.Contains(logs.String(), "token_age_ms") {
		t.Fatalf("%s", logs.String())
	}
}

func TestAnAttestLogsItsOwnPurpose(t *testing.T) {
	var logs bytes.Buffer
	log := slog.New(slog.NewTextHandler(&logs, nil))
	v := New(Options{IOSMode: ModeMonitor, IOS: &fakeAttest{}, Log: log})
	_, _ = v.Attest(context.Background(), Request{})
	if !strings.Contains(logs.String(), "purpose=apparule-app-attest") || !strings.Contains(logs.String(), "platform=ios_attest") {
		t.Fatalf("%s", logs.String())
	}
}
