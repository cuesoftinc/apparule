// Package logging builds the service's stdout logger.
package logging

import (
	"io"
	"log/slog"
	"strings"
)

// New returns a JSON logger filtered at level (LOG_LEVEL; info when unset) whose
// lines carry a Cloud Logging severity in place of slog's level.
func New(w io.Writer, level string) *slog.Logger {
	return slog.New(slog.NewJSONHandler(w, &slog.HandlerOptions{
		Level:       ParseLevel(level),
		ReplaceAttr: severity,
	}))
}

// ParseLevel reads debug, info, warn or error; anything else is info.
func ParseLevel(level string) slog.Level {
	switch strings.ToLower(strings.TrimSpace(level)) {
	case "debug":
		return slog.LevelDebug
	case "warn", "warning":
		return slog.LevelWarn
	case "error":
		return slog.LevelError
	default:
		return slog.LevelInfo
	}
}

// Cloud Logging reads severity from a JSON line; a line without one is filed as debug.
func severity(groups []string, a slog.Attr) slog.Attr {
	if len(groups) > 0 || a.Key != slog.LevelKey {
		return a
	}
	level, _ := a.Value.Any().(slog.Level)
	switch {
	case level >= slog.LevelError:
		return slog.String("severity", "ERROR")
	case level >= slog.LevelWarn:
		return slog.String("severity", "WARNING")
	case level >= slog.LevelInfo:
		return slog.String("severity", "INFO")
	default:
		return slog.String("severity", "DEBUG")
	}
}
