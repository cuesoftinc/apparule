"use client";

import { useEffect, useRef, useState, type CSSProperties } from "react";
import clsx from "clsx";
import { Parallax } from "./motion/Parallax";
import { Reveal } from "./motion/Reveal";
import { OBJECT_FILES, type ObjectKind } from "./object-files";
import { objectSrcSet } from "./small-variants";
import { landingAsset } from "@/lib/public-asset";

// The clay tailoring objects that float on a bare section, each section with
// its own (public/landing/objects): sculpted renders on transparent backgrounds,
// served crisp with no blur. Each flies in
// from its own side with a turn as the scroll brings it up, drifts at its own
// depth while the section is on screen, and flies out again; scrolling back
// plays it in reverse. A resting float is the only idle motion, and none of it
// runs under Reduce Motion. Objects sit on the bare ground beside the copy and
// never take a pointer.
/** Where an object sits in its section: CSS lengths. */
export interface Position {
  left?: string;
  right?: string;
  top?: string;
  bottom?: string;
  /** The height follows the picture. */
  width?: string;
}

export interface Placement extends Position {
  kind: ObjectKind;
  width: string;
  /** Its place under 744 and from 744 under 1264, where the desktop place would sit on the copy. */
  onPhone?: Position;
  onTablet?: Position;
  /** Where it flies in from, in px of travel, and the turn it unwinds. */
  from?: { x?: number; y?: number; turn?: number };
  /** How far it drifts against the scroll, in px: larger is nearer. */
  depth?: number;
  /** Resting angle in degrees. */
  angle?: number;
  /** Shown from tablet width only. */
  tablet?: boolean;
  /** Shown from 1264 only. */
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

// A picture is fetched once its section is within half a screen of the window,
// so the objects of sections further down cost nothing at first load.
function ObjectPicture({
  kind,
  width,
  height,
  sizes,
}: {
  kind: ObjectKind;
  width: number;
  height: number;
  /** How wide the picture is laid out, as its CSS width. */
  sizes: string;
}) {
  const ref = useRef<HTMLImageElement>(null);
  const [near, setNear] = useState(false);
  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    if (typeof IntersectionObserver !== "function") {
      queueMicrotask(() => setNear(true));
      return;
    }
    const seen = new IntersectionObserver(
      ([entry]) => {
        if (!entry.isIntersecting) return;
        setNear(true);
        seen.disconnect();
      },
      { rootMargin: "50% 0px 50% 0px" },
    );
    seen.observe(el);
    return () => seen.disconnect();
  }, []);
  return (
    // eslint-disable-next-line @next/next/no-img-element -- a small static cut-out
    <img
      ref={ref}
      src={near ? landingAsset(`/landing/objects/${kind}.webp`) : undefined}
      srcSet={near ? objectSrcSet(kind) : undefined}
      sizes={sizes}
      width={width}
      height={height}
      alt=""
      decoding="async"
      draggable={false}
      className="block h-auto w-full"
      style={{ filter: "drop-shadow(0 1.2vw 1.4vw rgb(20 14 50 / 0.26))" }}
    />
  );
}

/** The `sizes` of an object: its CSS width on a phone, a tablet and from 1264, as motion.css picks them. */
function objectSizes(item: Placement): string {
  const tablet = item.onTablet?.width ?? item.width;
  const phone = item.onPhone ? (item.onPhone.width ?? item.width) : tablet;
  return `(max-width: 743px) ${phone}, (max-width: 1263px) ${tablet}, ${item.width}`;
}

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
      className="pointer-events-none absolute inset-0 overflow-hidden"
      style={maskStyle}
    >
      {items.map((item, index) => {
        const [width, height] = OBJECT_FILES[item.kind];
        const from = item.from ?? {};
        // an object stays inside its section whatever it drifts or flies: the room it needs from the top or bottom edge is its drift plus its flight in
        const depth = item.depth ?? 60;
        const flightY = from.y ?? 120;
        const room = (edge?: string, flight = 0) =>
          edge === undefined
            ? undefined
            : `calc(${edge} + ${depth + Math.max(flight, 0) + 36}px)`;
        // the three places an object can have are custom properties; motion.css picks the one for the screen
        const places = (position: Position, prefix: string) => {
          // a place of its own names every edge it uses; the others are auto, never the desktop's
          const own = prefix !== "";
          return {
            [`--ln-${prefix}l`]: position.left ?? (own ? "auto" : undefined),
            [`--ln-${prefix}r`]: position.right ?? (own ? "auto" : undefined),
            [`--ln-${prefix}t`]:
              room(position.top, -flightY) ?? (own ? "auto" : undefined),
            [`--ln-${prefix}b`]:
              room(position.bottom, flightY) ?? (own ? "auto" : undefined),
            [`--ln-${prefix}w`]:
              position.width ?? (own ? item.width : undefined),
          };
        };
        const style = {
          ...places(item, ""),
          ...(item.onTablet ? places(item.onTablet, "t") : {}),
          ...(item.onPhone ? places(item.onPhone, "p") : {}),
          "--ln-fx": `${from.x ?? 0}px`,
          "--ln-fy": `${flightY}px`,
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
              item.desktop && "hidden min-[1264px]:block",
            )}
          >
            <Parallax amplitude={item.depth ?? 60}>
              <div
                className="ln-float"
                data-pace={item.pace ?? 0}
                style={{ rotate: `${item.angle ?? 0}deg` }}
              >
                <ObjectPicture
                  kind={item.kind}
                  width={width}
                  height={height}
                  sizes={objectSizes(item)}
                />
              </div>
            </Parallax>
          </Reveal>
        );
      })}
    </div>
  );
}
