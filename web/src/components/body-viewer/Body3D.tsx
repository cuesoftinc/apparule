"use client";

// Body3D — the signed-in person's own 3D body, built from their saved measurements: <Body3D view? stageClassName? controls? compact? refreshKey? onMeasure? className? />. Drag turns it, wheel or pinch zooms, Reset View returns to the front; loading, error and no-measurements states are built in.
import clsx from "clsx";
import { useCallback, useEffect, useState } from "react";
import { Banner } from "@/components/ui/Banner";
import { Skeleton, SkeletonBlock } from "@/components/ui/Skeleton";
import type { BodyModel } from "@/models/entities/body-model";
import { vaultRepo } from "@/models/repositories/vault-repo";
import { BodyViewer, type BodyView } from "./BodyViewer";
import { useT } from "@/i18n/I18nProvider";

export const BODY_HDRI_URL = "/landing/models/studio.hdr";

export interface Body3DProps {
  /** A preset the parent drives (the panel's Front, Side and Back buttons). */
  view?: Exclude<BodyView, "free">;
  /** Classes for the stage (its height); default 520 px tall. */
  stageClassName?: string;
  /** False: no view chips, one Reset button over the stage (small panels). */
  controls?: boolean;
  /** Change it to read the body again (after a retake or a correction). */
  refreshKey?: string | number;
  /** The no-measurements state offers this action, e.g. open the capture. */
  onMeasure?: () => void;
  className?: string;
}

type Load =
  | { state: "loading" }
  | { state: "error" }
  | { state: "done"; body: BodyModel };

/** The loading view: the stage and, with controls, the row of four chips, so nothing moves when the body arrives. */
export function Body3DSkeleton({
  stageClassName = "h-[520px]",
  controls = true,
  className,
}: Pick<Body3DProps, "stageClassName" | "controls" | "className">) {
  const t = useT();
  return (
    <div
      className={clsx("flex flex-col gap-3", className)}
      data-testid="body3d-loading"
      role="status"
      aria-label={t("Loading your 3D body")}
    >
      <Skeleton
        kind="media"
        className={clsx("w-full rounded-card", stageClassName)}
      />
      {controls ? (
        <div className="flex flex-wrap items-center gap-2">
          {[0, 1, 2, 3].map((i) => (
            <SkeletonBlock key={i} className="h-[44px] w-[76px] rounded-pill" />
          ))}
        </div>
      ) : null}
    </div>
  );
}

export function Body3D({
  view,
  stageClassName = "h-[520px]",
  controls = true,
  refreshKey,
  onMeasure,
  className,
}: Body3DProps) {
  const t = useT();
  const [load, setLoad] = useState<Load>({ state: "loading" });
  const [attempt, setAttempt] = useState(0);
  const retry = useCallback(() => {
    setLoad({ state: "loading" });
    setAttempt((n) => n + 1);
  }, []);

  useEffect(() => {
    let live = true;
    vaultRepo
      .body()
      .then((body) => live && setLoad({ state: "done", body }))
      .catch(() => live && setLoad({ state: "error" }));
    return () => {
      live = false;
    };
  }, [attempt, refreshKey]);

  if (load.state === "loading") {
    return (
      <Body3DSkeleton
        stageClassName={stageClassName}
        controls={controls}
        className={className}
      />
    );
  }
  if (load.state === "error") {
    return (
      <div className={clsx("flex flex-col gap-3", className)}>
        <Banner tone="warn" actionLabel="Retry" onAction={retry}>
          {t("Your 3D body could not be loaded.")}
        </Banner>
      </div>
    );
  }
  if (load.body.status === "no_measurements") {
    return (
      <div
        data-testid="body3d-empty"
        className={clsx(
          "flex w-full flex-col items-center justify-center gap-3 rounded-card border border-border bg-bg-elev p-4 text-center",
          stageClassName,
          className,
        )}
      >
        <p className="text-body font-semibold text-text">
          {t("No 3D body yet")}
        </p>
        <p className="text-caption text-text-2">
          {t("Take your measurements and your body appears here.")}
        </p>
        {onMeasure ? (
          <button
            type="button"
            onClick={onMeasure}
            className="cursor-pointer text-body font-semibold text-accent-text transition-colors duration-120 ease-standard hover:underline active:opacity-70 motion-reduce:transition-none"
          >
            {t("Take Measurements")}
          </button>
        ) : null}
      </div>
    );
  }
  return (
    <BodyViewer
      modelUrl={load.body.model_url}
      hdriUrl={BODY_HDRI_URL}
      view={view}
      stageClassName={stageClassName}
      controls={controls}
      className={className}
    />
  );
}
