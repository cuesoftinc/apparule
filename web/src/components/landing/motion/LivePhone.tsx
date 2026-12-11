"use client";

import { useRef, type CSSProperties } from "react";
import { Device } from "../device/Recording";
import type { Clip } from "../landing-clips";
import type { RecordingOptions } from "../device/Recording";
import { useLiveLoop } from "./useLiveLoop";
import { useTilt } from "./useTilt";
import { useWiggle } from "./useWiggle";
import "./motion.css";

export const PHONE_TILT_DEG = 9;

// A phone of the app: its recording in the device frame, floating gently while
// it is on screen, tilting toward the pointer and shaking on hover or tap.
// The recording plays inside the frame (device/Recording); the float, the
// tilt and the shake are the page's own motion and absent until the page has
// switched its motion on.
export function LivePhone({
  clip,
  sizes,
  index = 0,
  group,
  order,
}: {
  clip: Clip;
  sizes: string;
  /** Position among the phones of a row (offsets the float). */
  index?: number;
} & Pick<RecordingOptions, "group" | "order">) {
  const ref = useRef<HTMLDivElement | null>(null);
  useLiveLoop(ref);
  useTilt(ref, { max: PHONE_TILT_DEG });
  useWiggle(ref);
  return (
    <div
      ref={ref}
      className="ln-live"
      data-screen={clip.id ?? clip.picture ?? undefined}
      style={{ "--lp-i": index } as CSSProperties}
    >
      <Device
        clip={clip}
        size="fluid"
        sizes={sizes}
        group={group}
        order={order}
      />
    </div>
  );
}
