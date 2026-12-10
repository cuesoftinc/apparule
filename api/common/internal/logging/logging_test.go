package logging

import (
	"bytes"
	"encoding/json"
	"errors"
	"log/slog"
	"testing"
)

func decode(t *testing.T, out *bytes.Buffer) map[string]any {
	t.Helper()
	var rec map[string]any
	if err := json.Unmarshal(out.Bytes(), &rec); err != nil {
		t.Fatalf("not one JSON line: %v: %q", err, out.String())
	}
	return rec
}

func TestEveryLevelCarriesItsCloudLoggingSeverityAndContractFields(t *testing.T) {
	cases := []struct {
		level          slog.Level
		severity, text string
	}{
		{slog.LevelDebug, "DEBUG", "DEBUG"},
		{slog.LevelInfo, "INFO", "INFO"},
		{slog.LevelWarn, "WARNING", "WARN"},
		{slog.LevelError, "ERROR", "ERROR"},
		{slog.LevelError + 4, "ERROR", "ERROR"},
	}
	for _, c := range cases {
		var out bytes.Buffer
		New(&out, "debug", ServiceCommon).Log(t.Context(), c.level, "line", "status", 500)
		rec := decode(t, &out)
		if rec["severity"] != c.severity || rec["SeverityText"] != c.text || rec["Body"] != "line" {
			t.Fatalf("%v: severity %v, text %v, body %v", c.level, rec["severity"], rec["SeverityText"], rec["Body"])
		}
		for _, key := range []string{"level", "msg", "message"} {
			if _, ok := rec[key]; ok {
				t.Fatalf("%v: line carries %s: %q", c.level, key, out.String())
			}
		}
		if rec["dd.service"] != ServiceCommon {
			t.Fatalf("%v: dd.service %v", c.level, rec["dd.service"])
		}
	}
}

func TestAnErrorAttributeBecomesTheExceptionMessage(t *testing.T) {
	var out bytes.Buffer
	New(&out, "info", ServiceCommon).Error("exiting", "error", errors.New("pool closed"))
	attrs, _ := decode(t, &out)["Attributes"].(map[string]any)
	if attrs["exception.message"] != "pool closed" {
		t.Fatalf("exception.message missing: %v", attrs)
	}
}

func TestLinesCarryTheUnifiedServiceTags(t *testing.T) {
	t.Setenv("DD_VERSION", "sha-1a2b3c4")
	t.Setenv("DD_ENV", "staging")
	var out bytes.Buffer
	New(&out, "info", ServiceLiveProvider).Info("ran")
	rec := decode(t, &out)
	if rec["dd.version"] != "sha-1a2b3c4" || rec["dd.env"] != "staging" || rec["dd.service"] != ServiceLiveProvider {
		t.Fatalf("tags: %q", out.String())
	}
}

func TestLinesCarryNoReleaseWhenDDVersionIsBlank(t *testing.T) {
	t.Setenv("DD_VERSION", " ")
	var out bytes.Buffer
	New(&out, "info", ServiceCommon).Info("ran")
	if _, ok := decode(t, &out)["dd.version"]; ok {
		t.Fatalf("dd.version present without a release: %q", out.String())
	}
}

func TestTheLevelFloorFollowsLogLevel(t *testing.T) {
	cases := []struct {
		env      string
		debugOut bool
		infoOut  bool
	}{
		{"", false, true},
		{"info", false, true},
		{"DEBUG", true, true},
		{"warn", false, false},
		{"nonsense", false, true},
	}
	for _, c := range cases {
		var out bytes.Buffer
		log := New(&out, c.env, ServiceCommon)
		log.Debug("d")
		if (out.Len() > 0) != c.debugOut {
			t.Fatalf("LOG_LEVEL=%q: debug written %v, want %v", c.env, out.Len() > 0, c.debugOut)
		}
		out.Reset()
		log.Info("i")
		if (out.Len() > 0) != c.infoOut {
			t.Fatalf("LOG_LEVEL=%q: info written %v, want %v", c.env, out.Len() > 0, c.infoOut)
		}
	}
}

func TestEnvResolvesExplicitThenProject(t *testing.T) {
	cases := []struct {
		dd, app, project, want string
	}{
		{"staging", "production", "", "staging"},
		{"", "production", "sandbox-e306a", "production"},
		{"", "", "sandbox-e306a", "staging"},
		{"", "", "apparule-website", "production"},
		{"", "", "", "development"},
	}
	for _, c := range cases {
		t.Setenv("DD_ENV", c.dd)
		t.Setenv("APP_ENV", c.app)
		t.Setenv("GOOGLE_CLOUD_PROJECT", c.project)
		t.Setenv("GCP_PROJECT_ID", "")
		t.Setenv("GCLOUD_PROJECT", "")
		if got := Env(); got != c.want {
			t.Fatalf("%+v: Env() = %q, want %q", c, got, c.want)
		}
	}
}

func TestSetupInstallsTheDefaultLoggerForTheService(t *testing.T) {
	prev := slog.Default()
	defer slog.SetDefault(prev)
	log, stop := Setup(ServiceLiveProvider)
	defer stop()
	if slog.Default() != log {
		t.Fatal("Setup did not make its logger the process default")
	}
}
