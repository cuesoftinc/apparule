import type { CSSProperties } from "react";
import clsx from "clsx";
import { Parallax } from "./motion/Parallax";
import { Reveal } from "./motion/Reveal";

// The tailoring objects that float on a bare section: photoreal product
// renders on transparent backgrounds (public/landing/objects). Each flies in
// from its own side with a turn as the scroll brings it up, drifts at its own
// depth while the section is on screen, and flies out again; scrolling back
// plays it in reverse. A resting float is the only idle motion, and none of it
// runs under Reduce Motion. Objects sit on the bare ground beside the copy and
// never take a pointer.
export type ObjectKind =
  "scissors" | "spool" | "tape" | "bust" | "needle" | "swatch";

const ASSETS: Record<ObjectKind, { width: number; height: number }> = {
  scissors: { width: 936, height: 536 },
  spool: { width: 611, height: 810 },
  tape: { width: 751, height: 606 },
  bust: { width: 243, height: 954 },
  needle: { width: 811, height: 851 },
  swatch: { width: 945, height: 659 },
};

export interface Placement {
  kind: ObjectKind;
  /** Position of its top left corner in the section: CSS lengths. */
  left?: string;
  right?: string;
  top?: string;
  bottom?: string;
  /** Width as a CSS length; the height follows the picture. */
  width: string;
  /** Where it flies in from, in px of travel, and the turn it unwinds. */
  from?: { x?: number; y?: number; turn?: number };
  /** How far it drifts against the scroll, in px: larger is nearer. */
  depth?: number;
  /** Resting angle in degrees. */
  angle?: number;
  /** Depth of field: a nearer object is out of focus. */
  blur?: number;
  /** Shown from tablet width only. */
  tablet?: boolean;
  /** Shown from desktop width only. */
  desktop?: boolean;
  /** The idle float's pace: 0 slow, 1 medium, 2 slower still. */
  pace?: 0 | 1 | 2;
}

// The layer fades out over the 9 svh at the top and bottom of its section, so an
// object drifting across a seam dissolves instead of being cut off by the edge.
const FADE_BOTH =
  "linear-gradient(to bottom, transparent, #000 9svh, #000 calc(100% - 9svh), transparent)";
const FADE_BOTTOM =
  "linear-gradient(to bottom, #000 calc(100% - 9svh), transparent)";

export function Objects({
  items,
  topFade = true,
}: {
  items: readonly Placement[];
  /** `false` on the first section, whose top edge is the top of the page. */
  topFade?: boolean;
}) {
  const maskStyle = {
    maskImage: topFade ? FADE_BOTH : FADE_BOTTOM,
    WebkitMaskImage: topFade ? FADE_BOTH : FADE_BOTTOM,
  } satisfies CSSProperties;
  return (
    <div
      data-objects=""
      aria-hidden="true"
      className="pointer-events-none absolute inset-0 z-0"
      style={maskStyle}
    >
      {items.map((item, index) => {
        const { width, height } = ASSETS[item.kind];
        const from = item.from ?? {};
        const style = {
          left: item.left,
          right: item.right,
          top: item.top,
          bottom: item.bottom,
          width: item.width,
          "--ln-fx": `${from.x ?? 0}px`,
          "--ln-fy": `${from.y ?? 120}px`,
          "--ln-fs": 0.55,
          "--ln-fr": `${from.turn ?? 40}deg`,
        } as CSSProperties;
        return (
          <Reveal
            key={`${item.kind}-${index}`}
            from="scale"
            plain={false}
            data-object={item.kind}
            style={style}
            className={clsx(
              "absolute",
              item.tablet && "hidden min-[744px]:block",
              item.desktop && "hidden min-[1180px]:block",
            )}
          >
            <Parallax amplitude={item.depth ?? 60}>
              <div
                className="ln-float"
                data-pace={item.pace ?? 0}
                style={{ rotate: `${item.angle ?? 0}deg` }}
              >
                {/* eslint-disable-next-line @next/next/no-img-element -- a small static cut-out */}
                <img
                  src={`/landing/objects/${item.kind}.webp`}
                  width={width}
                  height={height}
                  alt=""
                  loading="lazy"
                  decoding="async"
                  draggable={false}
                  className="block h-auto w-full"
                  style={{
                    filter: `drop-shadow(0 1.4vw 1.6vw rgb(20 14 50 / 0.3))${item.blur ? ` blur(${item.blur}px)` : ""}`,
                  }}
                />
              </div>
            </Parallax>
          </Reveal>
        );
      })}
    </div>
  );
}
