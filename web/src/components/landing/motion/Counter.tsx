"use client";

import { useRef, type HTMLAttributes } from "react";
import { useCounter } from "./useCounter";
import "./motion.css";

// A figure that counts up to its own text when it scrolls in. The markup is
// the final text, so without script, before hydration and under Reduce
// Motion it simply reads as it always did.
export function Counter({
  text,
  as: Component = "span",
  className,
  ...rest
}: { text: string; as?: "span" | "p" } & Omit<
  HTMLAttributes<HTMLElement>,
  "children"
>) {
  const ref = useRef<HTMLElement | null>(null);
  useCounter(ref, text);
  const Element = Component as React.ElementType;
  return (
    <Element ref={ref} data-counter="" className={className} {...rest}>
      {text}
    </Element>
  );
}
