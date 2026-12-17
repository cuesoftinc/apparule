// Command seedlocal fills the local compose stack with synthetic test data
// (make seed-local), or, with SEED_TARGET=sandbox, loads or removes the same
// set on the CueLABS sandbox (make seed-sandbox, make seed-sandbox-remove;
// ruling C76). It refuses to run against anything else, and the sandbox only
// writes with SEED_MODE=write and the typed SEED_CONFIRM.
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
		fmt.Fprintln(os.Stderr, "seed refused:", err)
		os.Exit(2)
	}
	if err := run(cfg); err != nil {
		fmt.Fprintln(os.Stderr, "seed failed:", err)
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
	if cfg.Target == localseed.TargetSandbox {
		return runSandbox(ctx, cfg, db)
	}
	store, err := storage.Open(ctx, config.Storage{Driver: "s3", Bucket: cfg.StorageBucket, Prefix: cfg.StoragePrefix,
		Endpoint: cfg.StorageEndpoint, AccessKey: cfg.StorageAccess, SecretKey: cfg.StorageSecret})
	if err != nil {
		return err
	}
	res, err := localseed.Run(ctx, db, store, localseed.Options{ImagesDir: cfg.ImagesDir, GarmentsDir: cfg.GarmentsDir, ReelsDir: cfg.ReelsDir, MediaBaseURL: cfg.MediaBaseURL,
		DetectAccounts: cfg.DetectAccounts, ReviewEmail: cfg.ReviewEmail, Logf: logf})
	if err != nil {
		return err
	}
	return printJSON(map[string]any{"created_this_run": res.Created, "seed_totals": res.Totals, "retired_earlier_seed": res.Retired, "walkers": res.Walkers, "posts_skipped_no_photograph": res.PostsSkipped, "social_created_this_run": res.Social, "social_totals": res.SocialTotals, "live_and_events": res.Live, "review_account": res.Review})
}

func logf(f string, a ...any) { fmt.Printf(f+"\n", a...) }

// runSandbox plans (the default), loads or removes on the sandbox. A write
// opens the bucket through the machine's Google credentials and reads nothing
// of the environment but the names FromEnv checked.
func runSandbox(ctx context.Context, cfg *localseed.Config, db *repository.DB) error {
	write := cfg.Mode == localseed.ModeWrite
	if cfg.Action == localseed.ActionRemove {
		var store storage.Store = planStore{prefix: cfg.StoragePrefix, bucket: cfg.StorageBucket}
		if write {
			var err error
			if store, err = openSandboxStore(ctx, cfg); err != nil {
				return err
			}
		}
		res, err := localseed.Remove(ctx, db, store, localseed.RemoveOptions{DryRun: !write, ReviewEmail: cfg.ReviewEmail, Logf: logf})
		if err != nil {
			return err
		}
		return printJSON(map[string]any{"mode": cfg.Mode, "action": cfg.Action, "removed": res})
	}
	spec, err := localseed.Load()
	if err != nil {
		return err
	}
	review, err := localseed.PlanReview(ctx, db, cfg.ReviewEmail)
	if err != nil {
		return err
	}
	if !write {
		plan, err := localseed.PlanLoad(ctx, db, cfg.ImagesDir)
		if err != nil {
			return err
		}
		return printJSON(map[string]any{"mode": cfg.Mode, "action": cfg.Action, "would_write": plan, "review_account": review, "to_write_run": "make seed-sandbox CONFIRM=sandbox"})
	}
	blockers, _, _, err := localseed.Preflight(ctx, db, spec)
	if err != nil {
		return err
	}
	if blockers = append(blockers, review.Blockers...); len(blockers) > 0 {
		return fmt.Errorf("the sandbox is not ready for the seed: %v", blockers)
	}
	store, err := openSandboxStore(ctx, cfg)
	if err != nil {
		return err
	}
	res, err := localseed.Run(ctx, db, store, sandboxOptions(cfg, logf))
	if err != nil {
		return err
	}
	rb, err := localseed.CheckReadBack(ctx, db, store, "")
	if err != nil {
		return err
	}
	out := map[string]any{"mode": cfg.Mode, "action": cfg.Action, "created_this_run": res.Created, "seed_totals": res.Totals,
		"posts_skipped_no_photograph": res.PostsSkipped, "social_created_this_run": res.Social, "live_and_events": res.Live, "read_back": rb,
		"review_account": res.Review}
	problems := rb.Problems
	if cfg.ReviewEmail != "" {
		rrb, err := localseed.CheckReviewReadBack(ctx, db, store, cfg.ReviewEmail)
		if err != nil {
			return err
		}
		out["review_read_back"] = rrb
		problems = append(problems, rrb.Problems...)
	}
	if err := printJSON(out); err != nil {
		return err
	}
	if len(problems) > 0 {
		return fmt.Errorf("the seed does not read back through the API shapes: %v", problems)
	}
	return nil
}

// planStore stands in for the bucket on a dry run, which only reads its name
// and prefix; any other call is a bug and panics.
type planStore struct {
	storage.Store
	prefix, bucket string
}

func (p planStore) Prefix() string { return p.prefix }
func (p planStore) Bucket() string { return p.bucket }

func openSandboxStore(ctx context.Context, cfg *localseed.Config) (storage.Store, error) {
	return storage.Open(ctx, config.Storage{Driver: "gcs", Bucket: cfg.StorageBucket, Prefix: cfg.StoragePrefix})
}

func printJSON(v any) error {
	out, err := json.MarshalIndent(v, "", "  ")
	if err != nil {
		return err
	}
	fmt.Println(string(out))
	return nil
}

// sandboxOptions is the load's options on the sandbox: the photographs, the 3D garments and the
// Reel ladders (only the owner-generated clips load there; localseed.sandboxClip). Leaving
// ReelsDir out left the sandbox with no Reels at all (N350 D1).
func sandboxOptions(cfg *localseed.Config, logf func(string, ...any)) localseed.Options {
	return localseed.Options{ImagesDir: cfg.ImagesDir, GarmentsDir: cfg.GarmentsDir, ReelsDir: cfg.ReelsDir,
		Sandbox: true, ReviewEmail: cfg.ReviewEmail, Logf: logf}
}
