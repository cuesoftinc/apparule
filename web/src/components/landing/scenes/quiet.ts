// The scenes' engine builds on the main thread (parsing two 86k-vertex bodies, binding their skeletons,
// filtering textures, building the scenes: hundreds of ms in all). A page that is being scrolled must never
// wait for that work: on iOS the compositor keeps scrolling while the main thread is held, so everything the
// scroll drives in script freezes and then jumps. Each step of the build waits here until the page has not
// scrolled or been touched for a moment; until then the scene's poster stays up.
export const QUIET_MS = 220;
const POLL_MS = 80;

let last = 0;
let touching = false;
let attached = false;

function note() {
  last = performance.now();
}

function attach() {
  if (attached || typeof window === "undefined") return;
  attached = true;
  window.addEventListener("scroll", note, { passive: true });
  window.addEventListener(
    "touchstart",
    () => {
      touching = true;
      note();
    },
    { passive: true },
  );
  const lift = () => {
    touching = false;
    note();
  };
  window.addEventListener("touchend", lift, { passive: true });
  window.addEventListener("touchcancel", lift, { passive: true });
}

/** True when nothing has scrolled or touched the page for `QUIET_MS`. */
export function pageIsQuiet(): boolean {
  attach();
  return !touching && performance.now() - last >= QUIET_MS;
}

/** Resolves once the page is quiet (at once on a page that has not been touched), or when `signal` aborts. */
export function whenScrollQuiet(signal?: AbortSignal): Promise<void> {
  attach();
  return new Promise((resolve) => {
    const check = () => {
      if (signal?.aborted || pageIsQuiet()) resolve();
      else setTimeout(check, POLL_MS);
    };
    // a macrotask first: the step before this one has finished and the page has painted
    setTimeout(check, 0);
  });
}
