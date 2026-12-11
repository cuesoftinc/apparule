"use client";

// Body3D — the signed-in person's own 3D body, built from their saved measurements: <Body3D view? stageClassName? controls? compact? refreshKey? onMeasure? className? />. Drag turns it, wheel or pinch zooms, Reset View returns to the front; loading, error and no-measurements states are built in.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { useCallback, useEffect, useState } from "react";
import { Banner } from "@/components/ui/Banner";
import { Skeleton, SkeletonBlock } from "@/components/ui/Skeleton";
import type { BodyLookInput, BodyModel } from "@/models/entities/body-model";
import { vaultRepo } from "@/models/repositories/vault-repo";
import { BodyLookPicker } from "./BodyLookPicker";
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
  /** Show the look picker (hairstyle, hair colour, skin tone) under the body: the Measure tab's panel. */
  lookPicker?: boolean;
  className?: string;
}

type Built = Extract<BodyModel, { status: "ready" | "no_measurements" }>;

type Load =
  | { state: "loading" }
  | { state: "building" }
  | { state: "error" }
  | { state: "done"; body: Built };

/** Ask again after 2 s, then 3 s, 4.5 s and on to 15 s; a body that is not built after about 10 minutes is an error. */
const POLL_MAX = 45;
const pollPause = (n: number) => Math.min(2000 * 1.5 ** n, 15000);

/** Reads the body until it is built: a body still building is asked for again with a growing pause, and onBuilding tells the screen. Resolves null when the caller has gone. */
async function readBuilt(
  wanted: () => boolean,
  onBuilding?: () => void,
): Promise<Built | null> {
  for (let n = 0; wanted(); n++) {
    const body = await vaultRepo.body();
    if (!wanted()) return null;
    if (body.status === "failed") throw new Error(body.reason);
    if (body.status !== "building") return body;
    if (n >= POLL_MAX) throw new Error("body build timed out");
    onBuilding?.();
    await new Promise((resolve) => setTimeout(resolve, pollPause(n)));
  }
  return null;
}

/** The loading view: the stage and, with controls, the row of four chips, so nothing moves when the body arrives. */
export function Body3DSkeleton({
  stageClassName = "h-[520px]",
  controls = true,
  building = false,
  className,
}: Pick<Body3DProps, "stageClassName" | "controls" | "className"> & {
  /** The body is being fitted: the stage says so. */
  building?: boolean;
}) {
  const t = useT();
  return (
    <div
      className={clsx("flex flex-col gap-3", className)}
      data-testid="body3d-loading"
      role="status"
      aria-label={t(
        building ? "Building your 3D body" : "Loading your 3D body",
      )}
    >
      <div className="relative">
        <Skeleton
          kind="media"
          className={clsx("w-full rounded-card", stageClassName)}
        />
        {building ? (
          <p className="absolute inset-x-0 top-1/2 -translate-y-1/2 text-center text-body font-semibold text-text-2">
            {t("Building your 3D body")}
          </p>
        ) : null}
      </div>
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
  lookPicker = false,
  className,
}: Body3DProps) {
  const t = useT();
  const [load, setLoad] = useState<Load>({ state: "loading" });
  const [attempt, setAttempt] = useState(0);
  const [rebuilding, setRebuilding] = useState(false);
  const [saveFailed, setSaveFailed] = useState(false);
  const retry = useCallback(() => {
    setLoad({ state: "loading" });
    setAttempt((n) => n + 1);
  }, []);

  useEffect(() => {
    let live = true;
    readBuilt(
      () => live,
      () => setLoad({ state: "building" }),
    )
      .then((body) => live && body && setLoad({ state: "done", body }))
      .catch(() => live && setLoad({ state: "error" }));
    return () => {
      live = false;
    };
  }, [attempt, refreshKey]);

  // A choice is saved, then the body is read again: the server builds it with the new look. The old body stays until the new one arrives.
  const choose = useCallback((change: BodyLookInput) => {
    setSaveFailed(false);
    setRebuilding(true);
    vaultRepo
      .setBodyLook(change)
      .then(() => readBuilt(() => true))
      .then((body) => body && setLoad({ state: "done", body }))
      .catch(() => setSaveFailed(true))
      .finally(() => setRebuilding(false));
  }, []);

  if (load.state === "loading" || load.state === "building") {
    return (
      <Body3DSkeleton
        stageClassName={stageClassName}
        controls={controls}
        building={load.state === "building"}
        className={className}
      />
    );
  }
  if (load.state === "error") {
    return (
      <div className={clsx("flex flex-col gap-3", className)}>
        <Banner tone="warn" actionLabel={t("Retry")} onAction={retry}>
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
          <Pressable
            type="button"
            onClick={onMeasure}
            className="cursor-pointer text-body font-semibold text-accent-text transition-colors duration-120 ease-standard hover:underline active:opacity-70 motion-reduce:transition-none"
          >
            {t("Take Measurements")}
          </Pressable>
        ) : null}
      </div>
    );
  }
  const viewer = (
    <BodyViewer
      modelUrl={load.body.model_url}
      hdriUrl={BODY_HDRI_URL}
      view={view}
      stageClassName={stageClassName}
      controls={controls}
      className={lookPicker ? undefined : className}
    />
  );
  if (!lookPicker) return viewer;
  return (
    <div className={clsx("flex flex-col gap-5", className)}>
      {viewer}
      {saveFailed ? (
        <Banner tone="warn">
          {t("Your look could not be saved. Try again.")}
        </Banner>
      ) : null}
      <BodyLookPicker
        look={load.body.look}
        onChange={choose}
        busy={rebuilding}
      />
    </div>
  );
}
