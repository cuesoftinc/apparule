"use client";

// Lazy boundary for the Scalar embed (perf audit 2026-07-21): @scalar/api-reference-react
// is the app's single heaviest dependency, and `next/dynamic` alone only
// MOVES it out of the first-load chunks — the async chunk group still
// downloads right after hydration, so the settled /docs/api payload stayed
// ~1381KB encoded / ~4787KB decoded JS (network-recorded, TEST_MODE prod
// build). The payload diet (2026-07-21) therefore gates the import on USER
// INTENT: the first pointer / key / wheel / touch / scroll gesture, or the
// explicit "Load" button (the screen-reader path — SR virtual-cursor
// navigation doesn't always dispatch key events; the button always works).
// Bots, probes and bounces never pay for Scalar; any human interacting
// mounts it within their first gesture, and only the page shell ships
// eagerly. The placeholder reserves the embed's viewport slice (100dvh
// minus the sticky nav, via --scalar-custom-header-height set by the page
// on <main>) so the swap-in shifts no layout (audit: CLS 0.169 on this
// route). Theme forcing, the hidden theme toggle and
// `showDeveloperTools: "never"` live in ScalarApiReference — unchanged.

import { useEffect, useState } from "react";
import dynamic from "next/dynamic";
import { Button } from "@/components/ui/Button";
import { useT } from "@/i18n/I18nProvider";
import { freshImport } from "@/lib/fresh-import";

// One reserved box for every pre-mount state — placeholder and loading
// fallback share the same geometry, so arming the gate shifts nothing.
const RESERVED_BOX =
  "flex min-h-[calc(100dvh-var(--scalar-custom-header-height,0px))] flex-col items-center justify-center gap-3 text-caption text-text-2";

function ReferenceLoading() {
  const t = useT();
  return (
    <div role="status" className={RESERVED_BOX}>
      {t("Loading API reference…")}
    </div>
  );
}

const ScalarApiReference = dynamic(
  () =>
    freshImport(() => import("./ScalarApiReference")).then(
      (m) => m.ScalarApiReference,
    ),
  {
    ssr: false,
    loading: () => <ReferenceLoading />,
  },
);

/** First-gesture events that signal a real visitor (all passive). */
const INTENT_EVENTS = [
  "pointerdown",
  "pointermove",
  "keydown",
  "wheel",
  "touchstart",
  "scroll",
] as const;

export function ScalarApiReferenceLazy() {
  const t = useT();
  const [wanted, setWanted] = useState(false);

  useEffect(() => {
    if (wanted) return;
    const arm = () => setWanted(true);
    // a page nobody touches still draws its reference, once the shell has settled
    const settled = window.setTimeout(arm, 1500);
    const options: AddEventListenerOptions = { once: true, passive: true };
    for (const event of INTENT_EVENTS) {
      window.addEventListener(event, arm, options);
    }
    return () => {
      window.clearTimeout(settled);
      for (const event of INTENT_EVENTS) {
        window.removeEventListener(event, arm);
      }
    };
  }, [wanted]);

  if (wanted) {
    return <ScalarApiReference />;
  }

  return (
    <div className={RESERVED_BOX}>
      <Button kind="secondary" size="sm" onClick={() => setWanted(true)}>
        {t("Load the Interactive API Reference")}
      </Button>
    </div>
  );
}
