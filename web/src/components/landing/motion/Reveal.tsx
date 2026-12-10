"use client";

import {
  useRef,
  type CSSProperties,
  type ElementType,
  type HTMLAttributes,
  type ReactNode,
} from "react";
import { revealDelay, useReveal } from "./useReveal";
import "./motion.css";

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
  /** The section's main media: it follows the header block by 120 ms. */
  media?: boolean;
  /** Place among siblings in a row: each step follows the one before by 80 ms (at most 3). */
  step?: number;
  style?: CSSProperties;
  children?: ReactNode;
}

// The landing's one entrance (§1.5): a fade from 0 and a rise of 24, 20 or
// 16 px (desktop, tablet, phone), once, when the element's top crosses 88% of
// the viewport. Anything on screen at load is painted in place. The element is
// the only markup added (`as` keeps list items, sections and headings what
// they were), and it never hides anything itself: the stylesheet hides it
// only once the page has set its motion mode, so the server HTML, no-script
// visitors and Reduce Motion see everything at rest.
export function Reveal({
  as: Component = "div",
  media = false,
  step = 0,
  style,
  children,
  ...rest
}: RevealProps) {
  const ref = useRef<HTMLElement | null>(null);
  const delay = revealDelay(media, step);
  useReveal(ref, delay);
  const Element = Component as ElementType;
  return (
    <Element
      ref={ref}
      data-reveal=""
      style={
        delay > 0
          ? ({
              ["--ln-delay" as string]: `${delay}ms`,
              ...style,
            } as CSSProperties)
          : style
      }
      {...rest}
    >
      {children}
    </Element>
  );
}
