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
