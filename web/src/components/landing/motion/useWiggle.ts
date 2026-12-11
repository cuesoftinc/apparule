import { useEffect, type RefObject } from "react";
import { wiggle } from "./wiggle";

// Hover (mouse or pen) and tap (any pointer) shake the element.
export function useWiggle(
  ref: RefObject<HTMLElement | null>,
  { enabled = true }: { enabled?: boolean } = {},
) {
  useEffect(() => {
    const el = ref.current;
    if (!el || !enabled) return;
    const onEnter = (e: PointerEvent) => {
      if (e.pointerType !== "touch") wiggle(el);
    };
    const onDown = () => {
      wiggle(el);
    };
    el.addEventListener("pointerenter", onEnter);
    el.addEventListener("pointerdown", onDown, { passive: true });
    return () => {
      el.removeEventListener("pointerenter", onEnter);
      el.removeEventListener("pointerdown", onDown);
    };
  }, [ref, enabled]);
}
