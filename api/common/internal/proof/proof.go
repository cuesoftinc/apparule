// Package proof checks that an email sign-in code request comes from a person
// or from the genuine Apparule app: a Cloudflare Turnstile token on web, a
// Google Play Integrity verdict on Android and an Apple App Attest
// attestation or assertion on iPhone. Each platform runs in off, monitor or
// enforce mode (the same three Cueprise's Play Integrity check has), and a
// proof is bound to the request it travels with.
package proof

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"strings"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
)

// Platforms a request names. The platform is the caller's own claim: each one
// is checked on its own terms, so naming a platform never skips a check.
const (
	Web     = "web"
	Android = "android"
	IOS     = "ios"
)

// Modes of a platform's check.
const (
	ModeOff     = "off"
	ModeMonitor = "monitor"
	ModeEnforce = "enforce"
)

// Purpose binds a proof to one kind of request through its request hash.
const Purpose = "apparule-email-code"

// TurnstileAction is the action the web widget is rendered with.
const TurnstileAction = "email-code"

// Statuses an outcome records.
const (
	StatusPassed     = "passed"
	StatusFailed     = "failed"
	StatusUnverified = "unverified"
	StatusNotChecked = "not_checked"
)

// Codes a refusal carries.
const (
	CodeRequired    = "human_proof_required"
	CodeUnavailable = "human_proof_unavailable"
	CodeRateLimited = "rate_limited"
)

// Reasons a log line gives for an outcome other than passed; the two a client
// can act on are also sent back in the refusal's details.
const (
	ReasonPlatformMissing  = "platform_missing"
	ReasonPlatformUnknown  = "platform_unknown"
	ReasonTokenMissing     = "token_missing"
	ReasonTokenError       = "token_error"
	ReasonTokenRejected    = "token_rejected"
	ReasonTokenTooLong     = "token_too_long"
	ReasonTokenReused      = "token_reused"
	ReasonDecodeFailed     = "decode_failed"
	ReasonPackageMismatch  = "package_mismatch"
	ReasonHashMismatch     = "request_hash_mismatch"
	ReasonTimestampStale   = "timestamp_stale"
	ReasonAppNotRecognized = "app_not_recognized"
	ReasonDeviceIntegrity  = "device_integrity_missing"
	ReasonHostnameMismatch = "hostname_mismatch"
	ReasonActionMismatch   = "action_mismatch"
	ReasonChallengeStale   = "challenge_expired"
	ReasonKeyUnknown       = "key_unknown"
	ReasonKeyExists        = "key_exists"
	ReasonAttestationBad   = "attestation_invalid"
	ReasonAssertionBad     = "assertion_invalid"
	ReasonCounterReplay    = "counter_replay"
	ReasonProofMissing     = "proof_missing"
	ReasonVerifierSetup    = "verifier_misconfigured"
)

// ErrUnavailable marks a check that could not be read at all (Google or
// Cloudflare unreachable, our own credentials wrong), as opposed to a proof
// that was read and found wanting.
var ErrUnavailable = errors.New("proof: check unavailable")

// Refusal is a request the check turned away.
type Refusal struct {
	Status     int
	Code       string
	Message    string
	Details    map[string]any
	RetryAfter time.Duration
}

func (r *Refusal) Error() string { return r.Code + ": " + r.Message }

// Request is what one checked request carries.
type Request struct {
	Platform string
	// Token is the Turnstile token (web) or the Play integrity token (android).
	Token string
	// ClientError is why an Android client has no token: the Play error name.
	ClientError string
	// KeyID, Challenge and an Assertion are the iOS proof of a code request;
	// KeyID, Challenge and an Attestation register the key first.
	KeyID, Challenge, Attestation, Assertion string
	// Binding is the secret the client made for the code it asks for; every
	// platform's proof is bound to it.
	Binding string
	// Source is the caller's hashed address, for the per-source cap.
	Source string
}

// Outcome is what a check records.
type Outcome struct {
	Status    string
	CheckedAt *time.Time
}

// Challenges holds the one-time challenges App Attest needs; the SSO store
// satisfies it.
type Challenges interface {
	Set(ctx context.Context, key string, v any, ttl time.Duration) error
	Take(ctx context.Context, key string, dst any) error
}

// Registrar is a checker that also registers what it learns about a client: App
// Attest registers a device key from an attestation.
type Registrar interface {
	Register(ctx context.Context, r Request, now time.Time) (reason string, err error)
}

// Checker judges one platform's proof. It returns a reason when the proof is
// wanting and ErrUnavailable (wrapped) when it could not be judged.
type Checker interface {
	Check(ctx context.Context, r Request, now time.Time) (reason string, err error)
}

// Options configure a Verifier.
type Options struct {
	WebMode, AndroidMode, IOSMode string
	Web, Android, IOS             Checker
	Guard                         ratelimit.ProofGuard
	Challenges                    Challenges
	// SourceHourly is how many checks and challenges a source may spend an
	// hour; zero means no cap.
	SourceHourly int
	Log          *slog.Logger
}

// Verifier runs the check.
type Verifier struct {
	modes    map[string]string
	checkers map[string]Checker
	guard    ratelimit.ProofGuard
	chal     Challenges
	perHour  int
	log      *slog.Logger
	now      func() time.Time
}

// New builds the verifier o describes. A mode that is not one of the three
// runs as enforce; a platform in monitor or enforce with no checker is an
// outage of that platform's check.
func New(o Options) *Verifier {
	log := o.Log
	if log == nil {
		log = slog.Default()
	}
	return &Verifier{
		modes:    map[string]string{Web: normMode(o.WebMode), Android: normMode(o.AndroidMode), IOS: normMode(o.IOSMode)},
		checkers: map[string]Checker{Web: o.Web, Android: o.Android, IOS: o.IOS},
		guard:    o.Guard, chal: o.Challenges, perHour: o.SourceHourly, log: log,
		now: func() time.Time { return time.Now().UTC() },
	}
}

// normMode is the mode a setting runs as: one that is not off, monitor or
// enforce runs as enforce.
func normMode(m string) string {
	switch m {
	case ModeOff, ModeMonitor, ModeEnforce:
		return m
	}
	return ModeEnforce
}

// Ready is nil when v is the verifier c describes: built, each platform in the
// mode c names, a checker for every platform that is not off, and the guard and
// challenge store the checks need. The server refuses to start otherwise, so a
// lost wiring cannot leave the check silently off.
func (v *Verifier) Ready(c config.HumanProof) error {
	if v == nil {
		return errors.New("proof: the verifier is not wired")
	}
	var problems []error
	want := map[string]string{Web: c.TurnstileMode, Android: c.PlayIntegrityMode, IOS: c.AppAttestMode}
	for _, platform := range []string{Web, Android, IOS} {
		if got, mode := v.modes[platform], normMode(want[platform]); got != mode {
			problems = append(problems, fmt.Errorf("%s runs in %s, the settings say %s", platform, got, mode))
		}
		if v.modes[platform] != ModeOff && v.checkers[platform] == nil {
			problems = append(problems, fmt.Errorf("%s is %s with no checker", platform, v.modes[platform]))
		}
	}
	anyOn := v.modes[Web] != ModeOff || v.modes[Android] != ModeOff || v.modes[IOS] != ModeOff
	if anyOn && v.guard == nil {
		problems = append(problems, errors.New("no proof guard"))
	}
	if v.modes[IOS] != ModeOff && v.chal == nil {
		problems = append(problems, errors.New("iOS is checked with no challenge store"))
	}
	if v.perHour != c.SourceHourly {
		problems = append(problems, fmt.Errorf("the hourly cap per source is %d, the settings say %d", v.perHour, c.SourceHourly))
	}
	return errors.Join(problems...)
}

// Mode is the mode platform runs in.
func (v *Verifier) Mode(platform string) string {
	if v == nil {
		return ModeEnforce
	}
	return v.modes[platform]
}

// strictest is the mode a request that names no known platform is judged by:
// the strictest of the three, since the platform is the caller's own claim.
func (v *Verifier) strictest() string {
	out := ModeOff
	for _, m := range v.modes {
		switch {
		case m == ModeEnforce:
			return ModeEnforce
		case m == ModeMonitor:
			out = ModeMonitor
		}
	}
	return out
}

// RequestHash is the hash a proof is bound to: base64url without padding of
// the SHA-256 of purpose, a newline and secret, the binding the request
// carries. Android sends it as the Play requestHash; iOS and web hash it again
// with their challenge or not at all (see ClientDataHash).
func RequestHash(purpose, secret string) string {
	sum := sha256.Sum256([]byte(purpose + "\n" + secret))
	return base64.RawURLEncoding.EncodeToString(sum[:])
}

// ClientDataHash is what an iOS client passes to App Attest as clientDataHash
// when it signs a code request: the SHA-256 of purpose, binding and the
// server's challenge, newline apart.
func ClientDataHash(purpose, binding, challenge string) []byte {
	sum := sha256.Sum256([]byte(purpose + "\n" + binding + "\n" + challenge))
	return sum[:]
}

// AttestPurpose binds an attestation to its challenge.
const AttestPurpose = "apparule-app-attest"

// AttestClientDataHash is the clientDataHash an iOS client attests its key with:
// the SHA-256 of the purpose and the server's challenge, newline apart.
func AttestClientDataHash(challenge string) []byte {
	sum := sha256.Sum256([]byte(AttestPurpose + "\n" + challenge))
	return sum[:]
}

func platformOf(raw string) string {
	switch p := strings.ToLower(strings.TrimSpace(raw)); p {
	case Web, Android, IOS:
		return p
	case "":
		return ""
	}
	return "?"
}

type check struct {
	mode, purpose, platform, status, decision, reason, clientError string
	err                                                            error
	// verdict and ageMS are a decoded Play Integrity verdict and how old its
	// request timestamp was, noted by the Android check for the log line.
	verdict *Verdict
	ageMS   int64
}

type notesKey struct{}

// withNotes lets a checker add what it learned to the log line of the check
// that called it.
func withNotes(ctx context.Context, c *check) context.Context {
	return context.WithValue(ctx, notesKey{}, c)
}

// noteVerdict records a decoded Play Integrity verdict, whether it passed or not.
func noteVerdict(ctx context.Context, v *Verdict, now time.Time) {
	c, _ := ctx.Value(notesKey{}).(*check)
	if c == nil || v == nil {
		return
	}
	c.verdict = v
	if v.TimestampMillis > 0 {
		c.ageMS = now.UnixMilli() - v.TimestampMillis
	}
}

// noteError records the error behind a reason that carries none of its own.
func noteError(ctx context.Context, err error) {
	if c, _ := ctx.Value(notesKey{}).(*check); c != nil && c.err == nil {
		c.err = err
	}
}

// Check runs the check for r. Off checks nothing and monitor never refuses.
// In enforce a proof that does not pass is refused with 403
// human_proof_required, one that could not be judged with 503
// human_proof_unavailable, and a source over its hourly cap with 429. A
// request naming no known platform is judged by the strictest mode of the
// three. A nil verifier is a check that was never wired, so it refuses with 503
// human_proof_unavailable and is logged at error level.
func (v *Verifier) Check(ctx context.Context, r Request) (Outcome, error) {
	if v == nil {
		return unwired(ctx)
	}
	platform := platformOf(r.Platform)
	mode := v.strictest()
	if platform == Web || platform == Android || platform == IOS {
		mode = v.modes[platform]
	}
	if mode == ModeOff {
		return Outcome{Status: StatusNotChecked}, nil
	}
	now := v.now()
	c := check{mode: mode, purpose: Purpose, platform: platform, clientError: cleanClientError(r.ClientError)}
	if c.platform == "" {
		c.platform = "none"
	}
	ctx = withNotes(ctx, &c)
	out, err := v.judge(ctx, r, platform, now, &c, func(ch Checker) (string, error) { return ch.Check(ctx, r, now) })
	out.CheckedAt = &now
	c.status, c.decision = out.Status, "allowed"
	if err != nil {
		c.decision = "rejected"
	}
	v.emit(ctx, c)
	return out, err
}

func (v *Verifier) judge(ctx context.Context, r Request, platform string, now time.Time, c *check, run func(Checker) (string, error)) (Outcome, error) {
	enforce := c.mode == ModeEnforce
	fail := func(reason string, status string, refusal *Refusal) (Outcome, error) {
		c.reason = reason
		if enforce {
			return Outcome{Status: status}, refusal
		}
		return Outcome{Status: status}, nil
	}
	if platform == "" || platform == "?" {
		reason := ReasonPlatformUnknown
		if platform == "" {
			reason = ReasonPlatformMissing
		}
		return fail(reason, StatusUnverified, refusedRequired(""))
	}
	if v.guard != nil && v.perHour > 0 {
		ok, err := v.guard.Hit(ctx, "check:"+sourceOf(r.Source), v.perHour, time.Hour)
		if err != nil {
			c.err = err
			return fail(ReasonVerifierSetup, StatusUnverified, refusedUnavailable())
		}
		if !ok {
			c.reason = "source_limit"
			if enforce {
				return Outcome{Status: StatusUnverified}, refusedRateLimited(now)
			}
			return Outcome{Status: StatusUnverified}, nil
		}
	}
	checker := v.checkers[platform]
	if checker == nil {
		c.err = errors.New("no checker configured")
		return fail(ReasonVerifierSetup, StatusUnverified, refusedUnavailable())
	}
	reason, err := run(checker)
	switch {
	case err != nil:
		c.err = err
		return fail(ReasonDecodeFailed, StatusUnverified, refusedUnavailable())
	case reason != "":
		status := StatusFailed
		switch reason {
		case ReasonTokenMissing, ReasonTokenError, ReasonProofMissing:
			status = StatusUnverified
		}
		return fail(reason, status, refusedRequired(reason))
	}
	return Outcome{Status: StatusPassed}, nil
}

// Attest registers an iPhone's App Attest key from its attestation, as the iOS
// mode says: off registers nothing, monitor registers and never refuses, enforce
// refuses an attestation that does not verify with 403 human_proof_required. A
// nil verifier refuses with 503 as Check does.
func (v *Verifier) Attest(ctx context.Context, r Request) (Outcome, error) {
	if v == nil {
		return unwired(ctx)
	}
	if v.modes[IOS] == ModeOff {
		return Outcome{Status: StatusNotChecked}, nil
	}
	now := v.now()
	c := check{mode: v.modes[IOS], purpose: AttestPurpose, platform: IOS + "_attest"}
	ctx = withNotes(ctx, &c)
	out, err := v.judge(ctx, r, IOS, now, &c, func(ch Checker) (string, error) {
		reg, ok := ch.(Registrar)
		if !ok {
			return "", errors.New("the iOS checker cannot register keys")
		}
		return reg.Register(ctx, r, now)
	})
	out.CheckedAt = &now
	c.status, c.decision = out.Status, "allowed"
	if err != nil {
		c.decision = "rejected"
	}
	v.emit(ctx, c)
	return out, err
}

// unwired is the answer of a verifier that was never built.
func unwired(ctx context.Context) (Outcome, error) {
	slog.ErrorContext(ctx, "human proof check", "event", "human_proof.checked", "outcome", StatusUnverified,
		"decision", "rejected", "reason", ReasonVerifierSetup, "error", "the proof verifier is not wired")
	return Outcome{Status: StatusUnverified}, refusedUnavailable()
}

func sourceOf(s string) string {
	if s == "" {
		return ratelimit.UnattributedSource
	}
	return s
}

func refusedRequired(reason string) *Refusal {
	r := &Refusal{
		Status:  http.StatusForbidden,
		Code:    CodeRequired,
		Message: "We couldn't confirm this request comes from a person. Reload the page or update the app and try again.",
	}
	switch reason {
	case ReasonKeyUnknown, ReasonChallengeStale:
		r.Details = map[string]any{"reason": reason}
	}
	return r
}

// refusedRateLimited is the 429 for a source over its hourly cap: the cap is
// counted in fixed clock hours, so the wait is what is left of this one.
func refusedRateLimited(now time.Time) *Refusal {
	return &Refusal{
		Status: http.StatusTooManyRequests, Code: CodeRateLimited,
		Message: "Too many requests. Try again later.", RetryAfter: time.Hour - time.Duration(now.UnixNano())%time.Hour,
	}
}

func refusedUnavailable() *Refusal {
	return &Refusal{
		Status: http.StatusServiceUnavailable, Code: CodeUnavailable,
		Message: "We can't check this request right now. Try again in a few minutes.",
	}
}

// Challenge is the one-time value an iOS client binds its attestation or
// assertion to.
type Challenge struct {
	Value     string
	ExpiresIn time.Duration
}

// ChallengeTTL is how long an issued challenge lives.
const ChallengeTTL = 5 * time.Minute

const challengePrefix = "proof-challenge:"

// IssueChallenge makes a challenge for source. It counts toward the source's
// hourly cap like a check does.
func (v *Verifier) IssueChallenge(ctx context.Context, source string) (Challenge, error) {
	if v == nil || v.chal == nil {
		return Challenge{}, refusedUnavailable()
	}
	if v.guard != nil && v.perHour > 0 {
		ok, err := v.guard.Hit(ctx, "check:"+sourceOf(source), v.perHour, time.Hour)
		if err != nil {
			return Challenge{}, refusedUnavailable()
		}
		if !ok {
			return Challenge{}, refusedRateLimited(v.now())
		}
	}
	buf := make([]byte, 32)
	if _, err := rand.Read(buf); err != nil {
		return Challenge{}, refusedUnavailable()
	}
	value := base64.RawURLEncoding.EncodeToString(buf)
	if err := v.chal.Set(ctx, challengePrefix+value, true, ChallengeTTL); err != nil {
		return Challenge{}, refusedUnavailable()
	}
	return Challenge{Value: value, ExpiresIn: ChallengeTTL}, nil
}

// takeChallenge spends challenge: true only the first time and only while it
// lives.
func takeChallenge(ctx context.Context, c Challenges, challenge string) (bool, error) {
	if c == nil {
		return false, ErrUnavailable
	}
	var seen bool
	err := c.Take(ctx, challengePrefix+challenge, &seen)
	if errors.Is(err, ratelimit.ErrStateMiss) {
		return false, nil
	}
	if err != nil {
		return false, errors.Join(ErrUnavailable, err)
	}
	return true, nil
}

func equal(a, b string) bool { return subtle.ConstantTimeCompare([]byte(a), []byte(b)) == 1 }

// cleanClientError keeps a Play error name as the app sent it, in capitals,
// digits and underscores, at most 64 characters.
func cleanClientError(raw string) string {
	var b strings.Builder
	for _, r := range strings.TrimSpace(raw) {
		if b.Len() >= 64 {
			break
		}
		if (r >= 'A' && r <= 'Z') || (r >= '0' && r <= '9') || r == '_' {
			b.WriteRune(r)
		}
	}
	return b.String()
}

// emit writes the check's one log line; a token or attestation is never logged.
// An Android check also logs the decoded verdict field for field as Cueprise's
// Play Integrity check does, so a monitor period shows what enforce would refuse.
func (v *Verifier) emit(ctx context.Context, c check) {
	level := slog.LevelInfo
	switch {
	case c.err != nil && c.decision == "rejected":
		level = slog.LevelError
	case c.status != StatusPassed:
		level = slog.LevelWarn
	}
	attrs := []any{
		"event", "human_proof.checked", "mode", c.mode, "purpose", c.purpose, "platform", c.platform,
		"outcome", c.status, "decision", c.decision,
	}
	if c.reason != "" {
		attrs = append(attrs, "reason", c.reason)
	}
	if c.clientError != "" {
		attrs = append(attrs, "token_error", c.clientError)
	}
	if verdict := c.verdict; verdict != nil {
		attrs = append(attrs,
			"app_recognition_verdict", verdict.AppRecognition,
			"device_recognition_verdict", strings.Join(verdict.DeviceRecognition, ","),
			"app_licensing_verdict", verdict.AppLicensing,
			"request_package_name", verdict.RequestPackageName,
			"token_age_ms", c.ageMS,
		)
		if verdict.TestingResponse {
			attrs = append(attrs, "testing_response", true)
		}
	}
	if c.err != nil {
		attrs = append(attrs, "error", c.err.Error())
	}
	v.log.Log(ctx, level, "human proof check", attrs...)
}

// hashOf names a secret value in the guard without keeping it.
func hashOf(s string) string {
	sum := sha256.Sum256([]byte(s))
	return base64.RawURLEncoding.EncodeToString(sum[:])
}
