"use client";

// BodyViewer — photoreal 3D body (glTF) with front / side / back presets,
// orbit, and the measurement-ring overlay. Client-only: three.js is loaded
// lazily so it never reaches the server render or the first-load bundle.
import dynamic from "next/dynamic";
import { Skeleton } from "@/components/ui/Skeleton";
import type { BodyView } from "./bodyScene";

export type { BodyView } from "./bodyScene";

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
  className?: string;
}

const BodyViewerCanvas = dynamic(() => import("./BodyViewerCanvas"), {
  ssr: false,
  loading: () => (
    <Skeleton kind="media" className="h-full min-h-[320px] rounded-card" />
  ),
});

export function BodyViewer(props: BodyViewerProps) {
  return <BodyViewerCanvas {...props} />;
}
