// The page's scroll maths needs a viewport height that never moves: window.innerHeight grows and
// shrinks as Safari's toolbar collapses mid-scroll, which shifts every scroll-linked value. The
// large viewport (100lvh, 100vh where lvh is unknown) is constant until the width changes.
let probe: HTMLElement | null = null;
let cached = 0;
let cachedFor = -1;

export function stableViewportHeight(): number {
  if (typeof document === "undefined") return 0;
  const width = window.innerWidth;
  if (cached > 0 && cachedFor === width) return cached;
  if (!probe || !probe.isConnected) {
    probe = document.createElement("div");
    probe.setAttribute("aria-hidden", "true");
    probe.style.cssText =
      "position:fixed;top:0;left:0;width:0;height:100vh;height:100lvh;visibility:hidden;pointer-events:none";
    document.body.appendChild(probe);
  }
  cached = Math.max(probe.offsetHeight, window.innerHeight);
  cachedFor = width;
  return cached;
}

let smallProbe: HTMLElement | null = null;

/** The small viewport (100svh: the screen with the toolbar shown), in px, measured beside the large one. */
function smallViewportHeight(): number {
  if (!smallProbe || !smallProbe.isConnected) {
    smallProbe = document.createElement("div");
    smallProbe.setAttribute("aria-hidden", "true");
    smallProbe.style.cssText =
      "position:fixed;top:0;left:0;width:0;height:100vh;height:100svh;visibility:hidden;pointer-events:none";
    document.body.appendChild(smallProbe);
  }
  return Math.min(smallProbe.offsetHeight, stableViewportHeight());
}

/**
 * Every height on the landing that follows the screen (the pinned stages, their tracks, a section's one-screen
 * minimum) is drawn from `--ln-lvh` and `--ln-svh`, set here in px once per width. Safari resizes its viewport units
 * as its toolbar grows and shrinks mid-scroll; frozen, the pinned stages, the tracks and the scroll maths
 * (stableViewportHeight) always agree, so nothing changes height while the page scrolls (owner, 13 Dec 2026: the
 * steps, the 3D scenes and the progress line shook on an iPhone).
 */
export function freezeViewportUnits(root: HTMLElement): () => void {
  let width = -1;
  const apply = () => {
    if (window.innerWidth === width) return;
    width = window.innerWidth;
    root.style.setProperty("--ln-lvh", `${stableViewportHeight() / 100}px`);
    root.style.setProperty("--ln-svh", `${smallViewportHeight() / 100}px`);
  };
  apply();
  window.addEventListener("resize", apply, { passive: true });
  return () => {
    window.removeEventListener("resize", apply);
    root.style.removeProperty("--ln-lvh");
    root.style.removeProperty("--ln-svh");
  };
}
