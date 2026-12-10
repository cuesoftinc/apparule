"use client";

import {
  useLayoutEffect,
  useRef,
  useState,
  type CSSProperties,
  type ElementType,
  type HTMLAttributes,
  type ReactNode,
} from "react";
import { SplitWords } from "./SplitWords";
import { holdsControl } from "./controls";
import { useExit } from "./useExit";
import { useReveal } from "./useReveal";
import { useTilt } from "./useTilt";
import { useWiggle } from "./useWiggle";
import "./motion.css";

export type RevealFrom =
  | "rise"
  | "fade"
  | "scale"
  | "left"
  | "right"
  | "fan"
  | "image"
  | "group"
  | "ground";

type Tag =
  | "div"
  | "section"
  | "li"
  | "ul"
  | "ol"
  | "article"
  | "p"
  | "h1"
  | "h2"
  | "h3"
  | "nav"
  | "span"
  | "header"
  | "figure";

export interface RevealProps extends Omit<
  HTMLAttributes<HTMLElement>,
  "children" | "style"
> {
  as?: Tag;
  /** How it arrives: rise (default), fade, scale, left, right, fan, image (zooming picture), group (children only), ground (a section's own ground). */
  from?: RevealFrom;
  /** "view" runs when it scrolls in; "load" plays at first paint, in pure CSS, with or without script. */
  on?: "view" | "load";
  /** Fixed slot in the stagger (load: the delay step; view: instead of the arrival order). */
  index?: number;
  /** A section's main media: it follows the header block by one slot. */
  media?: boolean;
  /** Place among siblings in a row: each step follows the one before by one slot. */
  step?: number;
  /** Children arrive one after another after the element itself. */
  stagger?: boolean;
  /** Pointer tilt, lift, shadow and highlight (fine pointers only). */
  tilt?: boolean;
  /** Gentle shake on hover or tap (defaults to on with `tilt`). */
  wiggle?: boolean;
  /** Slides out through the top and back in (defaults to on with `tilt` and `fan`). */
  exit?: boolean;
  /** `false` keeps the arrival of a reveal that holds a control (a phone's Play control); by default a reveal holding one fades plainly. */
  plain?: boolean;
  /** Corner radius in px of the tilt highlight and shadow. */
  radius?: number;
  /** The single child fills this element (cards in a grid keep their height). */
  fill?: boolean;
  /** Split a text child into masked words that slide up. */
  words?: boolean;
  style?: CSSProperties;
  children?: ReactNode;
}

// A reveal holding a control (read from the DOM on mount) fades in plainly and never tilts, shakes or slides out.
// The landing's reveal wrapper. It adds nothing to the markup but its own
// element (`as` keeps list items, sections and headings what they were) and
// never hides anything itself: the stylesheet hides it only once the page
// has set its motion mode on mount, so the server HTML is fully visible.
export function Reveal({
  as: Component = "div",
  from = "rise",
  on = "view",
  index: slot,
  media = false,
  step = 0,
  stagger = false,
  tilt = false,
  wiggle,
  exit,
  plain: forcePlain,
  radius = 16,
  fill = false,
  words = false,
  className,
  style,
  children,
  ...rest
}: RevealProps) {
  const ref = useRef<HTMLElement | null>(null);
  const index =
    slot ?? (media || step > 0 ? (media ? 1 : 0) + step : undefined);
  const [holdsControls, setHoldsControls] = useState(false);
  useLayoutEffect(() => {
    setHoldsControls(holdsControl(ref.current));
  }, []);
  const plain = (forcePlain ?? holdsControls) && from !== "ground";
  const arrival: RevealFrom = plain ? "fade" : from;
  const tilts = tilt && !plain;
  const shakes = !plain && (wiggle ?? tilt);
  const leaves = !plain && (exit ?? (tilt || from === "fan"));
  useReveal(ref, { on, index, ranked: from !== "ground" });
  useTilt(ref, { enabled: tilts });
  useWiggle(ref, { enabled: shakes });
  useExit(ref, { enabled: leaves });
  const Element = Component as ElementType;
  const merged: CSSProperties = {
    ...(index !== undefined ? { ["--ln-i" as string]: index } : null),
    ...(tilts ? { ["--ln-r" as string]: `${radius}px` } : null),
    ...style,
  };
  return (
    <Element
      ref={ref}
      data-reveal={on}
      data-from={arrival}
      data-plain={plain || undefined}
      data-stagger={(stagger && !plain) || undefined}
      data-tilt={tilts || undefined}
      data-leave={leaves || undefined}
      data-alt={(tilts && on === "view" && arrival === "rise") || undefined}
      data-fill={fill || undefined}
      data-words={words || undefined}
      className={className}
      style={Object.keys(merged).length ? merged : undefined}
      {...rest}
    >
      {words && typeof children === "string" ? (
        <SplitWords text={children} />
      ) : (
        children
      )}
    </Element>
  );
}
