"use client";

// BodyViewer — photoreal 3D body (glTF) with front / side / back presets,
// orbit, and the measurement-ring overlay. Client-only: three.js is loaded
// lazily so it never reaches the server render or the first-load bundle.
import dynamic from "next/dynamic";
import clsx from "clsx";
import { useEffect, useState } from "react";
import { TryOnNoticeCard } from "@/components/dashboard/try-on/TryOnNotice";
import { Skeleton } from "@/components/ui/Skeleton";
import { useT } from "@/i18n/I18nProvider";
import type { BodyView } from "./bodyScene";
import type { GarmentLook } from "./garmentLook";
import { freshImport } from "@/lib/fresh-import";

export type { BodyView } from "./bodyScene";
export type { GarmentLook } from "./garmentLook";

export interface BodyViewerProps {
  /** URL of the .glb exported by api/segmentation/body3d. */
  modelUrl: string;
  /** URL of an equirectangular .hdr (Poly Haven, CC0). */
  hdriUrl: string;
  /** Static picture shown when WebGL or the model is unavailable. */
  fallbackSrc?: string;
  initialView?: BodyView;
  /** A preset the parent drives; changing it turns the body to that view. */
  view?: Exclude<BodyView, "free">;
  /** Classes for the stage (its height); default 520 px tall. */
  stageClassName?: string;
  /** False hides the view chips and leaves one Reset View button over the stage. */
  controls?: boolean;
  showRings?: boolean;
  /** Retints the glb's "garment" material live; changing it never reloads the model. */
  garment?: GarmentLook | null;
  /** The wearer's skin colour (sRGB hex), read when the model loads: a body with plain skin takes it. */
  skin?: string | null;
  className?: string;
}

const BodyViewerCanvas = dynamic(
  () => freshImport(() => import("./BodyViewerCanvas")),
  {
    ssr: false,
    loading: () => (
      <Skeleton kind="media" className="h-full min-h-[320px] rounded-card" />
    ),
  },
);

/** A stage still loading after this long (script, model or lighting never arrived) is called off and offers Try Again. */
export const VIEWER_WAIT_MS = 60_000;

export function BodyViewer(props: BodyViewerProps) {
  const t = useT();
  const [attempt, setAttempt] = useState(0);
  const [loading, setLoading] = useState(true);
  const [stuck, setStuck] = useState(false);

  useEffect(() => {
    if (!loading) return;
    const id = setTimeout(() => setStuck(true), VIEWER_WAIT_MS);
    return () => clearTimeout(id);
  }, [loading, attempt]);

  if (stuck && loading) {
    return (
      <div className={clsx("flex flex-col gap-3", props.className)}>
        <TryOnNoticeCard
          testId="body-viewer-stuck"
          boxClassName={clsx("w-full", props.stageClassName ?? "h-[520px]")}
          title={t("Taking Longer Than Usual")}
          body={t("The 3D body is taking too long to load. Try again.")}
          action={{
            label: t("Try Again"),
            onClick: () => {
              setStuck(false);
              setLoading(true);
              setAttempt((n) => n + 1);
            },
          }}
        />
      </div>
    );
  }
  return (
    <BodyViewerCanvas key={attempt} {...props} onLoadingChange={setLoading} />
  );
}
