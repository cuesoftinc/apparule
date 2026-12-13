package config

import (
	"os"
	"strings"
	"testing"
	"time"
)

func TestAllowedOrigins(t *testing.T) {
	c := &Config{WebURL: "https://app.example.com", CORSOrigins: []string{"https://other.example.com"}, AppReturnURLs: []string{"apparule://app"}}
	for raw, want := range map[string]bool{
		"apparule://app":                 true,
		"apparule://app/x":               false,
		"apparule://evil":                false,
		"other://app":                    false,
		"https://app.example.com/x":      true,
		"https://other.example.com":      true,
		"https://evil.example.com/x":     false,
		"https://user@app.example.com/x": false,
		"javascript:alert(1)":            false,
		"/relative":                      false,
	} {
		if got := c.IsAllowedRedirectURL(raw); got != want {
			t.Errorf("IsAllowedRedirectURL(%q) = %v, want %v", raw, got, want)
		}
	}
	if !c.SecureCookies() {
		t.Fatal("https web app must use secure cookies")
	}
}

func TestPaymentVerificationBatchSizeBounds(t *testing.T) {
	for _, tt := range []struct {
		input   string
		want    int
		wantErr bool
	}{
		{"", 25, false}, {"3", 3, false}, {"40", 40, false}, {"1", 25, true}, {"2", 25, true}, {"0", 25, true}, {"501", 25, true}, {"invalid", 25, true},
	} {
		got, err := parsePaymentVerificationBatchSize(tt.input)
		if got != tt.want || (err != nil) != tt.wantErr {
			t.Errorf("parsePaymentVerificationBatchSize(%q) = (%d, %v), want (%d, error=%v)", tt.input, got, err, tt.want, tt.wantErr)
		}
	}
}

// validAuth is the smallest Auth block RequireAuth accepts.
func validAuth() *Config {
	return &Config{
		Auth: Auth{
			GoogleClientID: "g", GoogleClientSecret: "s", JWTSecret: "j", SessionSecret: "x", JWTAccessTTL: time.Hour,
			StartSourceRate: 1, StartGlobalRate: 2, StartSourcePending: 1, StartGlobalPending: 2,
			EmailCodeTTL: 10 * time.Minute, EmailCodePerEmailHour: 10, EmailCodePerEmailDay: 30, EmailCodePerRequesterHour: 3, EmailCodePerRequesterDay: 4,
			EmailCodePerSourceHour: 20, EmailCodeGlobalHour: 1000, EmailCodeResendGap: 30 * time.Second,
			EmailCodeMaxAttempts: 5, EmailCodeDailyFailures: 20,
			EmailVerifySourceHour: 60, EmailVerifyGlobalHour: 30000,
		},
		HumanProof: HumanProof{
			TurnstileMode: ProofOff, PlayIntegrityMode: ProofOff, AppAttestMode: ProofOff,
			AppAttestEnvironment: AppAttestProduction, SourceHourly: 120,
		},
	}
}

// onCloudRun puts c on Cloud Run with every Cloud Run setting valid.
func onCloudRun(c *Config) {
	c.OnCloudRun, c.Auth.TrustedProxyHops = true, 1
	c.Auth.ClientAddressSecret = strings.Repeat("c", MinClientAddressSecret)
	c.Auth.JWTSecret, c.Auth.SessionSecret = strings.Repeat("j", MinSessionSecret), strings.Repeat("x", MinSessionSecret)
}

func TestRequireAuthAppleAndEmailSettings(t *testing.T) {
	apple := func(c *Config) {
		c.Auth.AppleClientID, c.Auth.AppleTeamID, c.Auth.AppleKeyID = "id", "team", "key"
		c.Auth.ApplePrivateKey, c.Auth.AppleRedirectURI = "pem", "https://x.example.com/cb"
	}
	tests := []struct {
		name    string
		mutate  func(*Config)
		wantErr string
	}{
		{"neither Apple nor Brevo", func(*Config) {}, ""},
		{"all five Apple settings", apple, ""},
		{"one Apple setting alone", func(c *Config) { c.Auth.AppleTeamID = "team" }, "APPLE_CLIENT_ID"},
		{"Apple without its key", func(c *Config) { apple(c); c.Auth.ApplePrivateKey = "" }, "APPLE_PRIVATE_KEY"},
		{"Apple without a redirect", func(c *Config) { apple(c); c.Auth.AppleRedirectURI = "" }, "APPLE_REDIRECT_URI"},
		{"Brevo key without a sender", func(c *Config) { c.Mail.BrevoAPIKey = "k" }, "BREVO_FROM_EMAIL"},
		{"Brevo key with a sender", func(c *Config) { c.Mail.BrevoAPIKey, c.Mail.BrevoFromEmail = "k", "a@b.co" }, ""},
		{"SMS sender of letters and digits", func(c *Config) { c.Mail.BrevoSMSSender = "Apparule1" }, ""},
		{"SMS sender too long", func(c *Config) { c.Mail.BrevoSMSSender = "ApparuleLtd12" }, "BREVO_SMS_SENDER"},
		{"SMS sender with a space", func(c *Config) { c.Mail.BrevoSMSSender = "App Rule" }, "BREVO_SMS_SENDER"},
		{"no wrong guesses allowed per code", func(c *Config) { c.Auth.EmailCodeMaxAttempts = 0 }, "EMAIL_CODE_"},
		{"no wrong guesses allowed per address a day", func(c *Config) { c.Auth.EmailCodeDailyFailures = 0 }, "EMAIL_CODE_"},
		{"one requester could use up an address", func(c *Config) { c.Auth.EmailCodePerRequesterHour = 10 }, "EMAIL_CODE_REQUESTER_HOURLY_LIMIT"},
		{"Cloud Run without trusted proxies refuses to start", func(c *Config) { onCloudRun(c); c.Auth.TrustedProxyHops = 0 }, "TRUSTED_PROXY_HOPS"},
		{"Cloud Run with one trusted proxy and every secret", onCloudRun, ""},
		{"Cloud Run without a client address secret", func(c *Config) { onCloudRun(c); c.Auth.ClientAddressSecret = "" }, "CLIENT_ADDRESS_SECRET"},
		{"Cloud Run with a short client address secret", func(c *Config) {
			onCloudRun(c)
			c.Auth.ClientAddressSecret = strings.Repeat("s", MinClientAddressSecret-1)
		}, "CLIENT_ADDRESS_SECRET"},
		{"Cloud Run with a short JWT secret", func(c *Config) {
			onCloudRun(c)
			c.Auth.JWTSecret = strings.Repeat("j", MinSessionSecret-1)
		}, "JWT_SECRET (at least 32"},
		{"Cloud Run with a short session secret", func(c *Config) {
			onCloudRun(c)
			c.Auth.SessionSecret = strings.Repeat("x", MinSessionSecret-1)
		}, "SESSION_SECRET (at least 32"},
		{"Cloud Run with the same secret for both", func(c *Config) {
			onCloudRun(c)
			c.Auth.SessionSecret = c.Auth.JWTSecret
		}, "must differ"},
		{"Cloud Run with secrets of exactly 32 characters", func(c *Config) {
			onCloudRun(c)
			c.Auth.JWTSecret, c.Auth.SessionSecret = strings.Repeat("a", 32), strings.Repeat("b", 32)
		}, ""},
		{"short and equal secrets off Cloud Run", func(c *Config) { c.Auth.JWTSecret, c.Auth.SessionSecret = "same", "same" }, ""},
		{"no client address secret off Cloud Run", func(c *Config) { c.Auth.ClientAddressSecret = "" }, ""},
		{"no daily requester limit", func(c *Config) { c.Auth.EmailCodePerRequesterDay = 0 }, "EMAIL_CODE_"},
		{"daily requester limit below the hourly one", func(c *Config) { c.Auth.EmailCodePerRequesterDay = 2 }, "EMAIL_CODE_REQUESTER_DAILY_LIMIT"},
		{"one requester could fill the address's day", func(c *Config) { c.Auth.EmailCodePerRequesterDay = 31 }, "EMAIL_CODE_REQUESTER_DAILY_LIMIT"},
		{"no proxies off Cloud Run", func(c *Config) { c.Auth.TrustedProxyHops = 0 }, ""},
		{"no hourly requester limit", func(c *Config) { c.Auth.EmailCodePerRequesterHour = 0 }, "EMAIL_CODE_"},
		{"no hourly address limit", func(c *Config) { c.Auth.EmailCodePerEmailHour = 0 }, "EMAIL_CODE_"},
		{"negative resend gap", func(c *Config) { c.Auth.EmailCodeResendGap = -time.Second }, "EMAIL_CODE_"},
		{"no daily address limit", func(c *Config) { c.Auth.EmailCodePerEmailDay = 0 }, "EMAIL_CODE_"},
		{"daily address limit below the hourly one", func(c *Config) { c.Auth.EmailCodePerEmailDay = 9 }, "EMAIL_CODE_EMAIL_DAILY_LIMIT"},
		{"no verify limit per source", func(c *Config) { c.Auth.EmailVerifySourceHour = 0 }, "EMAIL_VERIFY_"},
		{"no verify limit overall", func(c *Config) { c.Auth.EmailVerifyGlobalHour = 0 }, "EMAIL_VERIFY_"},
		{"verify source limit above the overall one", func(c *Config) { c.Auth.EmailVerifySourceHour = 40000 }, "EMAIL_VERIFY_"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := validAuth()
			tt.mutate(c)
			err := c.RequireAuth()
			switch {
			case tt.wantErr == "" && err != nil:
				t.Fatalf("RequireAuth = %v, want nil", err)
			case tt.wantErr != "" && (err == nil || !strings.Contains(err.Error(), tt.wantErr)):
				t.Fatalf("RequireAuth = %v, want it to name %s", err, tt.wantErr)
			}
		})
	}
}

func TestRequireAuthTellsTheProofSettingsWhetherRedisIsConfigured(t *testing.T) {
	withRedis := func(redisHost string) *Config {
		c := validAuth()
		onCloudRun(c)
		c.HumanProof.TurnstileMode, c.HumanProof.TurnstileSecret, c.HumanProof.TurnstileHostnames = ProofEnforce, "s", []string{"app.example.com"}
		c.Redis.Host = redisHost
		return c
	}
	if err := withRedis("").RequireAuth(); err == nil || !strings.Contains(err.Error(), "REDIS_HOST") {
		t.Fatalf("enforce on Cloud Run without Redis: %v", err)
	}
	if err := withRedis("redis.internal").RequireAuth(); err != nil {
		t.Fatalf("enforce on Cloud Run with Redis: %v", err)
	}
}

func TestEmailCodeDefaultsKeepOneRequesterFromUsingUpAnAddress(t *testing.T) {
	for k, v := range map[string]string{
		"DATABASE_URL": "postgres://x", "KAFKA_BROKERS": "k:9092", "STORAGE_BUCKET": "b", "STORAGE_PREFIX": "p",
		"UPLOAD_TICKET_PRIVATE_KEY": "k1:" + strings.Repeat("A", 43), "MAIL_LOG_ONLY": "",
	} {
		t.Setenv(k, v)
	}
	c, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	a := c.Auth
	if err := c.RequireAuth(); err != nil && strings.Contains(err.Error(), "EMAIL_CODE_") {
		t.Errorf("the defaults break their own rules: %v", err)
	}
	if a.EmailCodePerRequesterHour >= a.EmailCodePerEmailHour {
		t.Errorf("one requester can use up an address: %d >= %d", a.EmailCodePerRequesterHour, a.EmailCodePerEmailHour)
	}
	if c.Mail.LogOnly {
		t.Error("the logging mail stub is on without MAIL_LOG_ONLY")
	}
}

// Off Cloud Run an unset TRUSTED_PROXY_HOPS is a decision nobody made: it is
// warned about, and a set one (even 0) is not.
func TestAuthWarningsNameAnUnsetTrustedProxyCount(t *testing.T) {
	tests := []struct {
		name   string
		mutate func(*Config)
		warn   bool
	}{
		{"off Cloud Run, never set", func(*Config) {}, true},
		{"off Cloud Run, set to 0 on purpose", func(c *Config) { c.Auth.TrustedProxyHopsSet = true }, false},
		{"off Cloud Run, set to 1", func(c *Config) { c.Auth.TrustedProxyHops, c.Auth.TrustedProxyHopsSet = 1, true }, false},
		{"on Cloud Run RequireAuth already decides", func(c *Config) { c.OnCloudRun = true }, false},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := validAuth()
			tt.mutate(c)
			got := c.AuthWarnings()
			if tt.warn != (len(got) == 1 && strings.Contains(got[0], "TRUSTED_PROXY_HOPS")) || (!tt.warn && len(got) != 0) {
				t.Fatalf("AuthWarnings = %v, warn = %v", got, tt.warn)
			}
		})
	}
}

func TestTrustedProxyHopsSetIsFalseWhenUnsetOrBlank(t *testing.T) {
	for _, tt := range []struct {
		env   string
		unset bool
		want  bool
	}{{"", true, false}, {"  ", false, false}, {"0", false, true}, {"2", false, true}} {
		t.Run("["+tt.env+"]", func(t *testing.T) {
			t.Setenv("TRUSTED_PROXY_HOPS", tt.env)
			if tt.unset {
				os.Unsetenv("TRUSTED_PROXY_HOPS")
			}
			if got := trustedProxyHopsSet(); got != tt.want {
				t.Fatalf("trustedProxyHopsSet = %v, want %v", got, tt.want)
			}
		})
	}
}

func TestPlaybackFromEnv(t *testing.T) {
	t.Setenv("API_PUBLIC_URL", "https://api.example.com/")
	t.Setenv("CDN_HOST", "video.example.com")
	t.Setenv("CDN_KEY_NAME", "k1")
	t.Setenv("CDN_SIGNING_KEY", "AAECAwQFBgcICQoLDA0ODw==")
	p := playbackFromEnv()
	if p.APIURL != "https://api.example.com" || p.CDNHost != "video.example.com" || p.CDNKeyName != "k1" || len(p.CDNKey) != 16 {
		t.Fatalf("playback = %+v", p)
	}
	t.Setenv("CDN_SIGNING_KEY", "not a key")
	if p := playbackFromEnv(); p.CDNKey != nil {
		t.Fatalf("a bad key must leave the CDN off, got %d bytes", len(p.CDNKey))
	}
	t.Setenv("API_PUBLIC_URL", "")
	if p := playbackFromEnv(); p.APIURL != "" {
		t.Fatalf("api url = %q", p.APIURL)
	}
}

func TestPublicWebURLFallsBackToWebURLThenTheProductHost(t *testing.T) {
	t.Setenv("PUBLIC_WEB_URL", "")
	t.Setenv("WEB_URL", "")
	if got := publicWebURL(); got != "https://apparule.com" {
		t.Fatalf("unset = %q", got)
	}
	t.Setenv("WEB_URL", "https://staging.example.com/")
	if got := publicWebURL(); got != "https://staging.example.com" {
		t.Fatalf("WEB_URL = %q", got)
	}
	t.Setenv("PUBLIC_WEB_URL", "https://web.example.com/")
	if got := publicWebURL(); got != "https://web.example.com" {
		t.Fatalf("PUBLIC_WEB_URL = %q", got)
	}
}

func TestReviewSignInCapsTakeTheirDefaultsWhenUnset(t *testing.T) {
	var a Auth
	if hour, day := a.ReviewRequestCaps(); hour != 10 || day != 30 || a.ReviewFailureLimit() != 10 {
		t.Fatalf("defaults = %d %d %d", hour, day, a.ReviewFailureLimit())
	}
	a = Auth{EmailCodeReviewHour: 3, EmailCodeReviewDay: 7, ReviewSignInFailureLimit: 4}
	if hour, day := a.ReviewRequestCaps(); hour != 3 || day != 7 || a.ReviewFailureLimit() != 4 {
		t.Fatalf("set = %d %d %d", hour, day, a.ReviewFailureLimit())
	}
}

func TestShippingCarriersReadEachNamedAdaptersOwnSettings(t *testing.T) {
	t.Setenv("SHIPPING_DHL_API_KEY", " dk ")
	t.Setenv("SHIPPING_DHL_WEBHOOK_SECRET", "whsec")
	t.Setenv("SHIPPING_DHL_ORIGINS", "ng, gh,,KE")
	t.Setenv("SHIPPING_TERMINAL_API_KEY", "tk")
	t.Setenv("SHIPPING_FAKE_API_KEY", "must not be read")
	got := shippingCarriers("DHL, terminal ,dhl")
	dhl := got["dhl"]
	if dhl.APIKey != "dk" || dhl.WebhookSecret != "whsec" || strings.Join(dhl.Origins, ",") != "NG,GH,KE" {
		t.Fatalf("dhl: %+v", dhl)
	}
	if got["terminal"].APIKey != "tk" || len(got["terminal"].Origins) != 0 || len(got) != 2 {
		t.Fatalf("terminal: %+v of %d", got["terminal"], len(got))
	}
}

func TestWebOrigins(t *testing.T) {
	got, err := parseWebOrigins(" https://staging.apparule.com/ , http://localhost:3000 ,")
	if err != nil || len(got) != 2 || got[0] != "https://staging.apparule.com" || got[1] != "http://localhost:3000" {
		t.Fatalf("parseWebOrigins = %v, %v", got, err)
	}
	if got, err := parseWebOrigins(""); err != nil || len(got) != 0 {
		t.Fatalf("empty WEB_ORIGINS = %v, %v", got, err)
	}
	for _, bad := range []string{"*", "https://*.apparule.com", "staging.apparule.com", "https://staging.apparule.com/app", "https://u@staging.apparule.com", "ftp://apparule.com", "https://a.com?x=1"} {
		if _, err := parseWebOrigins(bad); err == nil {
			t.Errorf("parseWebOrigins(%q) accepted", bad)
		}
	}
	c := &Config{WebURL: "https://app.example.com", WebOrigins: []string{"https://staging.example.com"}, CORSOrigins: []string{"https://cors.example.com"}}
	for origin, want := range map[string]bool{
		"https://app.example.com": true, "https://staging.example.com": true, "https://cors.example.com": false, "": false,
	} {
		if got := c.IsFirstPartyOrigin(origin); got != want {
			t.Errorf("IsFirstPartyOrigin(%q) = %v, want %v", origin, got, want)
		}
	}
	if !c.IsAllowedOrigin("https://staging.example.com") || !c.IsAllowedOrigin("https://cors.example.com") || c.IsAllowedOrigin("https://evil.example.com") {
		t.Fatal("IsAllowedOrigin must cover first-party and CORS origins only")
	}
}
