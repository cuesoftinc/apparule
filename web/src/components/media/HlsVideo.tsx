"use client";

import { useRef, type ComponentProps, type RefObject } from "react";
import { useHlsSource } from "./use-hls";

type HlsVideoProps = Omit<
  ComponentProps<"video">,
  "src" | "ref" | "onError"
> & {
  manifest: string;
  /** The video element, for callers that play, pause or read it. */
  videoRef?: RefObject<HTMLVideoElement | null>;
  /** Called when the stream cannot be played, natively or through hls.js. */
  onFail?: () => void;
};

/** A `<video>` that plays an m3u8 natively or through hls.js; callers draw the poster when `useHlsSupported` is false. */
export function HlsVideo({
  manifest,
  videoRef,
  onFail,
  ...props
}: HlsVideoProps) {
  const own = useRef<HTMLVideoElement | null>(null);
  const ref = videoRef ?? own;
  useHlsSource(ref, manifest, onFail);
  return <video {...props} ref={ref} onError={onFail} />;
}
