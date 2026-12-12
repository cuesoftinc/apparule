// The nearest ancestor that scrolls on its own (a pane, a dialog), or null
// when the page itself scrolls; an IntersectionObserver prefetch margin only
// reaches past the edge of the box it is rooted in.
export function scrollParent(el: HTMLElement): HTMLElement | null {
  for (let node = el.parentElement; node; node = node.parentElement) {
    const { overflowY } = window.getComputedStyle(node);
    if (overflowY === "auto" || overflowY === "scroll") return node;
  }
  return null;
}

/** The next page is asked for this far before the end: one screen. */
export const PREFETCH_MARGIN = "100%";

/** Observer options for a sentinel at the end of a list. */
export function prefetchOptions(el: HTMLElement): IntersectionObserverInit {
  return {
    root: scrollParent(el),
    rootMargin: `0px 0px ${PREFETCH_MARGIN} 0px`,
  };
}
