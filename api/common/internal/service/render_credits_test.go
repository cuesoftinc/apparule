package service

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"strings"
	"testing"
)

func TestCheckRenderCreditsAsksTheWorkerOnceAndNeverFails(t *testing.T) {
	var logs bytes.Buffer
	previous := slog.Default()
	slog.SetDefault(slog.New(slog.NewTextHandler(&logs, nil)))
	defer slog.SetDefault(previous)

	(&Services{}).CheckRenderCredits(context.Background()) // no worker: nothing to ask, nothing to log
	if logs.Len() != 0 {
		t.Fatalf("a deployment with no try on worker logged %q", logs.String())
	}

	asked := 0
	s := &Services{TryOnCredits: func(context.Context) error { asked++; return nil }}
	s.CheckRenderCredits(context.Background())
	if asked != 1 || logs.Len() != 0 {
		t.Fatalf("asked %d times, logged %q", asked, logs.String())
	}

	s.TryOnCredits = func(context.Context) error { return errors.New("the try on worker answered 502 to the credit check") }
	s.CheckRenderCredits(context.Background())
	if out := logs.String(); !strings.Contains(out, "level=WARN") || !strings.Contains(out, "render provider credit check failed") {
		t.Fatalf("a worker that cannot be asked must warn, got %q", out)
	}
}
