"use client";

import { useRef, type HTMLAttributes, type ReactNode } from "react";
import { useParallax, type ParallaxOptions } from "./useParallax";
import "./motion.css";

// A layer that drifts a little against the scroll while its section is on
// screen (transform only, text is never put in one). Put it where the layer
// should sit: it moves from there, and at rest it is exactly there.
export function Parallax({
  amplitude,
  origin,
  className,
  children,
  ...rest
}: ParallaxOptions &
  Omit<HTMLAttributes<HTMLDivElement>, "children"> & {
    children?: ReactNode;
  }) {
  const ref = useRef<HTMLDivElement | null>(null);
  useParallax(ref, { amplitude, origin });
  return (
    <div ref={ref} data-parallax="" className={className} {...rest}>
      {children}
    </div>
  );
}
