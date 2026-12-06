"use client";

import {
  useRef,
  type AnchorHTMLAttributes,
  type ElementType,
  type ReactNode,
} from "react";
import { useMagnetic } from "./useMagnetic";
import "./motion.css";

// Buttons and store badges that lean toward a mouse pointer. `as` keeps the
// element what it was (a link or a picture span).
export function Magnetic({
  as: Component = "a",
  children,
  ...rest
}: AnchorHTMLAttributes<HTMLElement> & {
  as?: "a" | "span";
  children?: ReactNode;
}) {
  const ref = useRef<HTMLElement | null>(null);
  useMagnetic(ref);
  const Element = Component as ElementType;
  return (
    <Element ref={ref} data-magnetic="" {...rest}>
      {children}
    </Element>
  );
}
