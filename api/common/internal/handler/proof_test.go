package handler

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/proof"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
)

type recordingChecker struct {
	reason   string
	err      error
	requests []proof.Request
	attests  []proof.Request
}

func (c *recordingChecker) Check(_ context.Context, r proof.Request, _ time.Time) (string, error) {
	c.requests = append(c.requests, r)
	return c.reason, c.err
}

func (c *recordingChecker) Register(_ context.Context, r proof.Request, _ time.Time) (string, error) {
	c.attests = append(c.attests, r)
	return c.reason, c.err
}

func proofHandler(svc *fakeAuthService, mode string, c *recordingChecker, perHour int) *AuthHandler {
	store := ratelimit.NewMemorySSOStore()
	v := proof.New(proof.Options{WebMode: mode, AndroidMode: mode, IOSMode: mode, Web: c, Android: c, IOS: c,
		Guard: ratelimit.NewMemoryProofGuard(), Challenges: store, SourceHourly: perHour})
	return testAuthHandler(svc).WithProof(v)
}

const codeBody = `{"email":"a@example.com","binding":"` + testBinding + `"`

func TestCodeRequestWithoutProofIsRefusedInEnforceBeforeAnythingIsSent(t *testing.T) {
	svc := &fakeAuthService{}
	h := proofHandler(svc, "enforce", &recordingChecker{}, 100)
	for name, body := range map[string]string{
		"no proof field":      codeBody + `}`,
		"an empty proof":      codeBody + `,"proof":{}}`,
		"a null proof":        codeBody + `,"proof":null}`,
		"an unknown platform": codeBody + `,"proof":{"platform":"toaster","token":"t"}}`,
	} {
		rec := emailPost(h, h.EmailCodeRequest, body, testWeb)
		if rec.Code != http.StatusForbidden || !strings.Contains(rec.Body.String(), `"code":"human_proof_required"`) {
			t.Fatalf("%s: %d %s", name, rec.Code, rec.Body)
		}
	}
	if len(svc.codeRequests) != 0 {
		t.Fatalf("a code was requested without a proof: %v", svc.codeRequests)
	}
}

func TestCodeRequestPassesThePlatformsEvidenceToItsCheck(t *testing.T) {
	svc := &fakeAuthService{}
	c := &recordingChecker{}
	h := proofHandler(svc, "enforce", c, 100)
	rec := emailPost(h, h.EmailCodeRequest, codeBody+`,"proof":{"platform":"android","token":"play-token","error":"X"}}`, testWeb)
	if rec.Code != http.StatusAccepted || len(svc.codeRequests) != 1 {
		t.Fatalf("%d %s", rec.Code, rec.Body)
	}
	got := c.requests[0]
	if got.Platform != "android" || got.Token != "play-token" || got.Binding != testBinding || got.Source == "" {
		t.Fatalf("checker saw %+v", got)
	}
	emailPost(h, h.EmailCodeRequest, codeBody+`,"proof":{"platform":"ios","key_id":"k","challenge":"c","assertion":"a"}}`, testWeb)
	if ios := c.requests[1]; ios.KeyID != "k" || ios.Challenge != "c" || ios.Assertion != "a" {
		t.Fatalf("iOS evidence: %+v", ios)
	}
}

func TestCodeRequestIsRefusedWhenTheProofFailsInEnforceAndAllowedInMonitor(t *testing.T) {
	failing := &recordingChecker{reason: proof.ReasonTokenRejected}
	body := codeBody + `,"proof":{"platform":"web","token":"t"}}`

	svc := &fakeAuthService{}
	h := proofHandler(svc, "enforce", failing, 100)
	if rec := emailPost(h, h.EmailCodeRequest, body, testWeb); rec.Code != http.StatusForbidden || len(svc.codeRequests) != 0 {
		t.Fatalf("enforce: %d %s, %d codes", rec.Code, rec.Body, len(svc.codeRequests))
	}
	svc = &fakeAuthService{}
	h = proofHandler(svc, "monitor", failing, 100)
	if rec := emailPost(h, h.EmailCodeRequest, body, testWeb); rec.Code != http.StatusAccepted || len(svc.codeRequests) != 1 {
		t.Fatalf("monitor: %d %s, %d codes", rec.Code, rec.Body, len(svc.codeRequests))
	}
	svc = &fakeAuthService{}
	untouched := &recordingChecker{reason: proof.ReasonTokenRejected}
	h = proofHandler(svc, "off", untouched, 100)
	if rec := emailPost(h, h.EmailCodeRequest, codeBody+`}`, testWeb); rec.Code != http.StatusAccepted || len(untouched.requests) != 0 {
		t.Fatalf("off: %d %s", rec.Code, rec.Body)
	}
}

func TestCodeRequestAnswersAnOutageWith503AndASpentSourceWith429(t *testing.T) {
	svc := &fakeAuthService{}
	h := proofHandler(svc, "enforce", &recordingChecker{err: errors.Join(proof.ErrUnavailable, errors.New("down"))}, 100)
	rec := emailPost(h, h.EmailCodeRequest, codeBody+`,"proof":{"platform":"web","token":"t"}}`, testWeb)
	if rec.Code != http.StatusServiceUnavailable || !strings.Contains(rec.Body.String(), "human_proof_unavailable") {
		t.Fatalf("%d %s", rec.Code, rec.Body)
	}
	h = proofHandler(svc, "enforce", &recordingChecker{}, 1)
	body := codeBody + `,"proof":{"platform":"web","token":"t"}}`
	emailPost(h, h.EmailCodeRequest, body, testWeb)
	rec = emailPost(h, h.EmailCodeRequest, body, testWeb)
	wait, _ := strconv.Atoi(rec.Header().Get("Retry-After"))
	if rec.Code != http.StatusTooManyRequests || wait < 1 || wait > 3600 {
		t.Fatalf("%d retry-after %q: %s", rec.Code, rec.Header().Get("Retry-After"), rec.Body)
	}
}

func TestCodeRequestDetailsTellAnIPhoneToRegisterAgain(t *testing.T) {
	h := proofHandler(&fakeAuthService{}, "enforce", &recordingChecker{reason: proof.ReasonKeyUnknown}, 100)
	rec := emailPost(h, h.EmailCodeRequest, codeBody+`,"proof":{"platform":"ios","key_id":"k","challenge":"c","assertion":"a"}}`, testWeb)
	if rec.Code != http.StatusForbidden || !strings.Contains(rec.Body.String(), `"reason":"key_unknown"`) {
		t.Fatalf("%d %s", rec.Code, rec.Body)
	}
}

func TestVerifyIsNotAskedForAProof(t *testing.T) {
	svc := &fakeAuthService{}
	h := proofHandler(svc, "enforce", &recordingChecker{reason: proof.ReasonTokenRejected}, 100)
	rec := emailPost(h, h.EmailCodeVerify, `{"email":"a@example.com","code":"123456","binding":"`+testBinding+`"}`, testWeb)
	if rec.Code != http.StatusOK || svc.verifyCalls != 1 {
		t.Fatalf("%d %s", rec.Code, rec.Body)
	}
}

func TestChallengeEndpointIssuesAOneTimeChallenge(t *testing.T) {
	h := proofHandler(&fakeAuthService{}, "enforce", &recordingChecker{}, 100)
	rec := emailPost(h, h.ProofChallenge, ``, testWeb)
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"expires_in":300`) || rec.Header().Get("Cache-Control") != "no-store" {
		t.Fatalf("%d %s", rec.Code, rec.Body)
	}
	other := emailPost(h, h.ProofChallenge, ``, "https://evil.example.com")
	if other.Code != http.StatusForbidden {
		t.Fatalf("a foreign origin: %d", other.Code)
	}
	if rec := emailPost(testAuthHandler(&fakeAuthService{}), testAuthHandler(&fakeAuthService{}).ProofChallenge, ``, testWeb); rec.Code != http.StatusServiceUnavailable {
		t.Fatalf("no verifier: %d", rec.Code)
	}
}

func TestAttestEndpointRegistersInEnforceAndRefusesABadAttestation(t *testing.T) {
	c := &recordingChecker{}
	h := proofHandler(&fakeAuthService{}, "enforce", c, 100)
	body := `{"key_id":"k","challenge":"c","attestation":"` + strings.Repeat("A", 8000) + `"}`
	if rec := emailPost(h, h.ProofAttest, body, testWeb); rec.Code != http.StatusNoContent || len(c.attests) != 1 || c.attests[0].KeyID != "k" {
		t.Fatalf("%d %s", rec.Code, rec.Body)
	}
	c.reason = proof.ReasonAttestationBad
	if rec := emailPost(h, h.ProofAttest, body, testWeb); rec.Code != http.StatusForbidden {
		t.Fatalf("bad attestation: %d", rec.Code)
	}
	huge := `{"key_id":"k","challenge":"c","attestation":"` + strings.Repeat("A", maxAttestBody) + `"}`
	if rec := emailPost(h, h.ProofAttest, huge, testWeb); rec.Code != http.StatusBadRequest {
		t.Fatalf("oversized: %d", rec.Code)
	}
}

func TestAttestEndpointDoesNothingWhileTheIOSCheckIsOffAndNeverRefusesInMonitor(t *testing.T) {
	c := &recordingChecker{reason: proof.ReasonAttestationBad}
	body := `{"key_id":"k","challenge":"c","attestation":"AAAA"}`
	off := proofHandler(&fakeAuthService{}, "off", c, 100)
	if rec := emailPost(off, off.ProofAttest, body, testWeb); rec.Code != http.StatusNoContent || len(c.attests) != 0 {
		t.Fatalf("off: %d, %d attests", rec.Code, len(c.attests))
	}
	monitor := proofHandler(&fakeAuthService{}, "monitor", c, 100)
	if rec := emailPost(monitor, monitor.ProofAttest, body, testWeb); rec.Code != http.StatusNoContent || len(c.attests) != 1 {
		t.Fatalf("monitor: %d, %d attests", rec.Code, len(c.attests))
	}
}

type fixedDecoder struct{ verdict *proof.Verdict }

func (d fixedDecoder) Decode(context.Context, string) (*proof.Verdict, error) { return d.verdict, nil }

func androidHandler(svc *fakeAuthService) *AuthHandler {
	verdict := &proof.Verdict{
		RequestPackageName: "io.cuesoft.apparule", RequestHash: proof.RequestHash(proof.Purpose, testBinding),
		TimestampMillis: time.Now().UnixMilli(), AppRecognition: "PLAY_RECOGNIZED", DeviceRecognition: []string{"MEETS_DEVICE_INTEGRITY"},
	}
	guard := ratelimit.NewMemoryProofGuard()
	v := proof.New(proof.Options{
		WebMode: "off", AndroidMode: "enforce", IOSMode: "off", Guard: guard, SourceHourly: 100,
		Android: &proof.PlayIntegrity{Decoder: fixedDecoder{verdict}, Package: "io.cuesoft.apparule", Guard: guard},
	})
	return testAuthHandler(svc).WithProof(v)
}

func TestCodeRequestTakesAPlayTokenOfSixteenKiBInTheBody(t *testing.T) {
	svc := &fakeAuthService{}
	h := androidHandler(svc)
	for name, size := range map[string]int{"a 3600 byte token": 3600, "a 4000 byte token": 4000, "a 12000 byte token": 12000, "a 16 KiB token": 16 << 10} {
		body := codeBody + `,"proof":{"platform":"android","token":"` + strings.Repeat("a", size-1) + name[2:3] + `"}}`
		rec := emailPost(h, h.EmailCodeRequest, body, testWeb)
		if rec.Code != http.StatusAccepted {
			t.Fatalf("%s: %d %s", name, rec.Code, rec.Body)
		}
	}
	if len(svc.codeRequests) != 4 {
		t.Fatalf("%d codes requested", len(svc.codeRequests))
	}
}

func TestCodeRequestWithATokenOverItsCapIsTheProofsRefusalNotABodyError(t *testing.T) {
	svc := &fakeAuthService{}
	h := androidHandler(svc)
	body := codeBody + `,"proof":{"platform":"android","token":"` + strings.Repeat("a", 16<<10+1) + `"}}`
	rec := emailPost(h, h.EmailCodeRequest, body, testWeb)
	if rec.Code != http.StatusForbidden || !strings.Contains(rec.Body.String(), "human_proof_required") || len(svc.codeRequests) != 0 {
		t.Fatalf("%d %s", rec.Code, rec.Body)
	}
}

func TestCodeRequestBodyIsStillBounded(t *testing.T) {
	svc := &fakeAuthService{}
	h := androidHandler(svc)
	body := codeBody + `,"proof":{"platform":"android","token":"` + strings.Repeat("a", maxCodeRequestBody) + `"}}`
	if rec := emailPost(h, h.EmailCodeRequest, body, testWeb); rec.Code != http.StatusBadRequest || len(svc.codeRequests) != 0 {
		t.Fatalf("%d", rec.Code)
	}
	if maxCodeRequestBody < 16<<10+1024 {
		t.Fatalf("the body cap %d does not fit a 16 KiB token", maxCodeRequestBody)
	}
}

func TestVerifyKeepsItsSmallBody(t *testing.T) {
	h := testAuthHandler(&fakeAuthService{})
	body := `{"email":"a@example.com","code":"123456","binding":"` + testBinding + `","pad":"` + strings.Repeat("a", 5000) + `"}`
	if rec := emailPost(h, h.EmailCodeVerify, body, testWeb); rec.Code != http.StatusBadRequest {
		t.Fatalf("%d", rec.Code)
	}
}

func TestCodeRequestWithNoVerifierIsAnOutageWheneverAModeIsOn(t *testing.T) {
	for _, tc := range []struct {
		name  string
		modes [3]string
		want  int
	}{
		{"all off", [3]string{"off", "off", "off"}, http.StatusAccepted},
		{"unset", [3]string{"", "", ""}, http.StatusAccepted},
		{"web monitor", [3]string{"monitor", "off", "off"}, http.StatusServiceUnavailable},
		{"android enforce", [3]string{"off", "enforce", "off"}, http.StatusServiceUnavailable},
		{"ios monitor", [3]string{"off", "off", "monitor"}, http.StatusServiceUnavailable},
		{"a mistyped mode", [3]string{"enfroce", "off", "off"}, http.StatusServiceUnavailable},
	} {
		svc := &fakeAuthService{}
		h := testAuthHandler(svc)
		h.cfg.HumanProof.TurnstileMode, h.cfg.HumanProof.PlayIntegrityMode, h.cfg.HumanProof.AppAttestMode = tc.modes[0], tc.modes[1], tc.modes[2]
		rec := emailPost(h, h.EmailCodeRequest, codeBody+`}`, testWeb)
		if rec.Code != tc.want || (tc.want != http.StatusAccepted) != (len(svc.codeRequests) == 0) {
			t.Fatalf("%s: %d %s, %d codes", tc.name, rec.Code, rec.Body, len(svc.codeRequests))
		}
		if tc.want == http.StatusServiceUnavailable && !strings.Contains(rec.Body.String(), "human_proof_unavailable") {
			t.Fatalf("%s: %s", tc.name, rec.Body)
		}
	}
}

func TestAVerifierLostByWithProofNilFailsClosed(t *testing.T) {
	svc := &fakeAuthService{}
	h := proofHandler(svc, "enforce", &recordingChecker{}, 100).WithProof(nil)
	h.cfg.HumanProof.TurnstileMode = "enforce"
	if rec := emailPost(h, h.EmailCodeRequest, codeBody+`,"proof":{"platform":"web","token":"t"}}`, testWeb); rec.Code != http.StatusServiceUnavailable || len(svc.codeRequests) != 0 {
		t.Fatalf("%d %s", rec.Code, rec.Body)
	}
	attest := emailPost(h, h.ProofAttest, `{"key_id":"k","challenge":"c","attestation":"AAAA"}`, testWeb)
	if attest.Code != http.StatusServiceUnavailable {
		t.Fatalf("attest with no verifier: %d", attest.Code)
	}
}

func TestRefusalsRoundTheWaitUpToWholeSeconds(t *testing.T) {
	for wait, want := range map[time.Duration]string{time.Hour: "3600", 1500 * time.Millisecond: "2", time.Millisecond: "1", 2 * time.Second: "2"} {
		rec := httptest.NewRecorder()
		writeRefusal(rec, httptest.NewRequest(http.MethodPost, "/x", nil), &proof.Refusal{Status: http.StatusTooManyRequests, Code: "rate_limited", Message: "m", RetryAfter: wait})
		if got := rec.Header().Get("Retry-After"); got != want {
			t.Fatalf("%v: Retry-After %q, want %q", wait, got, want)
		}
	}
	rec := httptest.NewRecorder()
	writeRefusal(rec, httptest.NewRequest(http.MethodPost, "/x", nil), &proof.Refusal{Status: http.StatusForbidden, Code: "c", Message: "m"})
	if rec.Header().Get("Retry-After") != "" {
		t.Fatal("a refusal with no wait sent Retry-After")
	}
}
