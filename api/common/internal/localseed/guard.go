// Package localseed fills the local compose stack with synthetic designers,
// posts, follows, orders and notifications so the apps show real screens
// instead of empty states. It writes through the API's own repositories and
// object store, and it refuses to run against anything that is not the local
// stack or, with every opt-in of FromEnv's sandbox branch, the CueLABS sandbox
// (ruling C76).
package localseed

import (
	"errors"
	"fmt"
	"net"
	"net/url"
	"regexp"
	"strings"
)

// The compose stack's database identity (docker-compose.yml, deploy/docker/postgres/init.sql).
const (
	LocalDBName = "apparule"
	LocalDBUser = "apparule_app"
)

// The one non-local target (ruling C76): the CueLABS sandbox, which is the
// staging (staging.apparule.com, staging-api.apparule.com). Nothing else is allowed, production least.
const (
	TargetLocal   = "local"
	TargetSandbox = "sandbox"

	SandboxProject = "sandbox-e306a"
	SandboxBucket  = "sandbox-e306a.firebasestorage.app"
	SandboxPrefix  = "apparule/stg"
	SandboxDBName  = "apparule"
	SandboxDBUser  = "cuesoft"
	// SandboxDBAppUser is the role the staging service connects as (Doppler apparule/stg DATABASE_URL).
	SandboxDBAppUser = "apparule"
	// SandboxConfirm is what SEED_CONFIRM must say, typed, for a write.
	SandboxConfirm = "write-sandbox-e306a"

	ActionLoad   = "load"
	ActionRemove = "remove"

	ModeDryRun = "dry-run"
	ModeWrite  = "write"

	// SeedSet marks every account the seed writes (account.seed_set).
	SeedSet = "intl-2026-12"
)

// The sandbox database is the shared Aiven service of the sandbox project.
var sandboxDBHost = regexp.MustCompile(`^sandbox-db-sandbox-e306a\.[a-z0-9-]+\.aivencloud\.com$`)

// productionProject is what the production project is called; a sandbox run
// refuses when any environment value it reads carries it.
const productionProject = "apparule-website"

// productionHosts are the production hosts, matched whole: staging runs under
// the same domain (staging.apparule.com, staging-api.apparule.com) and passes.
var productionHosts = map[string]bool{
	"apparule.com": true, "www.apparule.com": true, "api.apparule.com": true,
	"media.apparule.com": true, "video.apparule.com": true,
}

// productionProjectRef finds the project id as a whole word or as the project
// part of a backend host (apparule-website--apparule-website); the sandbox's
// own backend, apparule-website--sandbox-e306a, passes.
var productionProjectRef = regexp.MustCompile(`(^|[^a-z0-9-])apparule-website($|[^a-z0-9-])|--apparule-website`)

var hostToken = regexp.MustCompile(`[a-z0-9.-]+`)

// namesProduction reports the production project or host a value carries.
func namesProduction(value string) (string, bool) {
	v := strings.ToLower(value)
	if productionProjectRef.MatchString(v) {
		return productionProject, true
	}
	for _, tok := range hostToken.FindAllString(v, -1) {
		if h := strings.Trim(tok, "."); productionHosts[h] {
			return h, true
		}
	}
	return "", false
}

// Config is what Run needs, read from the environment by FromEnv.
type Config struct {
	// Target is TargetLocal or TargetSandbox; Action is ActionLoad or
	// ActionRemove; Mode is ModeDryRun or ModeWrite. A local run always writes.
	Target, Action, Mode string
	DatabaseURL          string
	StorageDriver        string
	StorageBucket        string
	StoragePrefix        string
	StorageEndpoint      string
	StorageAccess        string
	StorageSecret        string
	// MediaBaseURL is where phones reach the local stack, which the live
	// stream manifest URLs name, such as http://192.168.100.30:8333.
	MediaBaseURL string
	ImagesDir    string
	// GarmentsDir is optional: finished 3D garments of the seed posts.
	GarmentsDir string
	// ReelsDir is optional: the seed Reels' ladders (make seed-reels).
	ReelsDir string
	// DetectAccounts also follows, orders and notifies for every account that
	// is not a seeded one (the account a phone signed in with).
	DetectAccounts bool
	// ReviewEmail is REVIEW_SIGNIN_EMAIL, normalized; empty leaves the store
	// review account out (review.go).
	ReviewEmail string
}

// FromEnv builds the Config and fails closed: every value must be present and
// point at the local compose stack, and SEED_TARGET must say so.
func FromEnv(getenv func(string) string) (*Config, error) {
	switch getenv("SEED_TARGET") {
	case TargetLocal:
	case TargetSandbox:
		return sandboxFromEnv(getenv)
	default:
		return nil, errors.New("SEED_TARGET must be \"local\" or \"sandbox\"")
	}
	for _, v := range []string{"K_SERVICE", "K_REVISION", "KUBERNETES_SERVICE_HOST"} {
		if getenv(v) != "" {
			return nil, fmt.Errorf("%s is set: this looks like a deployed environment", v)
		}
	}
	cfg := &Config{
		Target: TargetLocal, Action: ActionLoad, Mode: ModeWrite,
		DatabaseURL:     getenv("DATABASE_URL"),
		StorageDriver:   getenv("STORAGE_DRIVER"),
		StorageBucket:   getenv("STORAGE_BUCKET"),
		StoragePrefix:   strings.TrimRight(getenv("STORAGE_PREFIX"), "/"),
		StorageEndpoint: getenv("STORAGE_ENDPOINT"),
		StorageAccess:   getenv("STORAGE_ACCESS_KEY"),
		StorageSecret:   getenv("STORAGE_SECRET_KEY"),
		MediaBaseURL:    strings.TrimRight(getenv("SEED_MEDIA_BASE_URL"), "/"),
		ImagesDir:       getenv("SEED_IMAGES_DIR"),
		GarmentsDir:     getenv("SEED_GARMENTS_DIR"),
		ReelsDir:        getenv("SEED_REELS_DIR"),
		DetectAccounts:  getenv("SEED_DETECT_ACCOUNTS") != "0",
	}
	for name, v := range map[string]string{"DATABASE_URL": cfg.DatabaseURL, "STORAGE_BUCKET": cfg.StorageBucket,
		"STORAGE_PREFIX": cfg.StoragePrefix, "STORAGE_ENDPOINT": cfg.StorageEndpoint, "STORAGE_ACCESS_KEY": cfg.StorageAccess,
		"STORAGE_SECRET_KEY": cfg.StorageSecret, "SEED_IMAGES_DIR": cfg.ImagesDir} {
		if v == "" {
			return nil, fmt.Errorf("%s is required", name)
		}
	}
	if cfg.StorageDriver != "s3" {
		return nil, errors.New("STORAGE_DRIVER must be \"s3\" (the local stack's SeaweedFS)")
	}
	if err := RequireLocal(cfg.DatabaseURL, cfg.StorageEndpoint, cfg.MediaBaseURL); err != nil {
		return nil, err
	}
	if cfg.MediaBaseURL == "" {
		cfg.MediaBaseURL = "http://" + cfg.StorageEndpoint
	}
	var err error
	if cfg.ReviewEmail, err = reviewAddress(getenv("REVIEW_SIGNIN_EMAIL")); err != nil {
		return nil, err
	}
	return cfg, nil
}

// RequireLocal refuses anything but the compose stack: a loopback or compose
// host, the compose database and role, and a loopback or compose object store.
// mediaBase, when set, only has to be an http URL on a private address.
func RequireLocal(databaseURL, storageEndpoint, mediaBase string) error {
	u, err := url.Parse(databaseURL)
	if err != nil || (u.Scheme != "postgres" && u.Scheme != "postgresql") {
		return errors.New("DATABASE_URL is not a postgres URL")
	}
	if !localHost(u.Hostname()) {
		return fmt.Errorf("database host %q is not the local stack", u.Hostname())
	}
	if u.User == nil || u.User.Username() != LocalDBUser {
		return fmt.Errorf("database user must be %s", LocalDBUser)
	}
	if strings.TrimPrefix(u.Path, "/") != LocalDBName {
		return fmt.Errorf("database name must be %s", LocalDBName)
	}
	if strings.TrimSpace(u.Query().Get("host")) != "" {
		return errors.New("DATABASE_URL must not override the host")
	}
	host, _, err := net.SplitHostPort(storageEndpoint)
	if err != nil {
		host = storageEndpoint
	}
	if !localHost(host) {
		return fmt.Errorf("storage endpoint host %q is not the local stack", host)
	}
	if mediaBase != "" {
		m, err := url.Parse(mediaBase)
		if err != nil || m.Scheme != "http" || !privateHost(m.Hostname()) {
			return fmt.Errorf("SEED_MEDIA_BASE_URL %q is not a private http address", mediaBase)
		}
	}
	return nil
}

func localHost(h string) bool {
	switch strings.ToLower(h) {
	case "localhost", "postgres", "seaweedfs", "host.docker.internal":
		return true
	}
	ip := net.ParseIP(h)
	return ip != nil && ip.IsLoopback()
}

func privateHost(h string) bool {
	if strings.EqualFold(h, "localhost") {
		return true
	}
	ip := net.ParseIP(h)
	return ip != nil && (ip.IsLoopback() || ip.IsPrivate())
}

// sandboxFromEnv is FromEnv for SEED_TARGET=sandbox. It is closed by default:
// the project, database, bucket and prefix must each be the sandbox's exactly,
// nothing may name production, the run may not be inside a deployed service,
// and a write needs the typed SEED_CONFIRM. Without SEED_MODE=write it only
// plans.
func sandboxFromEnv(getenv func(string) string) (*Config, error) {
	if p := getenv("SEED_GCP_PROJECT"); p != SandboxProject {
		return nil, fmt.Errorf("SEED_GCP_PROJECT must be %q, not %q (production is apparule-website and is never seeded)", SandboxProject, p)
	}
	for _, v := range []string{"GOOGLE_CLOUD_PROJECT", "GCLOUD_PROJECT", "CLOUDSDK_CORE_PROJECT"} {
		if p := getenv(v); p != "" && p != SandboxProject {
			return nil, fmt.Errorf("%s is %q: the sandbox seed runs against %s only", v, p, SandboxProject)
		}
	}
	for _, v := range []string{"K_SERVICE", "K_REVISION", "KUBERNETES_SERVICE_HOST", "CI", "GITHUB_ACTIONS"} {
		if getenv(v) != "" {
			return nil, fmt.Errorf("%s is set: the sandbox seed runs from a workstation or a job, never inside a service or CI", v)
		}
	}
	for _, v := range []string{"DATABASE_URL", "STORAGE_BUCKET", "STORAGE_PREFIX", "WEB_URL", "API_URL", "UPLOADS_URL", "CORS_ORIGINS", "GOOGLE_REDIRECT_URI"} {
		if m, bad := namesProduction(getenv(v)); bad {
			return nil, fmt.Errorf("%s names production (%s)", v, m)
		}
	}
	if d := getenv("SEED_DETECT_ACCOUNTS"); d != "" && d != "0" {
		return nil, errors.New("SEED_DETECT_ACCOUNTS must be unset or 0: the sandbox seed never follows, orders or notifies for a real account")
	}
	cfg := &Config{
		Target: TargetSandbox, Action: getenv("SEED_ACTION"), Mode: getenv("SEED_MODE"),
		DatabaseURL: getenv("DATABASE_URL"), StorageDriver: getenv("STORAGE_DRIVER"),
		StorageBucket: getenv("STORAGE_BUCKET"), StoragePrefix: strings.TrimRight(getenv("STORAGE_PREFIX"), "/"),
		ImagesDir:   getenv("SEED_IMAGES_DIR"),
		GarmentsDir: getenv("SEED_GARMENTS_DIR"),
		ReelsDir:    getenv("SEED_REELS_DIR"), // only the owner-generated clips load there (sandboxClip)
	}
	switch cfg.Action {
	case "":
		cfg.Action = ActionLoad
	case ActionLoad, ActionRemove:
	default:
		return nil, fmt.Errorf("SEED_ACTION must be %q or %q", ActionLoad, ActionRemove)
	}
	switch cfg.Mode {
	case "":
		cfg.Mode = ModeDryRun
	case ModeDryRun:
	case ModeWrite:
		if getenv("SEED_CONFIRM") != SandboxConfirm {
			return nil, fmt.Errorf("SEED_MODE=write needs SEED_CONFIRM=%s, typed", SandboxConfirm)
		}
	default:
		return nil, fmt.Errorf("SEED_MODE must be %q or %q", ModeDryRun, ModeWrite)
	}
	if err := RequireSandbox(cfg.DatabaseURL, cfg.StorageDriver, cfg.StorageBucket, cfg.StoragePrefix); err != nil {
		return nil, err
	}
	if cfg.Action == ActionLoad && cfg.ImagesDir == "" {
		return nil, errors.New("SEED_IMAGES_DIR is required")
	}
	var err error
	if cfg.ReviewEmail, err = reviewAddress(getenv("REVIEW_SIGNIN_EMAIL")); err != nil {
		return nil, err
	}
	return cfg, nil
}

// RequireSandbox refuses anything but the sandbox's own database and bucket.
func RequireSandbox(databaseURL, storageDriver, bucket, prefix string) error {
	u, err := parsePostgresURL(databaseURL)
	if err != nil {
		return err
	}
	if !sandboxDBHost.MatchString(strings.ToLower(u.Hostname())) {
		return errors.New("database host is not the sandbox database")
	}
	if u.User == nil || (u.User.Username() != SandboxDBUser && u.User.Username() != SandboxDBAppUser) {
		return fmt.Errorf("database user must be %s or %s", SandboxDBUser, SandboxDBAppUser)
	}
	if strings.TrimPrefix(u.Path, "/") != SandboxDBName {
		return fmt.Errorf("database name must be %s", SandboxDBName)
	}
	q := u.Query()
	if strings.TrimSpace(q.Get("host")) != "" || strings.TrimSpace(q.Get("hostaddr")) != "" {
		return errors.New("DATABASE_URL must not override the host")
	}
	switch q.Get("sslmode") {
	case "require", "verify-ca", "verify-full":
	default:
		return errors.New("DATABASE_URL must set sslmode=require (or verify-ca, verify-full)")
	}
	if storageDriver != "gcs" {
		return errors.New("STORAGE_DRIVER must be \"gcs\"")
	}
	if bucket != SandboxBucket {
		return fmt.Errorf("storage bucket must be %s", SandboxBucket)
	}
	if prefix != SandboxPrefix {
		return fmt.Errorf("storage prefix must be %s", SandboxPrefix)
	}
	return nil
}

// parsePostgresURL parses a DATABASE_URL and refuses anything but a postgres URL.
func parsePostgresURL(databaseURL string) (*url.URL, error) {
	u, err := url.Parse(databaseURL)
	if err != nil || (u.Scheme != "postgres" && u.Scheme != "postgresql") {
		return nil, errors.New("DATABASE_URL is not a postgres URL")
	}
	return u, nil
}
