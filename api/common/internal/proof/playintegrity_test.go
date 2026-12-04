package proof

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
)

const (
	testPackage = "io.cuesoft.apparule"
	testBinding = "bindingbindingbindingbindingbindingbinding1"
)

type fakeDecoder struct {
	verdict *Verdict
	err     error
	tokens  []string
	block   chan struct{}
}

func (f *fakeDecoder) Decode(ctx context.Context, token string) (*Verdict, error) {
	f.tokens = append(f.tokens, token)
	if f.block != nil {
		select {
		case <-f.block:
		case <-ctx.Done():
			return nil, ctx.Err()
		}
	}
	return f.verdict, f.err
}

func goodVerdict() *Verdict {
	return &Verdict{
		RequestPackageName: testPackage, RequestHash: RequestHash(Purpose, testBinding),
		TimestampMillis: fixedNow.Add(-10 * time.Second).UnixMilli(), AppRecognition: "PLAY_RECOGNIZED",
		DeviceRecognition: []string{"MEETS_BASIC_INTEGRITY", "MEETS_DEVICE_INTEGRITY"}, AppLicensing: "LICENSED",
	}
}

func playFor(d Decoder) *PlayIntegrity {
	return &PlayIntegrity{Decoder: d, Package: testPackage, Guard: ratelimit.NewMemoryProofGuard()}
}

func TestPlayAcceptsAGoodVerdict(t *testing.T) {
	d := &fakeDecoder{verdict: goodVerdict()}
	reason, err := runCheck(t, playFor(d), Request{Token: "tok", Binding: testBinding})
	if reason != "" || err != nil || len(d.tokens) != 1 {
		t.Fatalf("%q %v %v", reason, err, d.tokens)
	}
}

func TestPlayRefusesABadVerdict(t *testing.T) {
	for name, tc := range map[string]struct {
		mutate func(*Verdict)
		want   string
	}{
		"another package":         {func(v *Verdict) { v.RequestPackageName = "com.evil.clone" }, ReasonPackageMismatch},
		"another request":         {func(v *Verdict) { v.RequestHash = RequestHash(Purpose, "another-binding") }, ReasonHashMismatch},
		"another purpose":         {func(v *Verdict) { v.RequestHash = RequestHash("cueprise-enrol", testBinding) }, ReasonHashMismatch},
		"no hash":                 {func(v *Verdict) { v.RequestHash = "" }, ReasonHashMismatch},
		"an old token":            {func(v *Verdict) { v.TimestampMillis = fixedNow.Add(-6 * time.Minute).UnixMilli() }, ReasonTimestampStale},
		"a token from the future": {func(v *Verdict) { v.TimestampMillis = fixedNow.Add(6 * time.Minute).UnixMilli() }, ReasonTimestampStale},
		"no timestamp":            {func(v *Verdict) { v.TimestampMillis = 0 }, ReasonTimestampStale},
		"an unrecognised app":     {func(v *Verdict) { v.AppRecognition = "UNRECOGNIZED_VERSION" }, ReasonAppNotRecognized},
		"an unevaluated app":      {func(v *Verdict) { v.AppRecognition = "UNEVALUATED" }, ReasonAppNotRecognized},
		"no device integrity":     {func(v *Verdict) { v.DeviceRecognition = []string{"MEETS_BASIC_INTEGRITY"} }, ReasonDeviceIntegrity},
		"an empty device verdict": {func(v *Verdict) { v.DeviceRecognition = nil }, ReasonDeviceIntegrity},
	} {
		t.Run(name, func(t *testing.T) {
			v := goodVerdict()
			tc.mutate(v)
			reason, err := runCheck(t, playFor(&fakeDecoder{verdict: v}), Request{Token: "tok", Binding: testBinding})
			if reason != tc.want || err != nil {
				t.Fatalf("%q %v, want %q", reason, err, tc.want)
			}
		})
	}
}

func TestPlayDoesNotJudgeTheLicensingVerdict(t *testing.T) {
	v := goodVerdict()
	v.AppLicensing = "UNLICENSED"
	if reason, _ := runCheck(t, playFor(&fakeDecoder{verdict: v}), Request{Token: "tok", Binding: testBinding}); reason != "" {
		t.Fatalf("%q", reason)
	}
}

func TestPlayRefusesAMissingToken(t *testing.T) {
	d := &fakeDecoder{verdict: goodVerdict()}
	reason, _ := runCheck(t, playFor(d), Request{Binding: testBinding})
	if reason != ReasonTokenMissing || len(d.tokens) != 0 {
		t.Fatalf("%q after %d decodes", reason, len(d.tokens))
	}
	reason, _ = runCheck(t, playFor(d), Request{ClientError: "API_NOT_AVAILABLE", Binding: testBinding})
	if reason != ReasonTokenError {
		t.Fatalf("a client error: %q", reason)
	}
}

func TestPlayRefusesAnOversizedTokenWithoutDecoding(t *testing.T) {
	d := &fakeDecoder{verdict: goodVerdict()}
	reason, _ := runCheck(t, playFor(d), Request{Token: strings.Repeat("a", maxPlayToken+1), Binding: testBinding})
	if reason != ReasonTokenTooLong || len(d.tokens) != 0 {
		t.Fatalf("%q after %d decodes", reason, len(d.tokens))
	}
}

func TestPlayRefusesAReusedToken(t *testing.T) {
	p := playFor(&fakeDecoder{verdict: goodVerdict()})
	if reason, _ := runCheck(t, p, Request{Token: "tok", Binding: testBinding}); reason != "" {
		t.Fatalf("first use: %q", reason)
	}
	if reason, err := runCheck(t, p, Request{Token: "tok", Binding: testBinding}); reason != ReasonTokenReused || err != nil {
		t.Fatalf("second use: %q %v", reason, err)
	}
}

func TestPlayDoesNotSpendATokenAVerdictRefused(t *testing.T) {
	v := goodVerdict()
	d := &fakeDecoder{verdict: v}
	p := playFor(d)
	v.AppRecognition = "UNRECOGNIZED_VERSION"
	if reason, _ := runCheck(t, p, Request{Token: "tok", Binding: testBinding}); reason != ReasonAppNotRecognized {
		t.Fatalf("%q", reason)
	}
	v.AppRecognition = "PLAY_RECOGNIZED"
	if reason, _ := runCheck(t, p, Request{Token: "tok", Binding: testBinding}); reason != "" {
		t.Fatalf("a refused token is not used up: %q", reason)
	}
}

func TestPlayTokenGoogleRefusesIsTheCallers(t *testing.T) {
	d := &fakeDecoder{err: errors.Join(ErrTokenRejected, errors.New("bad token"))}
	if reason, err := runCheck(t, playFor(d), Request{Token: "tok", Binding: testBinding}); reason != ReasonTokenRejected || err != nil {
		t.Fatalf("%q %v", reason, err)
	}
}

func TestPlayAVerdictThatCannotBeReadIsAnOutage(t *testing.T) {
	for name, d := range map[string]*fakeDecoder{
		"error":      {err: errors.New("quota exceeded")},
		"no verdict": {},
	} {
		if _, err := runCheck(t, playFor(d), Request{Token: "tok", Binding: testBinding}); !errors.Is(err, ErrUnavailable) {
			t.Fatalf("%s: %v", name, err)
		}
	}
	if _, err := runCheck(t, playFor(nil), Request{Token: "tok", Binding: testBinding}); !errors.Is(err, ErrUnavailable) {
		t.Fatalf("no decoder: %v", err)
	}
}

func TestPlayADecodeThatHangsIsAnOutageAfterItsTimeout(t *testing.T) {
	d := &fakeDecoder{block: make(chan struct{})}
	t.Cleanup(func() { close(d.block) })
	ctx, cancel := context.WithTimeout(context.Background(), DecodeTimeout+2*time.Second)
	defer cancel()
	start := time.Now()
	_, err := playFor(d).Check(ctx, Request{Token: "tok", Binding: testBinding}, fixedNow)
	if !errors.Is(err, ErrUnavailable) || time.Since(start) > DecodeTimeout+time.Second {
		t.Fatalf("%v after %v", err, time.Since(start))
	}
}

// The Google decoder reads the API's own JSON.
func TestGoogleDecodesTheAPIsPayload(t *testing.T) {
	var gotPath, gotBody string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		gotPath = r.URL.Path
		b, _ := io.ReadAll(r.Body)
		gotBody = string(b)
		if strings.Contains(gotBody, "bad") {
			w.WriteHeader(http.StatusBadRequest)
			_, _ = w.Write([]byte(`{"error":{"code":400,"message":"Token is invalid","status":"INVALID_ARGUMENT"}}`))
			return
		}
		if strings.Contains(gotBody, "boom") {
			w.WriteHeader(http.StatusInternalServerError)
			return
		}
		_ = json.NewEncoder(w).Encode(map[string]any{"tokenPayloadExternal": map[string]any{
			"requestDetails":  map[string]any{"requestPackageName": testPackage, "requestHash": "h", "timestampMillis": "1700000000000"},
			"appIntegrity":    map[string]any{"appRecognitionVerdict": "PLAY_RECOGNIZED"},
			"deviceIntegrity": map[string]any{"deviceRecognitionVerdict": []string{"MEETS_DEVICE_INTEGRITY"}},
			"accountDetails":  map[string]any{"appLicensingVerdict": "LICENSED"},
			"testingDetails":  map[string]any{"isTestingResponse": true},
		}})
	}))
	t.Cleanup(srv.Close)
	g := NewGoogle("verifier@play-project.iam.gserviceaccount.com", testPackage).WithEndpoint(srv.URL, srv.Client())
	v, err := g.Decode(context.Background(), "good-token")
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasSuffix(gotPath, "/"+testPackage+":decodeIntegrityToken") || !strings.Contains(gotBody, "good-token") {
		t.Fatalf("request: %s %s", gotPath, gotBody)
	}
	if v.RequestPackageName != testPackage || v.RequestHash != "h" || v.TimestampMillis != 1700000000000 ||
		v.AppRecognition != "PLAY_RECOGNIZED" || len(v.DeviceRecognition) != 1 || v.AppLicensing != "LICENSED" || !v.TestingResponse {
		t.Fatalf("verdict %+v", v)
	}
	if _, err := g.Decode(context.Background(), "bad-token"); !errors.Is(err, ErrTokenRejected) {
		t.Fatalf("a 400 is the token being refused: %v", err)
	}
	if _, err := g.Decode(context.Background(), "boom-token"); err == nil || errors.Is(err, ErrTokenRejected) {
		t.Fatalf("a 500 is an outage, not the token being refused: %v", err)
	}
}
