// Command jobs runs one scheduled job and exits (system-design.md §6.7):
//
//	jobs captures | orders | payments | retention | reconcile | migrate
//	jobs staff grant|revoke <email>
//
// Cloud Scheduler reaches the same jobs over POST /internal/jobs/<name> on the
// common service; this command runs them by hand and applies migrations.
package main

import (
	"context"
	"fmt"
	"log/slog"
	"os"
	"os/signal"
	"sort"
	"strings"
	"syscall"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/app"
	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/logging"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func main() {
	_, stop := logging.Setup(logging.ServiceCommon)
	defer stop()
	if err := run(os.Args[1:]); err != nil {
		slog.Error("job failed", "error", err)
		stop()
		os.Exit(1)
	}
}

func run(args []string) error {
	cfg, err := config.Load()
	if err != nil {
		return err
	}
	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()
	a, err := app.New(ctx, cfg)
	if err != nil {
		return err
	}
	defer a.Close()

	if len(args) > 0 && args[0] == "staff" {
		return runStaff(ctx, a.Services, args[1:])
	}

	jobs := a.Jobs(true, nil)

	names := make([]string, 0, len(jobs))
	for name := range jobs {
		names = append(names, name)
	}
	sort.Strings(names)
	if len(args) != 1 || jobs[args[0]] == nil {
		return fmt.Errorf("usage: jobs <%s>", strings.Join(names, "|"))
	}
	start := time.Now()
	if err := jobs[args[0]](ctx); err != nil {
		return err
	}
	slog.Info("job done", "job", args[0], "ms", time.Since(start).Milliseconds())
	return nil
}

// runStaff is `jobs staff grant|revoke <email>`: it sets is_staff on the
// account with that email and says what it did.
func runStaff(ctx context.Context, s *service.Services, args []string) error {
	if len(args) != 2 || (args[0] != "grant" && args[0] != "revoke") {
		return fmt.Errorf("usage: jobs staff grant|revoke <email>")
	}
	id, changed, err := s.SetStaff(ctx, args[1], args[0] == "grant")
	if err != nil {
		return err
	}
	slog.Info("staff "+args[0], "account", id, "changed", changed)
	return nil
}
