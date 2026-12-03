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
  const [status, setStatus] = useState<Status>("loading");
  const [view, setView] = useState<BodyView>(initialView);
  const [rings, setRings] = useState(showRings);
  const [failure, setFailure] = useState("");
  const message = supported
    ? failure
    : "3D preview needs WebGL, which this browser does not offer.";
  const initial = useRef({ view: initialView, rings: showRings });

  useEffect(() => {
    const container = host.current;
    if (!container) return;
    if (!supported) return;
    let cancelled = false;
    let scene: BodyScene | null = null;
    createBodyScene({
      container,
      modelUrl,
      hdriUrl,
      view: initial.current.view,
      showRings: initial.current.rings,
      onViewChange: setView,
      onError: (e) => {
        if (cancelled) return;
        setFailure(e.message);
        setStatus("error");
      },
    })
      .then((created) => {
        if (cancelled) {
          created.dispose();
          return;
        }
        scene = created;
        sceneRef.current = created;
        setStatus("ready");
      })
      .catch((e: unknown) => {
        if (cancelled) return;
        setFailure(
          e instanceof Error ? e.message : "The 3D model could not be loaded.",
        );
        setStatus("error");
      });
    return () => {
      cancelled = true;
      sceneRef.current = null;
      scene?.dispose();
    };
  }, [modelUrl, hdriUrl, supported]);

  if (!supported || status === "error") {
    return (
      <div className={clsx("flex flex-col gap-3", className)}>
        <Banner tone="warn">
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
            disabled={status !== "ready"}
            onClick={() => {
              setView(p.view);
              sceneRef.current?.setView(p.view);
            }}
          />
        ))}
        <Chip
          label="Measurement rings"
          kind={rings ? "selected" : "default"}
          disabled={status !== "ready"}
          onClick={() => {
            const next = !rings;
            setRings(next);
            sceneRef.current?.setRings(next);
          }}
        />
      </div>
    </div>
  );
}
