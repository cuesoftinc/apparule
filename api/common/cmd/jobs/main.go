// Command jobs runs one scheduled job and exits (system-design.md §6.7):
//
//	jobs captures | orders | payments | retention | reconcile | migrate
//	jobs staff grant|revoke <email>
//	jobs terms-notice rows <skip> | mail <skip> <n> (the notice that the terms change)
//	jobs held             (list the dead-letter hold: IDs, types, why; never bodies)
//	jobs replay <held_id> (send one held message again, then remove it from the hold; never a money event)
//	jobs resolve <held_id> (remove a held money event once commerce's fresh decision is applied)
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
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/app"
	"github.com/cuesoftinc/apparule/api/common/internal/bus"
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
	if len(args) > 0 && args[0] == "held" {
		return runHold(ctx, cfg, args)
	}
	if len(args) > 0 && args[0] == "discard" {
		return runDiscard(ctx, cfg, args)
	}
	a, err := app.New(ctx, cfg)
	if err != nil {
		return err
	}
	defer a.Close()

	if len(args) > 0 && args[0] == "resolve" {
		return runResolve(ctx, cfg, a.Services, args)
	}
	if len(args) > 0 && args[0] == "replay" {
		return runReplay(ctx, cfg, a.Services, args)
	}
	if len(args) > 0 && args[0] == "staff" {
		return runStaff(ctx, a.Services, args[1:])
	}
	if len(args) > 0 && args[0] == "terms-notice" {
		return runTermsNotice(ctx, a.Services, args[1:])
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

// runTermsNotice is `jobs terms-notice rows <skip>`, which gives every account
// the activity row once, and `jobs terms-notice mail <skip> <n>`, which mails
// up to n designers who have the row and no mail. skip is a pattern of the test
// addresses to leave out. It prints counts only.
func runTermsNotice(ctx context.Context, s *service.Services, args []string) error {
	switch {
	case len(args) == 2 && args[0] == "rows":
		n, err := s.SendTermsNotice(ctx, args[1])
		if err != nil {
			return err
		}
		slog.Info("terms notice rows written", "count", n)
	case len(args) == 3 && args[0] == "mail":
		limit, err := strconv.Atoi(args[2])
		if err != nil {
			return fmt.Errorf("terms-notice mail: %q is no number", args[2])
		}
		n, unreachable, err := s.MailTermsNotice(ctx, args[1], limit)
		if err != nil {
			return err
		}
		slog.Info("terms notice mails queued", "count", n, "unreachable_addresses", unreachable)
	default:
		return fmt.Errorf("usage: jobs terms-notice rows <skip> | jobs terms-notice mail <skip> <n>")
	}
	return nil
}

// runHold lists the dead-letter hold. It needs no database.
func runHold(ctx context.Context, cfg *config.Config, args []string) error {
	if cfg.BusDriver != config.DriverPubSub {
		return fmt.Errorf("%s: the hold exists only on Pub/Sub (BUS_DRIVER=%s)", args[0], cfg.BusDriver)
	}
	hold, err := bus.NewPubSubHold(ctx, cfg.PubSub.Project, cfg.PubSub.TopicPrefix)
	if err != nil {
		return err
	}
	defer hold.Close()
	return listHeld(ctx, hold)
}

// runReplay is `jobs replay <held_id>` (bus.Replay): a results message, or a
// requests command common's outbox vouches for; never money or an uploads message.
func runReplay(ctx context.Context, cfg *config.Config, s *service.Services, args []string) error {
	if cfg.BusDriver != config.DriverPubSub {
		return fmt.Errorf("replay: the hold exists only on Pub/Sub (BUS_DRIVER=%s)", cfg.BusDriver)
	}
	if len(args) != 2 || args[1] == "" {
		return fmt.Errorf("usage: jobs replay <held_id> (from the \"refused message kept for replay\" line, or jobs held)")
	}
	hold, err := bus.NewPubSubHold(ctx, cfg.PubSub.Project, cfg.PubSub.TopicPrefix)
	if err != nil {
		return err
	}
	defer hold.Close()
	m, err := bus.Replay(ctx, hold, hold.Publish, func(ctx context.Context, m bus.Held) (bool, error) {
		return s.OutboxVouches(ctx, m.Data)
	}, s.Store, args[1])
	if err != nil {
		return err
	}
	fmt.Printf("replayed %s (%s, refused on %s)\n", m.ID, bus.HeldType(m.Data), m.Attributes["refused_route"])
	return nil
}

// runResolve is `jobs resolve <held_id>`: it removes a held money event once
// common shows its outcome applied (commerce decided it again: the payments
// sweep re-sends the stored payment event). Money is never replayed.
func runResolve(ctx context.Context, cfg *config.Config, s *service.Services, args []string) error {
	if cfg.BusDriver != config.DriverPubSub {
		return fmt.Errorf("resolve: the hold exists only on Pub/Sub (BUS_DRIVER=%s)", cfg.BusDriver)
	}
	if len(args) != 2 || args[1] == "" {
		return fmt.Errorf("usage: jobs resolve <held_id> (a held money event, from jobs held)")
	}
	hold, err := bus.NewPubSubHold(ctx, cfg.PubSub.Project, cfg.PubSub.TopicPrefix)
	if err != nil {
		return err
	}
	defer hold.Close()
	m, err := bus.Resolve(ctx, hold, func(ctx context.Context, m bus.Held) (bool, error) {
		return s.HeldMoneyApplied(ctx, m.Data)
	}, args[1])
	if err != nil {
		return err
	}
	fmt.Printf("resolved %s (%s, refused on %s): its outcome is applied\n", m.ID, bus.HeldType(m.Data), m.Attributes["refused_route"])
	return nil
}

// runDiscard removes one handled, non-money held message: jobs discard <held_id> <reason>.
func runDiscard(ctx context.Context, cfg *config.Config, args []string) error {
	if cfg.BusDriver != config.DriverPubSub {
		return fmt.Errorf("discard: the hold exists only on Pub/Sub (BUS_DRIVER=%s)", cfg.BusDriver)
	}
	if len(args) < 3 || args[1] == "" {
		return fmt.Errorf("usage: jobs discard <held_id> <reason> (a handled message that is not money, from jobs held)")
	}
	hold, err := bus.NewPubSubHold(ctx, cfg.PubSub.Project, cfg.PubSub.TopicPrefix)
	if err != nil {
		return err
	}
	defer hold.Close()
	m, err := bus.Discard(ctx, hold, args[1], strings.Join(args[2:], " "))
	if err != nil {
		return err
	}
	fmt.Printf("discarded %s (%s, refused on %s)\n", m.ID, bus.HeldType(m.Data), m.Attributes["refused_route"])
	return nil
}

// listHeld prints every held message's ID, type, why and when, never its
// body, then hands them all back untouched.
func listHeld(ctx context.Context, hold *bus.PubSubHold) error {
	var leased []string
	defer func() {
		if len(leased) > 0 {
			_ = hold.Release(context.WithoutCancel(ctx), leased)
		}
	}()
	for {
		batch, err := hold.Pull(ctx)
		if err != nil {
			return err
		}
		if len(batch) == 0 {
			return nil
		}
		for _, m := range batch {
			leased = append(leased, m.AckID)
			// The type is read from the envelope (a try-on dead-letter record unwrapped), never the attributes.
			fmt.Printf("%s\t%s\t%s\t%s\t%s\t%s\t%s\n", m.ID, m.Published.UTC().Format(time.RFC3339), bus.HeldType(m.Data),
				m.Attributes["refused_reason"], m.Attributes["refused_route"], m.Attributes[bus.HeldDataAttr], m.Attributes["held_from"])
		}
	}
}
