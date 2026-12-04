package proof

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
)

func TestFromConfigBuildsOnlyTheChecksTheModesAsk(t *testing.T) {
	var calls int
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls++
		_ = r.ParseForm()
		ok := r.PostForm.Get("secret") == "the-secret" && r.PostForm.Get("response") == "good"
		_ = json.NewEncoder(w).Encode(siteverify{Success: ok, ChallengeTS: time.Now().UTC().Format(time.RFC3339), Hostname: "app.example.com", Action: TurnstileAction})
	}))
	defer srv.Close()

	guard := ratelimit.NewMemoryProofGuard()
	v := FromConfig(config.HumanProof{
		TurnstileMode: config.ProofEnforce, TurnstileSecret: "the-secret", TurnstileHostnames: []string{"app.example.com"}, TurnstileVerifyURL: srv.URL,
		PlayIntegrityMode: config.ProofOff, AppAttestMode: config.ProofOff, SourceHourly: 5,
	}, nil, ratelimit.NewSSOStore(nil), guard)

	if got := []string{v.Mode(Web), v.Mode(Android), v.Mode(IOS)}; got[0] != ModeEnforce || got[1] != ModeOff || got[2] != ModeOff {
		t.Fatalf("modes %v", got)
	}
	ctx := context.Background()
	if out, err := v.Check(ctx, Request{Platform: Web, Token: "good", Source: "s"}); err != nil || out.Status != StatusPassed {
		t.Fatalf("a good web token: %+v %v", out, err)
	}
	if _, err := v.Check(ctx, Request{Platform: Web, Token: "bad", Source: "s"}); refusal(t, err).Code != CodeRequired {
		t.Fatal("a bad web token was not refused")
	}
	calls = 0
	if out, err := v.Check(ctx, Request{Platform: Android, Token: "x", Source: "s"}); err != nil || out.Status != StatusNotChecked || calls != 0 {
		t.Fatalf("android off: %+v %v, siteverify called %d times", out, err, calls)
	}
	if out, err := v.Check(ctx, Request{Platform: IOS, Source: "s"}); err != nil || out.Status != StatusNotChecked {
		t.Fatalf("ios off: %+v %v", out, err)
	}
}

func TestFromConfigWiresAndroidAndIOSWhenAsked(t *testing.T) {
	v := FromConfig(config.HumanProof{
		TurnstileMode: config.ProofOff, PlayIntegrityMode: config.ProofMonitor, PlayIntegrityServiceAccount: "v@p.iam.gserviceaccount.com", PlayIntegrityPackage: "io.cuesoft.apparule",
		AppAttestMode: config.ProofEnforce, AppAttestAppID: "ABCDE12345.io.cuesoft.apparule", AppAttestEnvironment: config.AppAttestProduction, SourceHourly: 5,
	}, nil, ratelimit.NewSSOStore(nil), ratelimit.NewMemoryProofGuard())
	if v.checkers[Web] != nil || v.checkers[Android] == nil || v.checkers[IOS] == nil {
		t.Fatalf("checkers %+v", v.checkers)
	}
	if v.Mode(Android) != ModeMonitor || v.Mode(IOS) != ModeEnforce {
		t.Fatal("modes not carried")
	}
}
