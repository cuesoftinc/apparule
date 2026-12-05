// Command seedlocal fills the local compose stack with synthetic test data
// (make seed-local). It refuses to run against anything but that stack.
package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/localseed"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

func main() {
	cfg, err := localseed.FromEnv(os.Getenv)
	if err != nil {
		fmt.Fprintln(os.Stderr, "seed-local refused:", err)
		os.Exit(2)
	}
	if err := run(cfg); err != nil {
		fmt.Fprintln(os.Stderr, "seed-local failed:", err)
		os.Exit(1)
	}
}

func run(cfg *localseed.Config) error {
	ctx := context.Background()
	db, err := repository.Open(ctx, cfg.DatabaseURL)
	if err != nil {
		return err
	}
	defer db.Close()
	store, err := storage.Open(ctx, config.Storage{Driver: "s3", Bucket: cfg.StorageBucket, Prefix: cfg.StoragePrefix,
		Endpoint: cfg.StorageEndpoint, AccessKey: cfg.StorageAccess, SecretKey: cfg.StorageSecret})
	if err != nil {
		return err
	}
	res, err := localseed.Run(ctx, db, store, localseed.Options{ImagesDir: cfg.ImagesDir, ReelsDir: cfg.ReelsDir, MediaBaseURL: cfg.MediaBaseURL,
		DetectAccounts: cfg.DetectAccounts, Logf: func(f string, a ...any) { fmt.Printf(f+"\n", a...) }})
	if err != nil {
		return err
	}
	out, _ := json.MarshalIndent(map[string]any{"created_this_run": res.Created, "seed_totals": res.Totals, "retired_earlier_seed": res.Retired, "walkers": res.Walkers, "avatars_skipped": res.AvatarsSkipped, "posts_skipped_no_photograph": res.PostsSkipped, "social_created_this_run": res.Social, "social_totals": res.SocialTotals, "live_and_events": res.Live}, "", "  ")
	fmt.Println(string(out))
	return nil
}
