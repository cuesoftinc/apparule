"use client";

import { useRef, type CSSProperties } from "react";
import { PhoneScreen } from "../PhoneScreen";
import type { PhoneScreen as PhoneScreenName } from "../landing-pictures";
import { LiveContext } from "./live-parts";
import { LiveScreen } from "./live-screens";
import { useLiveLoop } from "./useLiveLoop";
import { useTilt } from "./useTilt";
import { useWiggle } from "./useWiggle";
import "./motion.css";
import "./live.css";

export const PHONE_TILT_DEG = 9;

interface LivePhoneProps {
  /** Which screen of the app the phone shows. */
  screen: PhoneScreenName;
  alt: string;
  sizes: string;
  className?: string;
  /** Position among the phones of a row (offsets the float). */
  index?: number;
}

// A phone of the app that plays a short story over its screen picture. The
// picture is the phone component's own, so a changed picture changes it
// here too; the story is a layer on top, keyed by the screen's name, and
// absent until the page has switched its motion on.
export function LivePhone({
  screen,
  alt,
  sizes,
  className,
  index = 0,
}: LivePhoneProps) {
  const ref = useRef<HTMLDivElement | null>(null);
  useLiveLoop(ref);
  useTilt(ref, { max: PHONE_TILT_DEG });
  useWiggle(ref);
  return (
    <div
      ref={ref}
      className="ln-live"
      data-screen={screen}
      style={{ "--lp-i": index } as CSSProperties}
    >
      <PhoneScreen
        screen={screen}
        alt={alt}
        sizes={sizes}
        className={className}
      />
      <LiveContext.Provider value={{ screen, sizes }}>
        <div className="ln-live__fx" aria-hidden="true">
          <LiveScreen screen={screen} />
        </div>
      </LiveContext.Provider>
    </div>
  );
}
