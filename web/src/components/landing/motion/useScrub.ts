import { useLayoutEffect, type RefObject } from "react";
import { motionMode } from "./env";
import { stableViewportHeight } from "./viewport";
import { requestScrollFrame, scrollLag, subscribeScroll } from "./scroll-loop";

// A scrubbed element is driven by where it sits on the screen, never by time:
// `--ln-in` rises 0 to 1 as it enters from the bottom, it holds, and `--ln-out`
// falls 1 to 0 as it leaves through the top. Both are eased by one curve
// (power2 in and out), so scrolling back up plays it in reverse. The element
// keeps `data-state="scrub"`; the stylesheet turns the two numbers into
// opacity, translate, scale and rotate.
const ENTER_FROM = 0.98;
const ENTER_SPAN = 0.34;
const LEAVE_AT = 0.04;
const LEAVE_SPAN = 0.28;
/** Children of a group arrive one after another: each starts this much later and runs faster. */
const CHILD_LAG = 0.16;
const CHILD_RATE = 1.8;

function clamp(value: number): number {
  return Math.min(1, Math.max(0, value));
}

/** The one easing language of the landing: power2.inOut. */
export function ease(t: number): number {
  const x = clamp(t);
  return x < 0.5 ? 2 * x * x : 1 - 2 * (1 - x) * (1 - x);
}

/** A pinned element keeps its place on screen while the page scrolls, so its position says nothing about the scroll. */
export function pinned(el: HTMLElement): boolean {
  for (let node: HTMLElement | null = el; node; node = node.parentElement) {
    const position = getComputedStyle(node).position;
    if (position === "sticky" || position === "fixed") return true;
  }
  return false;
}

// Every scrubbed element reads its box first and all of them write after, in
// one frame, so a scroll step costs one layout and never one per element.
type Reader = () => () => void;
const readers = new Set<Reader>();
let stopLoop: (() => void) | null = null;
let queued = false;
const pending = new Set<Reader>();

function flush() {
  const writers = [...readers].map((read) => read());
  for (const write of writers) write();
}

function join(read: Reader): () => void {
  readers.add(read);
  if (stopLoop) requestScrollFrame();
  else stopLoop = subscribeScroll(flush);
  return () => {
    readers.delete(read);
    if (readers.size === 0) {
      stopLoop?.();
      stopLoop = null;
    }
  };
}

// Fail safe: every mounted element is read again when a scroll ends, on a jump
// to an anchor, on a return to the page and on a resize, so an element whose
// own sighting came late or never still shows the value its place asks for.
const mounted = new Set<Reader>();
const SWEEP_EVENTS = ["scrollend", "hashchange", "pageshow", "resize"] as const;
let sweepTimer: ReturnType<typeof setTimeout> | undefined;
let sweepAttached = false;

function sweep() {
  const writers = [...mounted].map((read) => read());
  for (const write of writers) write();
}

function sweepSoon() {
  clearTimeout(sweepTimer);
  sweepTimer = setTimeout(sweep, 120);
}

function track(read: Reader): () => void {
  mounted.add(read);
  if (!sweepAttached) {
    sweepAttached = true;
    for (const type of SWEEP_EVENTS) window.addEventListener(type, sweepSoon);
    window.addEventListener("scroll", sweepSoon, { passive: true });
  }
  return () => {
    mounted.delete(read);
    if (mounted.size === 0 && sweepAttached) {
      sweepAttached = false;
      clearTimeout(sweepTimer);
      for (const type of SWEEP_EVENTS)
        window.removeEventListener(type, sweepSoon);
      window.removeEventListener("scroll", sweepSoon);
    }
  };
}

/** The first values of everything mounted in this commit, read once before the first paint. */
function settle(read: Reader) {
  pending.add(read);
  if (queued) return;
  queued = true;
  queueMicrotask(() => {
    queued = false;
    const writers = [...pending].map((r) => r());
    pending.clear();
    for (const write of writers) write();
  });
}

export function useScrub(
  ref: RefObject<HTMLElement | null>,
  {
    enabled = true,
    leaveOnly = false,
  }: { enabled?: boolean; leaveOnly?: boolean } = {},
) {
  useLayoutEffect(() => {
    const el = ref.current;
    if (
      !el ||
      !enabled ||
      motionMode() !== "on" ||
      typeof IntersectionObserver !== "function" ||
      pinned(el)
    )
      return;
    const kids = el.matches('[data-from="group"], [data-stagger]')
      ? ([...el.children] as HTMLElement[])
      : [];
    const read: Reader = () => {
      // read where the eased scroll draws it, so its arrival and leave glide with the page
      const lag = scrollLag();
      const drawn = el.getBoundingClientRect();
      const box = {
        top: drawn.top + lag,
        bottom: drawn.bottom + lag,
        height: drawn.height,
      };
      const vh = stableViewportHeight();
      const scrollY = window.scrollY - lag;
      // where the box comes to rest when the page is scrolled to its end: an element near the foot cannot rise as far as a full arrival asks, so its arrival completes there
      const pageHeight = document.documentElement.scrollHeight;
      const rest = box.top + scrollY - (pageHeight - vh);
      const span =
        pageHeight > 0
          ? Math.max(1, Math.min(vh * ENTER_SPAN, vh * ENTER_FROM - rest))
          : vh * ENTER_SPAN;
      // at the foot of the page the leave ends where the scroll can reach, so an element resting there is never half faded
      const restBottom = box.bottom + scrollY - (pageHeight - vh);
      const leaveSpan = Math.max(
        1,
        Math.min(vh * LEAVE_SPAN, restBottom - vh * LEAVE_AT),
      );
      return () => {
        if (leaveOnly) {
          // already on screen at the top of the page: it stays whole while most of it is in view and leaves only as its
          // foot reaches the top, like every other element (owner, 13 Dec 2026: no fading while a large part is still seen)
          el.style.setProperty(
            "--ln-out",
            ease((box.bottom - vh * LEAVE_AT) / leaveSpan).toFixed(3),
          );
          return;
        }
        const raw = (vh * ENTER_FROM - box.top) / span;
        el.style.setProperty("--ln-in", ease(raw).toFixed(3));
        el.style.setProperty(
          "--ln-out",
          ease((box.bottom - vh * LEAVE_AT) / leaveSpan).toFixed(3),
        );
        kids.forEach((kid, i) =>
          kid.style.setProperty(
            "--ln-in",
            ease(raw * CHILD_RATE - i * CHILD_LAG).toFixed(3),
          ),
        );
      };
    };
    if (leaveOnly) el.dataset.leave = "";
    else el.dataset.state = "scrub";
    settle(read);
    const untrack = track(read);
    let leave: (() => void) | null = null;
    const seen = new IntersectionObserver(
      ([entry]) => {
        if (entry.isIntersecting && !leave) {
          leave = join(read);
          read()();
        } else if (!entry.isIntersecting && leave) {
          leave();
          leave = null;
          read()();
        }
      },
      { rootMargin: "25% 0px 25% 0px" },
    );
    seen.observe(el);
    return () => {
      seen.disconnect();
      untrack();
      leave?.();
      pending.delete(read);
      delete el.dataset.state;
      delete el.dataset.leave;
      el.style.removeProperty("--ln-in");
      el.style.removeProperty("--ln-out");
      for (const kid of kids) kid.style.removeProperty("--ln-in");
    };
  }, [ref, enabled, leaveOnly]);
}
