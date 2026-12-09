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
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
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

func TestFromConfigCarriesEverySettingIntoItsCheck(t *testing.T) {
	guard, chal := ratelimit.NewMemoryProofGuard(), ratelimit.NewSSOStore(nil)
	db := &repository.DB{}
	v := FromConfig(config.HumanProof{
		TurnstileMode: config.ProofEnforce, TurnstileSecret: "sec", TurnstileHostnames: []string{"app.example.com", "www.example.com"}, TurnstileVerifyURL: "http://127.0.0.1:1/x",
		PlayIntegrityMode: config.ProofMonitor, PlayIntegrityServiceAccount: "v@p.iam.gserviceaccount.com", PlayIntegrityPackage: "io.cuesoft.other",
		AppAttestMode: config.ProofEnforce, AppAttestAppID: "TEAM123456.io.cuesoft.other", AppAttestEnvironment: config.AppAttestDevelopment,
		SourceHourly: 77,
	}, db, chal, guard)
	web, ok := v.checkers[Web].(*Turnstile)
	if !ok || web.Secret != "sec" || web.URL != "http://127.0.0.1:1/x" || web.Guard != ratelimit.ProofGuard(guard) ||
		len(web.Hostnames) != 2 || web.Hostnames[0] != "app.example.com" || web.Hostnames[1] != "www.example.com" {
		t.Fatalf("turnstile %+v", web)
	}
	android, ok := v.checkers[Android].(*PlayIntegrity)
	if !ok || android.Package != "io.cuesoft.other" || android.Guard != ratelimit.ProofGuard(guard) {
		t.Fatalf("play %+v", android)
	}
	g, ok := android.Decoder.(*Google)
	if !ok || g.pkg != "io.cuesoft.other" || g.account != "v@p.iam.gserviceaccount.com" {
		t.Fatalf("the decoder %+v", android.Decoder)
	}
	ios, ok := v.checkers[IOS].(*AppAttest)
	if !ok || ios.AppID != "TEAM123456.io.cuesoft.other" || ios.Environment != config.AppAttestDevelopment || ios.Challenges != Challenges(chal) {
		t.Fatalf("app attest %+v", ios)
	}
	if v.Mode(Web) != ModeEnforce || v.Mode(Android) != ModeMonitor || v.Mode(IOS) != ModeEnforce {
		t.Fatalf("modes %s %s %s", v.Mode(Web), v.Mode(Android), v.Mode(IOS))
	}
	if keys, ok := ios.Keys.(PostgresKeys); !ok || keys.DB != db {
		t.Fatalf("app attest keys %+v", ios.Keys)
	}
	if v.perHour != 77 || v.guard != ratelimit.ProofGuard(guard) || v.chal != Challenges(chal) {
		t.Fatalf("verifier %d %v %v", v.perHour, v.guard, v.chal)
	}
}

func TestFromConfigTurnstileRefusesAHostOutsideItsList(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_ = json.NewEncoder(w).Encode(siteverify{Success: true, ChallengeTS: time.Now().UTC().Format(time.RFC3339), Hostname: "app.example.com", Action: TurnstileAction})
	}))
	defer srv.Close()
	mk := func(hosts ...string) *Verifier {
		return FromConfig(config.HumanProof{TurnstileMode: config.ProofEnforce, TurnstileSecret: "s", TurnstileHostnames: hosts, TurnstileVerifyURL: srv.URL,
			PlayIntegrityMode: config.ProofOff, AppAttestMode: config.ProofOff, SourceHourly: 5}, nil, ratelimit.NewSSOStore(nil), ratelimit.NewMemoryProofGuard())
	}
	if _, err := mk("app.example.com").Check(context.Background(), Request{Platform: Web, Token: "t1", Source: "s"}); err != nil {
		t.Fatalf("its own host: %v", err)
	}
	if _, err := mk("other.example.com").Check(context.Background(), Request{Platform: Web, Token: "t2", Source: "s"}); err == nil {
		t.Fatal("a host outside the list passed")
	}
	if _, err := mk().Check(context.Background(), Request{Platform: Web, Token: "t3", Source: "s"}); err == nil {
		t.Fatal("an empty host list passed")
	}
}

func TestFromConfigSpendsATurnstileTokenOnce(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_ = json.NewEncoder(w).Encode(siteverify{Success: true, ChallengeTS: time.Now().UTC().Format(time.RFC3339), Hostname: "app.example.com", Action: TurnstileAction})
	}))
	defer srv.Close()
	v := FromConfig(config.HumanProof{TurnstileMode: config.ProofEnforce, TurnstileSecret: "s", TurnstileHostnames: []string{"app.example.com"}, TurnstileVerifyURL: srv.URL,
		PlayIntegrityMode: config.ProofOff, AppAttestMode: config.ProofOff, SourceHourly: 5}, nil, ratelimit.NewSSOStore(nil), ratelimit.NewMemoryProofGuard())
	if _, err := v.Check(context.Background(), Request{Platform: Web, Token: "same", Source: "s"}); err != nil {
		t.Fatal(err)
	}
	if _, err := v.Check(context.Background(), Request{Platform: Web, Token: "same", Source: "s"}); err == nil {
		t.Fatal("a token was spent twice: the guard is not wired into the check")
	}
}

func TestFromConfigCapsASourceAtItsHourlyLimit(t *testing.T) {
	v := FromConfig(config.HumanProof{TurnstileMode: config.ProofOff, PlayIntegrityMode: config.ProofOff, AppAttestMode: config.ProofEnforce,
		AppAttestAppID: "T.b", AppAttestEnvironment: config.AppAttestProduction, SourceHourly: 2}, nil, ratelimit.NewSSOStore(nil), ratelimit.NewMemoryProofGuard())
	// challenges count toward the cap: the third in the hour is refused
	for i := 0; i < 2; i++ {
		if _, err := v.IssueChallenge(context.Background(), "s"); err != nil {
			t.Fatalf("challenge %d: %v", i, err)
		}
	}
	if _, err := v.IssueChallenge(context.Background(), "s"); err == nil {
		t.Fatal("the hourly cap in the settings is not carried into the verifier")
	}
}

func TestFromConfigCarriesEachPlatformsModeNotJustEnforce(t *testing.T) {
	for _, mode := range []string{config.ProofMonitor, config.ProofOff} {
		v := FromConfig(config.HumanProof{
			TurnstileMode: mode, TurnstileSecret: "s", TurnstileHostnames: []string{"app.example.com"},
			PlayIntegrityMode: mode, PlayIntegrityServiceAccount: "v@p.iam.gserviceaccount.com", PlayIntegrityPackage: "io.cuesoft.other",
			AppAttestMode: mode, AppAttestAppID: "TEAM123456.io.cuesoft.other", AppAttestEnvironment: config.AppAttestProduction,
			SourceHourly: 5,
		}, nil, ratelimit.NewSSOStore(nil), ratelimit.NewMemoryProofGuard())
		for _, platform := range []string{Web, Android, IOS} {
			if got := v.Mode(platform); got != mode {
				t.Fatalf("%s runs in %q, the settings say %q", platform, got, mode)
			}
		}
	}
}
