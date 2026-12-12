// One passive scroll and resize listener drives every scroll-linked layer
// (parallax, the progress hairline fallback). A frame is scheduled at most
// once per scroll burst and the listeners exist only while something is
// subscribed.
type Tick = () => void;

const ticks = new Set<Tick>();
let frame = 0;
let attached = false;

function run() {
  frame = 0;
  for (const tick of ticks) tick();
}

function schedule() {
  if (!frame) frame = requestAnimationFrame(run);
}

export function subscribeScroll(tick: Tick): () => void {
  ticks.add(tick);
  if (!attached) {
    window.addEventListener("scroll", schedule, { passive: true });
    window.addEventListener("resize", schedule, { passive: true });
    attached = true;
  }
  schedule();
  return () => {
    ticks.delete(tick);
    if (ticks.size === 0 && attached) {
      window.removeEventListener("scroll", schedule);
      window.removeEventListener("resize", schedule);
      if (frame) cancelAnimationFrame(frame);
      frame = 0;
      attached = false;
    }
  };
}

/** Ask for one frame of every subscriber, for a reader that joined after the scroll that put its element on screen. */
export function requestScrollFrame() {
  if (attached) schedule();
}

export function scrollSubscribers(): number {
  return ticks.size;
}
