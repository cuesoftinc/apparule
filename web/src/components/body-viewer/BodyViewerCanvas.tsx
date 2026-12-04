"use client";

import { useEffect, useRef, useState } from "react";
import clsx from "clsx";
import { Banner } from "@/components/ui/Banner";
import { Chip } from "@/components/ui/Chip";
import { Skeleton } from "@/components/ui/Skeleton";
import { createBodyScene, type BodyScene, type BodyView } from "./bodyScene";
import type { BodyViewerProps } from "./BodyViewer";
import { webglAvailable } from "./webgl";

type Status = "loading" | "ready" | "error";
interface Outcome {
  key: string;
  status: Status;
  failure: string;
  hasRings: boolean;
}

// Touch target 44 px; hover and pressed are colour changes on the chip's own transition.
const TOUCH_CHIP = "min-h-[44px] min-w-[44px] justify-center px-4";
const HOVER_CHIP = {
  default:
    "enabled:hover:border-text-2/40 enabled:hover:bg-border/30 enabled:active:bg-[rgba(128,128,128,0.18)]",
  selected: "enabled:hover:bg-text/85 enabled:active:bg-text/70",
};

const PRESETS: { view: Exclude<BodyView, "free">; label: string }[] = [
  { view: "front", label: "Front" },
  { view: "side", label: "Side" },
  { view: "back", label: "Back" },
];

export default function BodyViewerCanvas({
  modelUrl,
  hdriUrl,
  fallbackSrc,
  initialView = "front",
  showRings = false,
  className,
}: BodyViewerProps) {
  const host = useRef<HTMLDivElement>(null);
  const sceneRef = useRef<BodyScene | null>(null);
  const [supported] = useState(webglAvailable);
  const [view, setView] = useState<BodyView>(initialView);
  const [rings, setRings] = useState(showRings);
  const [attempt, setAttempt] = useState(0);
  // The outcome belongs to one load; a new model, HDRI or retry starts as loading again.
  const loadKey = `${modelUrl}|${hdriUrl}|${attempt}`;
  const [outcome, setOutcome] = useState<Outcome | null>(null);
  const current = outcome?.key === loadKey ? outcome : null;
  const status: Status = current?.status ?? "loading";
  const failure = current?.failure ?? "";
  const hasRings = current?.hasRings ?? false;
  const message = supported
    ? failure
    : "3D preview needs WebGL, which this browser does not offer.";
  // What a rebuilt scene starts with: the viewer's view and rings choice, not the props.
  const latest = useRef({ view: initialView, rings: showRings });

  useEffect(() => {
    const container = host.current;
    if (!container) return;
    if (!supported) return;
    let cancelled = false;
    let failed = false;
    let scene: BodyScene | null = null;
    const abort = new AbortController();
    const finish = (next: Omit<Outcome, "key">) =>
      setOutcome({ key: loadKey, ...next });
    createBodyScene({
      container,
      signal: abort.signal,
      modelUrl,
      hdriUrl,
      view: latest.current.view,
      showRings: latest.current.rings,
      onViewChange: (next) => {
        latest.current.view = next;
        setView(next);
      },
      onError: (e) => {
        if (cancelled) return;
        failed = true;
        // A lost context releases the scene at once, before the fallback shows.
        scene?.dispose();
        scene = null;
        sceneRef.current = null;
        finish({ status: "error", failure: e.message, hasRings: false });
      },
    })
      .then((created) => {
        if (cancelled || failed) {
          created.dispose();
          return;
        }
        scene = created;
        sceneRef.current = created;
        finish({ status: "ready", failure: "", hasRings: created.hasRings() });
      })
      .catch((e: unknown) => {
        if (cancelled) return;
        finish({
          status: "error",
          failure:
            e instanceof Error
              ? e.message
              : "The 3D model could not be loaded.",
          hasRings: false,
        });
      });
    return () => {
      cancelled = true;
      abort.abort();
      sceneRef.current = null;
      scene?.dispose();
    };
  }, [modelUrl, hdriUrl, supported, loadKey]);

  if (!supported || status === "error") {
    return (
      <div className={clsx("flex flex-col gap-3", className)}>
        <Banner
          tone="warn"
          actionLabel={supported ? "Retry" : undefined}
          onAction={supported ? () => setAttempt((n) => n + 1) : undefined}
        >
          The 3D body could not be shown{message ? `: ${message}` : "."}
        </Banner>
        {fallbackSrc ? (
          // eslint-disable-next-line @next/next/no-img-element -- static fallback picture
          <img
            src={fallbackSrc}
            alt="Body model preview"
            className="mx-auto max-h-[520px] w-auto rounded-card"
          />
        ) : null}
      </div>
    );
  }

  return (
    <div className={clsx("flex flex-col gap-3", className)}>
      <div
        data-testid="body-viewer-stage"
        data-status={status}
        className="relative h-[520px] w-full overflow-hidden rounded-card border border-border bg-bg-elev"
      >
        <div
          ref={host}
          className="absolute inset-0 cursor-grab active:cursor-grabbing"
        />
        {status === "loading" ? (
          <Skeleton kind="media" className="absolute inset-0 h-full" />
        ) : null}
      </div>
      <div className="flex flex-wrap items-center gap-2">
        {PRESETS.map((p) => (
          <Chip
            key={p.view}
            label={p.label}
            kind={view === p.view ? "selected" : "default"}
            className={clsx(
              TOUCH_CHIP,
              view === p.view ? HOVER_CHIP.selected : HOVER_CHIP.default,
            )}
            disabled={status !== "ready"}
            onClick={() => {
              latest.current.view = p.view;
              setView(p.view);
              sceneRef.current?.setView(p.view);
            }}
          />
        ))}
        {hasRings ? (
          <Chip
            label="Measurement Rings"
            kind={rings ? "selected" : "default"}
            className={clsx(
              TOUCH_CHIP,
              rings ? HOVER_CHIP.selected : HOVER_CHIP.default,
            )}
            disabled={status !== "ready"}
            onClick={() => {
              const next = !rings;
              latest.current.rings = next;
              setRings(next);
              sceneRef.current?.setRings(next);
            }}
          />
        ) : null}
      </div>
    </div>
  );
}
