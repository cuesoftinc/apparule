// The one IntersectionObserver every reveal shares (§1.5): an element is
// seen once its top crosses 88% of the viewport height. It is created with
// the first element and disconnected when the last one is released. The last
// stretch of the page can never scroll up to that line, so once the page is
// scrolled to its end every element still waiting is seen.
export const REVEAL_ROOT_MARGIN = "0px 0px -12% 0px";
const END_SLACK_PX = 2;

let observer: IntersectionObserver | null = null;
const watches = new Map<Element, () => void>();
let frame = 0;

function release(el: Element) {
  if (!watches.delete(el)) return;
  observer?.unobserve(el);
  if (watches.size === 0) {
    observer?.disconnect();
    observer = null;
    window.removeEventListener("scroll", onScroll);
    cancelAnimationFrame(frame);
    frame = 0;
  }
}

function see(el: Element) {
  const handler = watches.get(el);
  release(el);
  handler?.();
}

function atEnd(): boolean {
  const root = document.documentElement;
  return (
    window.scrollY + window.innerHeight >= root.scrollHeight - END_SLACK_PX
  );
}

function flushAtEnd() {
  frame = 0;
  if (!atEnd()) return;
  for (const el of [...watches.keys()]) see(el);
}

function onScroll() {
  if (frame === 0) frame = requestAnimationFrame(flushAtEnd);
}

/** Calls `onSeen` once, the first time [el] reaches the reveal line; returns the disposer. */
export function watchOnce(el: Element, onSeen: () => void): () => void {
  if (typeof IntersectionObserver !== "function") return () => {};
  if (!observer) {
    observer = new IntersectionObserver(
      (entries) => {
        for (const entry of entries)
          if (entry.isIntersecting) see(entry.target);
      },
      { rootMargin: REVEAL_ROOT_MARGIN, threshold: 0 },
    );
    window.addEventListener("scroll", onScroll, { passive: true });
  }
  watches.set(el, onSeen);
  observer.observe(el);
  return () => release(el);
}

/** Elements still waiting (read by the tests). */
export function watchedCount(): number {
  return watches.size;
}
