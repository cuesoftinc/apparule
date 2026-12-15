/** How long after the page's own load the first screen counts as settled: it has long been painted by then. */
export const SETTLED_MS = 2500;

/**
 * Calls `run` once the page has settled: SETTLED_MS after its load event. Work that is not needed for the first
 * screen (a film, the pictures far down the page) waits for this, so it is not queued ahead of the first screen's
 * largest contentful paint. Returns the cancel.
 */
export function whenSettled(run: () => void): () => void {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const start = () => {
    timer = setTimeout(run, SETTLED_MS);
  };
  if (document.readyState === "complete") start();
  else window.addEventListener("load", start, { once: true });
  return () => {
    window.removeEventListener("load", start);
    clearTimeout(timer);
  };
}
