package service

import (
	"context"
	"log/slog"
)

// CheckRenderCredits is the daily look at the photo Try On provider's balance. Only the try on worker holds the provider's key, so it reads the
// balance and logs it (an error at 0, a warning when low: "render provider out of credits" and "render provider credits low" are matched by the
// monitors in cuesoft-iac); this wakes it once and logs a warning when it cannot be asked. Without a worker to wake it does nothing, and a
// failure never fails the sweep that calls it.
func (s *Services) CheckRenderCredits(ctx context.Context) {
	if s == nil || s.TryOnCredits == nil {
		return
	}
	if err := s.TryOnCredits(ctx); err != nil {
		slog.WarnContext(ctx, "render provider credit check failed", "step", "sweep", "error", err)
	}
}
