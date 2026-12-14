"use client";

import { Button } from "@/components/ui/Button";
import { useEffect, useRef, useState } from "react";
import clsx from "clsx";
import { TryOnNoticeCard } from "@/components/dashboard/try-on/TryOnNotice";
import { Chip } from "@/components/ui/Chip";
import { Skeleton } from "@/components/ui/Skeleton";
import {
  createBodyScene,
  type BodyScene,
  type BodyView,
  type FigureTone,
} from "./bodyScene";
import type { BodyViewerProps } from "./BodyViewer";
import { webglAvailable } from "./webgl";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

type Status = "loading" | "ready" | "error";
interface Outcome {
  key: string;
  status: Status;
  failure: string;
  hasRings: boolean;
  tone: FigureTone;
}

// Touch target 44 px; hover and pressed are colour changes on the chip's own transition.
const TOUCH_CHIP = "min-h-[44px] min-w-[44px] justify-center px-4";
const HOVER_CHIP = {
  default:
    "enabled:hover:border-text-2/40 enabled:hover:bg-border/30 enabled:active:bg-pressed",
  selected: "enabled:hover:bg-text/85 enabled:active:bg-text/70",
};

// Both themes stand the figure in a soft studio surface that fades into the card. Dark: the text token fading into the card, so deep skin
// or hair on near-black keeps its outline. Light: the border token, a gentle tint from the card. Lighter skin gets only a patch of floor
// for the shadow to fall on. light-dark() follows the colour scheme the tokens set.
const lit = (dark: number, light: number) =>
  `light-dark(color-mix(in srgb, var(--ap-border) ${light}%, var(--ap-bg-elev)), color-mix(in srgb, var(--ap-text) ${dark}%, var(--ap-bg-elev)))`;
export const STAGE_BACKDROP: Record<FigureTone, string> = {
  deep: `radial-gradient(ellipse 80% 84% at 50% 52%, ${lit(78, 55)} 0%, ${lit(78, 55)} 50%, ${lit(60, 40)} 66%, ${lit(30, 18)} 84%, ${lit(0, 0)} 100%)`,
  light: `radial-gradient(ellipse 44% 14% at 50% 91%, ${lit(30, 45)} 0%, ${lit(16, 25)} 55%, ${lit(0, 0)} 100%)`,
};

const PRESETS: { view: Exclude<BodyView, "free">; label: string }[] = [
  { view: "front", label: N_("Front") },
  { view: "side", label: N_("Side") },
  { view: "back", label: N_("Back") },
];

export type BodyViewerCanvasProps = BodyViewerProps & {
  /** Tells the wrapper whether the stage is still loading, so a load that never ends can be called off. */
  onLoadingChange?: (loading: boolean) => void;
};

export default function BodyViewerCanvas({
  modelUrl,
  hdriUrl,
  fallbackSrc,
  initialView = "front",
  view: drivenView,
  stageClassName = "h-[520px]",
  controls = true,
  showRings = false,
  garment = null,
  skin = null,
  className,
  onLoadingChange,
}: BodyViewerCanvasProps) {
  const t = useT();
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
  const hasRings = current?.hasRings ?? false;
  const tone = current?.tone ?? "deep";
  const loading = supported && status === "loading";
  // What a rebuilt scene starts with: the viewer's view and rings choice, not the props.
  const latest = useRef({
    view: initialView,
    rings: showRings,
    garment,
    skin,
  });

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
      garment: latest.current.garment,
      skin: latest.current.skin,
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
        finish({
          status: "error",
          failure: e.message,
          hasRings: false,
          tone: "deep",
        });
      },
    })
      .then((created) => {
        if (cancelled || failed) {
          created.dispose();
          return;
        }
        scene = created;
        sceneRef.current = created;
        finish({
          status: "ready",
          failure: "",
          hasRings: created.hasRings(),
          tone: created.tone,
        });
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
          tone: "deep",
        });
      });
    return () => {
      cancelled = true;
      abort.abort();
      sceneRef.current = null;
      scene?.dispose();
    };
  }, [modelUrl, hdriUrl, supported, loadKey]);

  useEffect(() => {
    onLoadingChange?.(loading);
  }, [loading, onLoadingChange]);

  // A new garment look reaches the loaded scene; a scene built later starts from it.
  useEffect(() => {
    latest.current.garment = garment;
    if (garment) sceneRef.current?.setGarmentLook(garment);
  }, [garment, status]);

  const driven = useRef(drivenView);
  useEffect(() => {
    if (!drivenView || drivenView === driven.current) return;
    driven.current = drivenView;
    latest.current.view = drivenView;
    sceneRef.current?.setView(drivenView);
  }, [drivenView]);

  const reset = () => {
    latest.current.view = "front";
    setView("front");
    sceneRef.current?.setView("front");
  };

  if (!supported || status === "error") {
    return (
      <div className={clsx("flex flex-col gap-3", className)}>
        <TryOnNoticeCard
          testId="body-viewer-error"
          boxClassName={clsx("w-full", stageClassName)}
          title={t("Couldn’t Show Your 3D Body")}
          body={
            supported
              ? t("Something went wrong. Try again.")
              : t("3D preview needs WebGL, which this browser does not offer.")
          }
          action={
            supported
              ? {
                  label: t("Try Again"),
                  onClick: () => setAttempt((n) => n + 1),
                }
              : undefined
          }
        />
        {fallbackSrc ? (
          // eslint-disable-next-line @next/next/no-img-element -- static fallback picture
          <img
            data-image-size="full"
            src={fallbackSrc}
            alt={t("Body model preview")}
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
        className={clsx(
          "relative w-full overflow-hidden rounded-card border border-border bg-bg-elev",
          stageClassName,
        )}
        data-tone={tone}
        style={{ backgroundImage: STAGE_BACKDROP[tone] }}
      >
        <div
          ref={host}
          className="absolute inset-0 cursor-grab active:cursor-grabbing"
        />
        {status === "loading" ? (
          <Skeleton kind="media" className="absolute inset-0 h-full" />
        ) : null}
        {!controls && status === "ready" ? (
          <Button
            kind="secondary"
            size="sm"
            type="button"
            aria-label={t("Reset view")}
            onClick={reset}
            className="absolute end-2 top-2"
          >
            {t("Reset")}
          </Button>
        ) : null}
      </div>
      <div
        className={clsx(
          "flex flex-wrap items-center gap-2",
          !controls && "hidden",
        )}
      >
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
        <Chip
          label={t("Reset View")}
          kind="default"
          className={clsx(TOUCH_CHIP, HOVER_CHIP.default)}
          disabled={status !== "ready"}
          onClick={reset}
        />
        {hasRings ? (
          <Chip
            label={t("Measurement Rings")}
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
