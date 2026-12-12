"use client";

// Scalar API reference embed (F0-8) — renders the interactive reference
// from the repo's canonical spec served at /docs/api/openapi.yaml. The
// embed follows the product theme contract (2026-07-20): Scalar's dark
// mode is FORCED to the resolved theme from ThemeProvider (system tracks
// the OS live) via `forceDarkModeState` — `darkMode` alone is only an
// initial hint and loses to Scalar's internal state. Scalar's own theme
// toggle is hidden (ours is the master) and the remote default fonts are
// disabled (self-host ethos: no external runtime dependencies). Scalar's
// developer toolbar ("Developer Tools · Configure · Share · Deploy") is
// disabled outright — its localhost default still surfaced author chrome
// on the public reference during local/TEST_MODE runs (audit 2026-07-20).
import { useSyncExternalStore } from "react";
import { ApiReferenceReact } from "@scalar/api-reference-react";
import "@scalar/api-reference-react/style.css";
import { useTheme } from "@/design/ThemeProvider";
import { tNow } from "@/i18n/marker";

// Hydration probe: false for the server/hydration render, true after.
const emptySubscribe = () => () => {};
function useHydrated(): boolean {
  return useSyncExternalStore(
    emptySubscribe,
    () => true,
    () => false,
  );
}

export function ScalarApiReference() {
  const { resolvedTheme } = useTheme();

  // Scalar reads `forceDarkModeState` ONCE at creation (a frozen override —
  // `updateConfiguration` never re-applies it), so: (1) skip the hydration
  // frame, where the provider still reports the server snapshot, so the
  // first create sees the real resolved theme; (2) remount on resolved-theme
  // changes (`key`) so every theme flip re-creates the app with the right
  // forced state — configuration only, no reaching into Scalar internals.
  const hydrated = useHydrated();
  if (!hydrated) return null;

  return (
    <ApiReferenceReact
      key={resolvedTheme}
      configuration={{
        url: "/docs/api/openapi.yaml",
        // the reference calls the deployment it is read on first: its own /api/v1 proxy reaches that deployment's backend
        servers: [
          { url: window.location.origin, description: tNow("This site") },
          { url: "https://api.apparule.com", description: "production" },
          {
            url: "https://staging-api.apparule.com",
            description: "staging",
          },
          {
            url: "http://localhost:8080",
            description: "a local api/common (make run-common)",
          },
        ],
        forceDarkModeState: resolvedTheme,
        hideDarkModeToggle: true,
        withDefaultFonts: false,
        // Public docs surface — never Scalar's dev toolbar (default is
        // "localhost", which leaks it in local + TEST_MODE builds).
        showDeveloperTools: "never",
        // Same leak class: Agent Scalar auto-enables on localhost-class
        // hosts (isLocalUrl), surfacing an AI-chat drawer that never exists
        // on the real deploy — disable outright.
        agent: { disabled: true },
      }}
    />
  );
}
