import { useEffect, type RefObject } from "react";
import { motionMode } from "./env";

// Cards slide out as they leave through the top of the screen and slide back
// in when they return. One shared observer whose top edge sits under the nav:
// an element is "out" once all of it is above that line.
const TOP_INSET = "-12% 0px 0px 0px";

let observer: IntersectionObserver | null = null;
const targets = new Set<Element>();

function deliver(entries: IntersectionObserverEntry[]) {
  for (const entry of entries) {
    const el = entry.target as HTMLElement;
    const above =
      !entry.isIntersecting &&
      entry.boundingClientRect.bottom <= (entry.rootBounds?.top ?? 0);
    if (above) el.dataset.exit = "out";
    else delete el.dataset.exit;
  }
}

export function useExit(
  ref: RefObject<HTMLElement | null>,
  { enabled = true }: { enabled?: boolean } = {},
) {
  useEffect(() => {
    const el = ref.current;
    if (
      !el ||
      !enabled ||
      motionMode() !== "on" ||
      typeof IntersectionObserver !== "function"
    )
      return;
    observer ??= new IntersectionObserver(deliver, {
      rootMargin: TOP_INSET,
      threshold: 0,
    });
    targets.add(el);
    observer.observe(el);
    return () => {
      observer?.unobserve(el);
      targets.delete(el);
      delete el.dataset.exit;
      if (targets.size === 0) {
        observer?.disconnect();
        observer = null;
      }
    };
  }, [ref, enabled]);
}

/** Elements watched for leaving (read by the tests). */
export function exitCount(): number {
  return targets.size;
}
