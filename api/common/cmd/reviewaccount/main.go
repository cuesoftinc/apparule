// Command reviewaccount makes the store review account on production
// (make review-account-production): the one marked account App Review signs in
// with, an adult designer with no payout details and no content. It plans by
// default and writes only with REVIEW_MODE=write and the typed REVIEW_CONFIRM,
// against the production database from Doppler apparule/prd. It never prints
// the address, the code or the connection string.
package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"

	"github.com/cuesoftinc/apparule/api/common/internal/localseed"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

func main() {
	cfg, err := localseed.ProductionFromEnv(os.Getenv)
	if err != nil {
		fmt.Fprintln(os.Stderr, "review account refused:", err)
		os.Exit(2)
	}
	if err := run(cfg); err != nil {
		fmt.Fprintln(os.Stderr, "review account failed:", err)
		os.Exit(1)
	}
}

func run(cfg *localseed.ProductionConfig) error {
	ctx := context.Background()
	db, err := repository.Open(ctx, cfg.DatabaseURL)
	if err != nil {
		return fmt.Errorf("open the database: %w", err) // never wraps the URL
	}
	defer db.Close()
	plan, err := localseed.PlanReview(ctx, db, cfg.ReviewEmail)
	if err != nil {
		return err
	}
	if cfg.Mode != localseed.ModeWrite {
		return printJSON(map[string]any{"mode": cfg.Mode, "review_account": plan, "to_write_run": "make review-account-production CONFIRM=production"})
	}
	if len(plan.Blockers) > 0 {
		return fmt.Errorf("production is not ready for the review account: %v", plan.Blockers)
	}
	res, err := localseed.RunReviewProduction(ctx, db, cfg.ReviewEmail, nil)
	if err != nil {
		return err
	}
	rb, err := localseed.CheckReviewProduction(ctx, db, cfg.ReviewEmail)
	if err != nil {
		return err
	}
	if err := printJSON(map[string]any{"mode": cfg.Mode, "written": res, "read_back": rb}); err != nil {
		return err
	}
	if len(rb.Problems) > 0 {
		return fmt.Errorf("the review account does not read back: %v", rb.Problems)
	}
	return nil
}

func printJSON(v any) error {
	out, err := json.MarshalIndent(v, "", "  ")
	if err != nil {
		return err
	}
	fmt.Println(string(out))
	return nil
}
