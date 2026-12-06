"use client";

import {
  useRef,
  type CSSProperties,
  type ElementType,
  type HTMLAttributes,
  type ReactNode,
} from "react";
import { SplitWords } from "./SplitWords";
import { useReveal } from "./useReveal";
import { useTilt } from "./useTilt";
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
  | "span";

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
  /** Children arrive one after another after the element itself. */
  stagger?: boolean;
  /** Pointer tilt, lift, shadow and highlight (fine pointers only). */
  tilt?: boolean;
  /** Corner radius in px of the tilt highlight and shadow. */
  radius?: number;
  /** The single child fills this element (cards in a grid keep their height). */
  fill?: boolean;
  /** Split a text child into masked words that slide up. */
  words?: boolean;
  style?: CSSProperties;
  children?: ReactNode;
}

// The landing's reveal wrapper. It adds nothing to the markup but its own
// element (`as` keeps list items, sections and headings what they were) and
// never hides anything itself: the stylesheet hides it only once the page
// has set its motion mode on mount, so the server HTML is fully visible.
export function Reveal({
  as: Component = "div",
  from = "rise",
  on = "view",
  index,
  stagger = false,
  tilt = false,
  radius = 16,
  fill = false,
  words = false,
  className,
  style,
  children,
  ...rest
}: RevealProps) {
  const ref = useRef<HTMLElement | null>(null);
  useReveal(ref, { on, index, ranked: from !== "ground" });
  useTilt(ref, { enabled: tilt });
  const Element = Component as ElementType;
  const merged: CSSProperties = {
    ...(index !== undefined ? { ["--ln-i" as string]: index } : null),
    ...(tilt ? { ["--ln-r" as string]: `${radius}px` } : null),
    ...style,
  };
  return (
    <Element
      ref={ref}
      data-reveal={on}
      data-from={from}
      data-stagger={stagger || undefined}
      data-tilt={tilt || undefined}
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
