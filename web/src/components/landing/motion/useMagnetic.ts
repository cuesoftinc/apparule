import { useEffect, type RefObject } from "react";
import { canPointerMotion } from "./env";

// Magnetic hover: while a mouse is over the element it leans toward the
// pointer (a fraction of the distance from its centre, capped), then springs
// back. Only `transform` is written; the stylesheet owns the easing.
export function useMagnetic(
  ref: RefObject<HTMLElement | null>,
  { pull = 0.28, max = 9 }: { pull?: number; max?: number } = {},
) {
  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    let frame = 0;
    let x = 0;
    let y = 0;

    const apply = () => {
      frame = 0;
      const box = el.getBoundingClientRect();
      const dx = Math.max(
        -max,
        Math.min(max, (x - (box.left + box.width / 2)) * pull),
      );
      const dy = Math.max(
        -max,
        Math.min(max, (y - (box.top + box.height / 2)) * pull),
      );
      el.style.transform = `translate3d(${dx.toFixed(1)}px, ${dy.toFixed(1)}px, 0)`;
    };
    const reset = () => {
      if (frame) cancelAnimationFrame(frame);
      frame = 0;
      delete el.dataset.pulled;
      el.style.removeProperty("transform");
    };
    const onMove = (e: PointerEvent) => {
      if (e.pointerType === "touch" || !canPointerMotion()) return;
      el.dataset.pulled = "true";
      x = e.clientX;
      y = e.clientY;
      if (!frame) frame = requestAnimationFrame(apply);
    };

    el.addEventListener("pointermove", onMove, { passive: true });
    el.addEventListener("pointerleave", reset);
    el.addEventListener("pointercancel", reset);
    return () => {
      el.removeEventListener("pointermove", onMove);
      el.removeEventListener("pointerleave", reset);
      el.removeEventListener("pointercancel", reset);
      reset();
    };
  }, [ref, pull, max]);
}
