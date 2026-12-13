// One passive scroll and resize listener drives every scroll-linked layer
// (parallax, the progress hairline fallback). A frame is scheduled at most
// once per scroll burst and the listeners exist only while something is
// subscribed.
type Tick = () => void;

const ticks = new Set<Tick>();
let frame = 0;
let attached = false;

// Every scroll-linked layer reads the page as if it were scrolled to `smooth`, which eases toward the real scroll
// in about a quarter of a second: a jump of the scroll (a flick, a skipped frame, iOS placing a pinned stage on its
// own thread a frame ahead of the script) becomes a glide instead of a jump or a shake.
const FOLLOW_S = 0.085;
let smooth = Number.NaN;
let last = 0;

function follow(now: number) {
  const y = window.scrollY;
  const vh = window.innerHeight || 1;
  const dt = last ? Math.min(0.1, (now - last) / 1000) : 0;
  last = now;
  // a first frame, or a jump of more than two screens (a link to a section), lands at once
  if (!Number.isFinite(smooth) || Math.abs(y - smooth) > 2 * vh) smooth = y;
  else smooth += (y - smooth) * (1 - Math.exp(-dt / FOLLOW_S));
  if (Math.abs(y - smooth) < 0.25) smooth = y;
}

/** How far the eased scroll trails the real one, in px: add it to a box's viewport top to read where it is drawn. */
export function scrollLag(): number {
  return Number.isFinite(smooth) ? window.scrollY - smooth : 0;
}

function run(now: number) {
  frame = 0;
  follow(now);
  for (const tick of ticks) tick();
  // the layers keep easing after the scroll stops, until they reach it
  if (ticks.size && scrollLag() !== 0) schedule();
  else last = 0;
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
