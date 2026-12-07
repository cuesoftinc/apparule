package config

import (
	"fmt"
	"net/mail"
	"net/url"
	"os"
	"strings"
)

// Modes of TURNSTILE_MODE, PLAY_INTEGRITY_MODE and APP_ATTEST_MODE.
const (
	ProofOff     = "off"
	ProofMonitor = "monitor"
	ProofEnforce = "enforce"
)

// Environments of APP_ATTEST_ENVIRONMENT: the one App Attest key class the
// server accepts.
const (
	AppAttestProduction  = "production"
	AppAttestDevelopment = "development"
)

// DefaultPlayPackage is the Android app's package.
const DefaultPlayPackage = "io.cuesoft.apparule"

// HumanProof is the proof the email sign-in code request needs that the caller
// is a person or the genuine app: Cloudflare Turnstile on web, Google Play
// Integrity on Android, Apple App Attest on iPhone. Each platform has its own
// mode: off checks nothing, monitor checks and logs and never refuses, enforce
// refuses a request that does not pass. A mode left unset is off off Cloud Run
// and stops the server from starting on it.
type HumanProof struct {
	TurnstileMode string
	// TurnstileSecret is the widget's secret key; it never leaves the server.
	TurnstileSecret string
	// TurnstileHostnames are the hostnames a token may have been solved on;
	// the web app's own host when unset.
	TurnstileHostnames []string
	// TurnstileVerifyURL overrides Cloudflare's siteverify endpoint (tests and
	// local runs against Cloudflare's dummy keys).
	TurnstileVerifyURL string

	PlayIntegrityMode string
	// PlayIntegrityServiceAccount is the service account in the Play-linked
	// Google Cloud project that the server impersonates to decode tokens.
	PlayIntegrityServiceAccount string
	PlayIntegrityPackage        string

	AppAttestMode string
	// AppAttestAppID is the Apple team id, a dot and the bundle id.
	AppAttestAppID       string
	AppAttestEnvironment string

	// SourceHourly is how many proof checks and challenges one source may
	// spend an hour, so a flood cannot use up Google's decode quota.
	SourceHourly int
}

func loadHumanProof(webURL string) HumanProof {
	mode := func(name string) string { return strings.ToLower(strings.TrimSpace(os.Getenv(name))) }
	hp := HumanProof{
		TurnstileMode:               mode("TURNSTILE_MODE"),
		TurnstileSecret:             strings.TrimSpace(os.Getenv("TURNSTILE_SECRET_KEY")),
		TurnstileHostnames:          split(strings.ToLower(os.Getenv("TURNSTILE_HOSTNAMES"))),
		TurnstileVerifyURL:          strings.TrimSpace(os.Getenv("TURNSTILE_VERIFY_URL")),
		PlayIntegrityMode:           mode("PLAY_INTEGRITY_MODE"),
		PlayIntegrityServiceAccount: strings.TrimSpace(os.Getenv("PLAY_INTEGRITY_SERVICE_ACCOUNT")),
		PlayIntegrityPackage:        or(os.Getenv("PLAY_INTEGRITY_PACKAGE_NAME"), DefaultPlayPackage),
		AppAttestMode:               mode("APP_ATTEST_MODE"),
		AppAttestAppID:              strings.TrimSpace(os.Getenv("APP_ATTEST_APP_ID")),
		AppAttestEnvironment:        or(strings.ToLower(os.Getenv("APP_ATTEST_ENVIRONMENT")), AppAttestProduction),
		SourceHourly:                atoi(os.Getenv("HUMAN_PROOF_SOURCE_HOURLY_LIMIT"), 120),
	}
	if len(hp.TurnstileHostnames) == 0 {
		if u, err := url.Parse(webURL); err == nil && u.Hostname() != "" {
			hp.TurnstileHostnames = []string{strings.ToLower(u.Hostname())}
		}
	}
	return hp
}

// settle sets a mode left unset to off off Cloud Run; on Cloud Run it stays
// empty and validate refuses it.
func (h *HumanProof) settle(onCloudRun bool) {
	if onCloudRun {
		return
	}
	for _, m := range []*string{&h.TurnstileMode, &h.PlayIntegrityMode, &h.AppAttestMode} {
		if *m == "" {
			*m = ProofOff
		}
	}
}

// Any reports whether some platform is checked at all. An unset mode counts as
// off: off Cloud Run it settles to off, and on it the server does not start.
func (h HumanProof) Any() bool {
	for _, m := range []string{h.TurnstileMode, h.PlayIntegrityMode, h.AppAttestMode} {
		if m != "" && m != ProofOff {
			return true
		}
	}
	return false
}

// enforces reports whether some platform is in enforce mode. A mode that is not
// one of the three runs as enforce, so it counts.
func (h HumanProof) enforces() bool {
	for _, m := range []string{h.TurnstileMode, h.PlayIntegrityMode, h.AppAttestMode} {
		switch m {
		case "", ProofOff, ProofMonitor:
		default:
			return true
		}
	}
	return false
}

// validate returns what is wrong with the proof settings, one entry each.
// redisConfigured is whether REDIS_HOST is set.
func (h HumanProof) validate(onCloudRun, redisConfigured bool) []string {
	var problems []string
	check := func(name, mode string, need map[string]string) {
		switch mode {
		case "":
			if onCloudRun {
				problems = append(problems, name+" (off, monitor or enforce: unset is refused on Cloud Run, so a deployment never runs without deciding)")
			}
		case ProofOff:
		case ProofMonitor, ProofEnforce:
			for setting, v := range need {
				if v == "" {
					problems = append(problems, setting+" (needed when "+name+" is "+mode+")")
				}
			}
		default:
			problems = append(problems, name+" (off, monitor or enforce)")
		}
	}
	check("TURNSTILE_MODE", h.TurnstileMode, map[string]string{"TURNSTILE_SECRET_KEY": h.TurnstileSecret})
	check("PLAY_INTEGRITY_MODE", h.PlayIntegrityMode, map[string]string{"PLAY_INTEGRITY_SERVICE_ACCOUNT": h.PlayIntegrityServiceAccount})
	check("APP_ATTEST_MODE", h.AppAttestMode, map[string]string{"APP_ATTEST_APP_ID": h.AppAttestAppID})
	if a := h.PlayIntegrityServiceAccount; a != "" {
		if addr, err := mail.ParseAddress(a); err != nil || addr.Address != a || addr.Name != "" {
			problems = append(problems, "PLAY_INTEGRITY_SERVICE_ACCOUNT (one service account email)")
		}
	}
	if id := h.AppAttestAppID; id != "" {
		if team, bundle, ok := strings.Cut(id, "."); !ok || team == "" || bundle == "" || strings.ContainsAny(id, " \t") {
			problems = append(problems, "APP_ATTEST_APP_ID (<team id>.<bundle id>, for example ABCDE12345.io.cuesoft.apparule)")
		}
	}
	if h.AppAttestEnvironment != AppAttestProduction && h.AppAttestEnvironment != AppAttestDevelopment {
		problems = append(problems, "APP_ATTEST_ENVIRONMENT (production or development)")
	}
	if h.SourceHourly < 1 {
		problems = append(problems, "HUMAN_PROOF_SOURCE_HOURLY_LIMIT (positive)")
	}
	if onCloudRun && h.TurnstileVerifyURL != "" {
		problems = append(problems, "TURNSTILE_VERIFY_URL (must be unset on Cloud Run: a token checked anywhere but Cloudflare proves nothing)")
	}
	if onCloudRun && !redisConfigured && h.enforces() {
		problems = append(problems, "REDIS_HOST (needed on Cloud Run when a platform is enforce: the in-process guard is one instance's memory, so the per-source cap and the spent-proof memory would not hold across instances)")
	}
	if h.TurnstileMode != ProofOff && h.TurnstileMode != "" && len(h.TurnstileHostnames) == 0 {
		problems = append(problems, "TURNSTILE_HOSTNAMES (at least one host: the web app's own is read from WEB_URL when it is a URL)")
	}
	return problems
}

// warnings are settings that start but leave the proof open.
func (h HumanProof) warnings() []string {
	var out []string
	modes := map[string]string{"TURNSTILE_MODE": h.TurnstileMode, "PLAY_INTEGRITY_MODE": h.PlayIntegrityMode, "APP_ATTEST_MODE": h.AppAttestMode}
	var enforced, weaker []string
	for _, name := range []string{"TURNSTILE_MODE", "PLAY_INTEGRITY_MODE", "APP_ATTEST_MODE"} {
		if modes[name] == ProofEnforce {
			enforced = append(enforced, name)
		} else if modes[name] != "" {
			weaker = append(weaker, fmt.Sprintf("%s=%s", name, modes[name]))
		}
	}
	if len(enforced) > 0 && len(weaker) > 0 {
		out = append(out, strings.Join(enforced, ", ")+" enforce while "+strings.Join(weaker, ", ")+
			": the platform is the caller's own claim, so a caller can name a platform that is not enforced; the proof protects sign-in only when all three enforce")
	}
	if h.TurnstileVerifyURL != "" {
		out = append(out, "TURNSTILE_VERIFY_URL is set: tokens are checked against "+h.TurnstileVerifyURL+" and not Cloudflare")
	}
	return out
}
