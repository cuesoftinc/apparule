package config

import (
	"strings"
	"testing"
)

func proofEnv(t *testing.T, kv map[string]string) HumanProof {
	t.Helper()
	for _, name := range []string{"TURNSTILE_MODE", "TURNSTILE_SECRET_KEY", "TURNSTILE_HOSTNAMES", "TURNSTILE_VERIFY_URL",
		"PLAY_INTEGRITY_MODE", "PLAY_INTEGRITY_SERVICE_ACCOUNT", "PLAY_INTEGRITY_PACKAGE_NAME",
		"APP_ATTEST_MODE", "APP_ATTEST_APP_ID", "APP_ATTEST_ENVIRONMENT", "HUMAN_PROOF_SOURCE_HOURLY_LIMIT"} {
		t.Setenv(name, "")
	}
	for k, v := range kv {
		t.Setenv(k, v)
	}
	return loadHumanProof("https://app.example.com")
}

func problems(h HumanProof, cloudRun bool) string {
	h.settle(cloudRun)
	return strings.Join(h.validate(cloudRun, true), "; ")
}

func problemsWithoutRedis(h HumanProof, cloudRun bool) string {
	h.settle(cloudRun)
	return strings.Join(h.validate(cloudRun, false), "; ")
}

func TestUnsetModesAreOffOffCloudRunAndRefusedOnIt(t *testing.T) {
	h := proofEnv(t, nil)
	if got := problems(h, false); got != "" {
		t.Fatalf("off Cloud Run: %s", got)
	}
	if h2 := h; func() bool {
		h2.settle(false)
		return h2.TurnstileMode != ProofOff || h2.PlayIntegrityMode != ProofOff || h2.AppAttestMode != ProofOff
	}() {
		t.Fatal("unset modes did not settle to off")
	}
	got := problems(h, true)
	for _, name := range []string{"TURNSTILE_MODE", "PLAY_INTEGRITY_MODE", "APP_ATTEST_MODE"} {
		if !strings.Contains(got, name) {
			t.Fatalf("Cloud Run with %s unset is not refused: %s", name, got)
		}
	}
	if got := problemsWithoutRedis(h, true); strings.Contains(got, "REDIS_HOST") {
		t.Fatalf("unset modes are not enforce, so they ask for no Redis: %s", got)
	}
}

func TestEachModeNeedsItsOwnSettings(t *testing.T) {
	for _, mode := range []string{"monitor", "enforce"} {
		h := proofEnv(t, map[string]string{"TURNSTILE_MODE": mode, "PLAY_INTEGRITY_MODE": mode, "APP_ATTEST_MODE": mode})
		got := problems(h, true)
		for _, want := range []string{"TURNSTILE_SECRET_KEY", "PLAY_INTEGRITY_SERVICE_ACCOUNT", "APP_ATTEST_APP_ID"} {
			if !strings.Contains(got, want) {
				t.Fatalf("%s without %s: %s", mode, want, got)
			}
		}
	}
	h := proofEnv(t, map[string]string{
		"TURNSTILE_MODE": "enforce", "TURNSTILE_SECRET_KEY": "s",
		"PLAY_INTEGRITY_MODE": " Enforce ", "PLAY_INTEGRITY_SERVICE_ACCOUNT": "v@play-project.iam.gserviceaccount.com",
		"APP_ATTEST_MODE": "monitor", "APP_ATTEST_APP_ID": "ABCDE12345.io.cuesoft.apparule",
	})
	if got := problems(h, true); got != "" {
		t.Fatalf("a full setup: %s", got)
	}
	if h.PlayIntegrityMode != ProofEnforce || h.PlayIntegrityPackage != DefaultPlayPackage || h.AppAttestEnvironment != AppAttestProduction || h.SourceHourly != 120 {
		t.Fatalf("defaults: %+v", h)
	}
}

func TestOffNeedsNoSettings(t *testing.T) {
	h := proofEnv(t, map[string]string{"TURNSTILE_MODE": "off", "PLAY_INTEGRITY_MODE": "off", "APP_ATTEST_MODE": "off"})
	if got := problems(h, true); got != "" {
		t.Fatalf("%s", got)
	}
}

func TestMistypedSettingsAreRefused(t *testing.T) {
	base := map[string]string{"TURNSTILE_MODE": "off", "PLAY_INTEGRITY_MODE": "off", "APP_ATTEST_MODE": "off"}
	for name, tc := range map[string]struct {
		set  map[string]string
		want string
	}{
		"a mistyped mode":        {map[string]string{"TURNSTILE_MODE": "enfroce"}, "TURNSTILE_MODE (off, monitor or enforce)"},
		"two accounts":           {map[string]string{"PLAY_INTEGRITY_SERVICE_ACCOUNT": "a@x.iam.gserviceaccount.com, b@x.iam.gserviceaccount.com"}, "one service account email"},
		"a named address":        {map[string]string{"PLAY_INTEGRITY_SERVICE_ACCOUNT": "Verifier <v@x.iam.gserviceaccount.com>"}, "one service account email"},
		"an app id no team":      {map[string]string{"APP_ATTEST_APP_ID": ".io.cuesoft.apparule"}, "APP_ATTEST_APP_ID"},
		"an app id no bundle":    {map[string]string{"APP_ATTEST_APP_ID": "ABCDE12345."}, "APP_ATTEST_APP_ID"},
		"an app id with a space": {map[string]string{"APP_ATTEST_APP_ID": "ABCDE12345.io cuesoft"}, "APP_ATTEST_APP_ID"},
		"an app id no dot":       {map[string]string{"APP_ATTEST_APP_ID": "ABCDE12345"}, "APP_ATTEST_APP_ID"},
		"another environment":    {map[string]string{"APP_ATTEST_ENVIRONMENT": "sandbox"}, "APP_ATTEST_ENVIRONMENT"},
		"a zero cap":             {map[string]string{"HUMAN_PROOF_SOURCE_HOURLY_LIMIT": "0"}, "HUMAN_PROOF_SOURCE_HOURLY_LIMIT"},
	} {
		kv := map[string]string{}
		for k, v := range base {
			kv[k] = v
		}
		for k, v := range tc.set {
			kv[k] = v
		}
		if got := problems(proofEnv(t, kv), true); !strings.Contains(got, tc.want) {
			t.Errorf("%s: %q does not name %q", name, got, tc.want)
		}
	}
}

func TestTheSiteverifyEndpointCannotBeMovedOnCloudRun(t *testing.T) {
	h := proofEnv(t, map[string]string{"TURNSTILE_MODE": "off", "PLAY_INTEGRITY_MODE": "off", "APP_ATTEST_MODE": "off", "TURNSTILE_VERIFY_URL": "http://localhost:9"})
	if got := problems(h, true); !strings.Contains(got, "TURNSTILE_VERIFY_URL") {
		t.Fatalf("%q", got)
	}
	if got := problems(h, false); got != "" {
		t.Fatalf("off Cloud Run: %q", got)
	}
}

func TestTurnstileHostnamesDefaultToTheWebAppsHost(t *testing.T) {
	h := proofEnv(t, nil)
	if len(h.TurnstileHostnames) != 1 || h.TurnstileHostnames[0] != "app.example.com" {
		t.Fatalf("%v", h.TurnstileHostnames)
	}
	h = proofEnv(t, map[string]string{"TURNSTILE_HOSTNAMES": "Apparule.com, www.apparule.com"})
	if len(h.TurnstileHostnames) != 2 || h.TurnstileHostnames[0] != "apparule.com" {
		t.Fatalf("%v", h.TurnstileHostnames)
	}
}

func TestEnforcingOnePlatformWhileAnotherIsWeakerWarns(t *testing.T) {
	h := proofEnv(t, map[string]string{"TURNSTILE_MODE": "enforce", "PLAY_INTEGRITY_MODE": "monitor", "APP_ATTEST_MODE": "off"})
	h.settle(true)
	w := h.warnings()
	if len(w) != 1 || !strings.Contains(w[0], "TURNSTILE_MODE") || !strings.Contains(w[0], "PLAY_INTEGRITY_MODE=monitor") {
		t.Fatalf("%v", w)
	}
	all := proofEnv(t, map[string]string{"TURNSTILE_MODE": "enforce", "PLAY_INTEGRITY_MODE": "enforce", "APP_ATTEST_MODE": "enforce"})
	if w := all.warnings(); len(w) != 0 {
		t.Fatalf("all enforce warns: %v", w)
	}
	none := proofEnv(t, map[string]string{"TURNSTILE_MODE": "monitor", "PLAY_INTEGRITY_MODE": "off", "APP_ATTEST_MODE": "off"})
	if w := none.warnings(); len(w) != 0 {
		t.Fatalf("no enforce warns: %v", w)
	}
}

func TestEnforceOnCloudRunNeedsRedis(t *testing.T) {
	complete := func(mode string) HumanProof {
		return proofEnv(t, map[string]string{
			"TURNSTILE_MODE": mode, "TURNSTILE_SECRET_KEY": "s",
			"PLAY_INTEGRITY_MODE": "monitor", "PLAY_INTEGRITY_SERVICE_ACCOUNT": "v@play-project.iam.gserviceaccount.com",
			"APP_ATTEST_MODE": "off",
		})
	}
	for _, mode := range []string{"enforce", "Enforce"} {
		if got := problemsWithoutRedis(complete(mode), true); !strings.Contains(got, "REDIS_HOST") {
			t.Fatalf("%q on Cloud Run without Redis is not refused: %q", mode, got)
		}
		if got := problems(complete(mode), true); got != "" {
			t.Fatalf("%q on Cloud Run with Redis is refused: %q", mode, got)
		}
	}
	for _, one := range []string{"TURNSTILE_MODE", "PLAY_INTEGRITY_MODE", "APP_ATTEST_MODE"} {
		h := proofEnv(t, map[string]string{
			"TURNSTILE_MODE": "monitor", "TURNSTILE_SECRET_KEY": "s",
			"PLAY_INTEGRITY_MODE": "monitor", "PLAY_INTEGRITY_SERVICE_ACCOUNT": "v@play-project.iam.gserviceaccount.com",
			"APP_ATTEST_MODE": "monitor", "APP_ATTEST_APP_ID": "ABCDE12345.io.cuesoft.apparule",
			one: "enforce",
		})
		if got := problemsWithoutRedis(h, true); !strings.Contains(got, "REDIS_HOST") {
			t.Fatalf("%s enforce without Redis on Cloud Run: %q", one, got)
		}
	}
}

func TestMonitorAndOffOnCloudRunNeedNoRedis(t *testing.T) {
	h := proofEnv(t, map[string]string{
		"TURNSTILE_MODE": "monitor", "TURNSTILE_SECRET_KEY": "s",
		"PLAY_INTEGRITY_MODE": "monitor", "PLAY_INTEGRITY_SERVICE_ACCOUNT": "v@play-project.iam.gserviceaccount.com",
		"APP_ATTEST_MODE": "off",
	})
	if got := problemsWithoutRedis(h, true); got != "" {
		t.Fatalf("monitor and off without Redis: %q", got)
	}
}

func TestEnforceOffCloudRunNeedsNoRedis(t *testing.T) {
	h := proofEnv(t, map[string]string{"TURNSTILE_MODE": "enforce", "TURNSTILE_SECRET_KEY": "s"})
	if got := problemsWithoutRedis(h, false); strings.Contains(got, "REDIS_HOST") {
		t.Fatalf("a local run without Redis is refused: %q", got)
	}
}
