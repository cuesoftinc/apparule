"use client";

import { useRef, type CSSProperties } from "react";
import { Device } from "../device/Recording";
import type { Clip } from "../landing-clips";
import type { RecordingOptions } from "../device/Recording";
import { useLiveLoop } from "./useLiveLoop";
import { useTilt } from "./useTilt";
import "./motion.css";

export const PHONE_TILT_DEG = 6;

// A phone of the app: its recording in the device frame, floating gently while
// it is on screen and tilting gently toward the pointer; it never shakes (owner, 13 Dec 2026).
// The recording plays inside the frame (device/Recording); the float and the
// tilt are the page's own motion and absent until the page has
// switched its motion on.
export function LivePhone({
  clip,
  sizes,
  index = 0,
  group,
}: {
  clip: Clip;
  sizes: string;
  /** Position among the phones of a row (offsets the float). */
  index?: number;
} & Pick<RecordingOptions, "group">) {
  const ref = useRef<HTMLDivElement | null>(null);
  useLiveLoop(ref);
  useTilt(ref, { max: PHONE_TILT_DEG });
  return (
    <div
      ref={ref}
      className="ln-live"
      data-screen={clip.id ?? clip.picture ?? undefined}
      style={{ "--lp-i": index } as CSSProperties}
    >
      <Device clip={clip} size="fluid" sizes={sizes} group={group} />
    </div>
  );
}
