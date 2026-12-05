// Package localseed fills the local compose stack with synthetic designers,
// posts, follows, orders and notifications so the apps show real screens
// instead of empty states. It writes through the API's own repositories and
// object store, and it refuses to run against anything that is not the local
// stack.
package localseed

import (
	"errors"
	"fmt"
	"net"
	"net/url"
	"strings"
)

// The compose stack's database identity (docker-compose.yml, deploy/docker/postgres/init.sql).
const (
	LocalDBName = "apparule"
	LocalDBUser = "apparule_app"
)

// Config is what Run needs, read from the environment by FromEnv.
type Config struct {
	DatabaseURL     string
	StorageDriver   string
	StorageBucket   string
	StoragePrefix   string
	StorageEndpoint string
	StorageAccess   string
	StorageSecret   string
	// MediaBaseURL is where phones reach the object store for public media
	// (avatars), such as http://192.168.100.30:8333.
	MediaBaseURL string
	ImagesDir    string
	// ReelsDir is optional: the seed Reels' ladders (make seed-reels).
	ReelsDir string
	// DetectAccounts also follows, orders and notifies for every account that
	// is not a seeded one (the account a phone signed in with).
	DetectAccounts bool
}

// FromEnv builds the Config and fails closed: every value must be present and
// point at the local compose stack, and SEED_TARGET must say so.
func FromEnv(getenv func(string) string) (*Config, error) {
	if getenv("SEED_TARGET") != "local" {
		return nil, errors.New("SEED_TARGET must be \"local\"")
	}
	for _, v := range []string{"K_SERVICE", "K_REVISION", "KUBERNETES_SERVICE_HOST"} {
		if getenv(v) != "" {
			return nil, fmt.Errorf("%s is set: this looks like a deployed environment", v)
		}
	}
	cfg := &Config{
		DatabaseURL:     getenv("DATABASE_URL"),
		StorageDriver:   getenv("STORAGE_DRIVER"),
		StorageBucket:   getenv("STORAGE_BUCKET"),
		StoragePrefix:   strings.TrimRight(getenv("STORAGE_PREFIX"), "/"),
		StorageEndpoint: getenv("STORAGE_ENDPOINT"),
		StorageAccess:   getenv("STORAGE_ACCESS_KEY"),
		StorageSecret:   getenv("STORAGE_SECRET_KEY"),
		MediaBaseURL:    strings.TrimRight(getenv("SEED_MEDIA_BASE_URL"), "/"),
		ImagesDir:       getenv("SEED_IMAGES_DIR"),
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
