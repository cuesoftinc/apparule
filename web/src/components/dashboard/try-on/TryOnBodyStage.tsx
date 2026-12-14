"use client";

// TryOnBodyStage: the ONE place Try On and the sketch studio mount the 3D
// viewer. Everything the screens ask of the 3D body goes through these props;
// swapping the renderer for the reusable body widget changes this file only.
import { useMemo } from "react";
import { BodyViewer } from "@/components/body-viewer/BodyViewer";
import type { GarmentLook } from "@/components/body-viewer/garmentLook";
import { landingAsset } from "@/lib/landing-asset";

export const DEFAULT_HDRI_URL = landingAsset("/landing/models/studio.hdr");

export interface TryOnBodyStageProps {
  /** The .glb to show: the shopper's body wearing the garment, or a garment alone. */
  glbUrl: string;
  /** Material look for the glb's "garment" material; changing it retints live, never reloads. */
  garment?: GarmentLook | null;
  /** The wearer's skin colour (sRGB hex): the fitted body is plain, so it takes it. */
  skin?: string | null;
  /** Equirectangular .hdr for the light; defaults to the app's studio. */
  hdriUrl?: string;
  /** Static picture shown when WebGL or the model is unavailable. */
  fallbackSrc?: string;
  className?: string;
}

export function TryOnBodyStage({
  glbUrl,
  garment = null,
  skin = null,
  hdriUrl = DEFAULT_HDRI_URL,
  fallbackSrc,
  className,
}: TryOnBodyStageProps) {
  // A stable look object: the viewer re-applies only when a value changed.
  const look = useMemo(
    () => garment,
    // eslint-disable-next-line react-hooks/exhaustive-deps -- keyed by value
    [
      garment?.colour,
      garment?.roughness,
      garment?.sheen,
      garment?.sheenRoughness,
      garment?.normalScale,
    ],
  );
  return (
    <div data-testid="try-on-stage" className={className}>
      <BodyViewer
        modelUrl={glbUrl}
        hdriUrl={hdriUrl}
        fallbackSrc={fallbackSrc}
        garment={look}
        skin={skin}
        initialView="front"
      />
    </div>
  );
}
