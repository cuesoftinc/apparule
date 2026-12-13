// The one IntersectionObserver every reveal, section ground, counter and
// parallax layer shares. It is created with the first element and
// disconnected when the last one is released.
export interface SeenEntry {
  target: Element;
  isIntersecting: boolean;
  /** Position among the ranked elements that arrived in the same callback (reading order). */
  rank: number;
  /** How many ranked elements arrived in that callback. */
  batch: number;
}

export interface SeenOptions {
  /** Counts toward the stagger rank (sections and layers do not). */
  ranked?: boolean;
  /** Release after the first sighting. */
  once?: boolean;
}

interface Watch {
  handler: (entry: SeenEntry) => void;
  ranked: boolean;
  once: boolean;
}

// No inset: an element at the very end of the page can never scroll higher
// than the bottom edge, so any inset would leave it hidden for good.
const ROOT_MARGIN = "0px";

let observer: IntersectionObserver | null = null;
const watches = new Map<Element, Set<Watch>>();

function deliver(entries: IntersectionObserverEntry[]) {
  const ranked = entries
    .filter(
      (e) =>
        e.isIntersecting &&
        [...(watches.get(e.target) ?? [])].some((w) => w.ranked),
    )
    .sort(
      (a, b) =>
        Math.round(a.boundingClientRect.top / 24) -
          Math.round(b.boundingClientRect.top / 24) ||
        a.boundingClientRect.left - b.boundingClientRect.left,
    );
  for (const entry of entries) {
    const rank = Math.max(ranked.indexOf(entry), 0);
    for (const w of [...(watches.get(entry.target) ?? [])]) {
      // the first callback reports every target, seen or not
      if (w.once && !entry.isIntersecting) continue;
      w.handler({
        target: entry.target,
        isIntersecting: entry.isIntersecting,
        rank,
        batch: ranked.length,
      });
      if (w.once && entry.isIntersecting) release(entry.target, w);
    }
  }
}

// Fail safe: a sighting the observer never reported (a jump, an anchor link,
// a touch scroll the engine reports late) is made up when a scroll ends or the
// page returns: every watched element on screen is delivered as seen.
const SWEEP_EVENTS = ["scrollend", "hashchange", "pageshow", "resize"] as const;
let sweepTimer: ReturnType<typeof setTimeout> | undefined;
let sweepAttached = false;

function sweep() {
  const seen: IntersectionObserverEntry[] = [];
  for (const el of watches.keys()) {
    const box = el.getBoundingClientRect();
    if (box.bottom > 0 && box.top < window.innerHeight)
      seen.push({
        target: el,
        isIntersecting: true,
        boundingClientRect: box,
      } as IntersectionObserverEntry);
  }
  if (seen.length) deliver(seen);
}

function sweepSoon() {
  clearTimeout(sweepTimer);
  sweepTimer = setTimeout(sweep, 120);
}

function attachSweep() {
  if (sweepAttached) return;
  sweepAttached = true;
  for (const type of SWEEP_EVENTS) window.addEventListener(type, sweepSoon);
  window.addEventListener("scroll", sweepSoon, { passive: true });
  sweepSoon();
}

function detachSweep() {
  sweepAttached = false;
  clearTimeout(sweepTimer);
  for (const type of SWEEP_EVENTS) window.removeEventListener(type, sweepSoon);
  window.removeEventListener("scroll", sweepSoon);
}

export function watch(
  el: Element,
  handler: Watch["handler"],
  { ranked = true, once = true }: SeenOptions = {},
): () => void {
  if (typeof IntersectionObserver !== "function") return () => {};
  observer ??= new IntersectionObserver(deliver, {
    rootMargin: ROOT_MARGIN,
    threshold: 0,
  });
  const entry: Watch = { handler, ranked, once };
  let set = watches.get(el);
  if (!set) {
    set = new Set();
    watches.set(el, set);
    observer.observe(el);
  }
  set.add(entry);
  attachSweep();
  return () => release(el, entry);
}

function release(el: Element, entry: Watch) {
  const set = watches.get(el);
  if (!set?.delete(entry)) return;
  if (set.size === 0) {
    watches.delete(el);
    observer?.unobserve(el);
  }
  if (watches.size === 0) {
    observer?.disconnect();
    observer = null;
    detachSweep();
  }
}

/** Elements still watched (read by the tests). */
export function watchedCount(): number {
  return watches.size;
}
