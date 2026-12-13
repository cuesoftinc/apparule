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
