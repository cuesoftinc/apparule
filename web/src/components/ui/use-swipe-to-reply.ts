"use client";

// Swipe to reply (the app's gesture): a bubble follows a horizontal drag
// toward the middle of the screen (a sent bubble toward the start of the
// line, a received one toward the end), asks to reply once it passes the
// threshold, and springs back. A mouse or pen drags with the pointer, a
// finger with touch; a mostly vertical move is the page's scroll and is left
// alone, and a press on a control inside the bubble never starts a drag.
import {
  useCallback,
  useRef,
  useState,
  type CSSProperties,
  type PointerEvent,
} from "react";

export const SWIPE_THRESHOLD = 56;
export const SWIPE_MAX = 80;
const SLOP = 8;

interface Drag {
  id: number;
  x: number;
  y: number;
  /** +1 when the drag toward the bubble's own side moves right on screen. */
  sign: number;
  active: boolean;
}

export interface SwipeToReply {
  /** Props for the element that slides: spread them on it. */
  bind: {
    onPointerDown: (e: PointerEvent<HTMLElement>) => void;
    onPointerMove: (e: PointerEvent<HTMLElement>) => void;
    onPointerUp: (e: PointerEvent<HTMLElement>) => void;
    onPointerCancel: (e: PointerEvent<HTMLElement>) => void;
    style: CSSProperties;
  };
  /** How far the bubble has slid, 0 to 1 of the threshold, for the cue. */
  progress: number;
  dragging: boolean;
}

export function useSwipeToReply({
  enabled,
  mine,
  onReply,
}: {
  enabled: boolean;
  mine: boolean;
  onReply: () => void;
}): SwipeToReply {
  const [offset, setOffset] = useState(0);
  const [dragging, setDragging] = useState(false);
  const drag = useRef<Drag | null>(null);

  const finish = useCallback(
    (reply: boolean) => {
      drag.current = null;
      setDragging(false);
      setOffset(0);
      if (reply) onReply();
    },
    [onReply],
  );

  const bind = {
    onPointerDown: (e: PointerEvent<HTMLElement>) => {
      if (!enabled || (e.pointerType === "mouse" && e.button !== 0)) return;
      if ((e.target as Element).closest("button, a, input, textarea, select"))
        return;
      const rtl = getComputedStyle(e.currentTarget).direction === "rtl";
      // Sent bubbles slide toward the start of the line, received ones toward the end.
      const toward = (mine ? -1 : 1) * (rtl ? -1 : 1);
      drag.current = {
        id: e.pointerId,
        x: e.clientX,
        y: e.clientY,
        sign: toward,
        active: false,
      };
    },
    onPointerMove: (e: PointerEvent<HTMLElement>) => {
      const d = drag.current;
      if (!d || d.id !== e.pointerId) return;
      const dx = (e.clientX - d.x) * d.sign;
      const raw = e.clientX - d.x;
      const dy = e.clientY - d.y;
      if (!d.active) {
        if (Math.abs(dy) > SLOP && Math.abs(dy) > Math.abs(raw)) {
          drag.current = null; // the page is scrolling
          return;
        }
        if (Math.abs(raw) <= SLOP || Math.abs(raw) < Math.abs(dy)) return;
        if (dx <= 0) {
          drag.current = null; // the wrong way: not a reply
          return;
        }
        d.active = true;
        setDragging(true);
        e.currentTarget.setPointerCapture?.(e.pointerId);
      }
      setOffset(Math.min(Math.max(dx, 0), SWIPE_MAX));
    },
    onPointerUp: (e: PointerEvent<HTMLElement>) => {
      const d = drag.current;
      if (!d || d.id !== e.pointerId) return;
      const dx = (e.clientX - d.x) * d.sign;
      finish(d.active && dx >= SWIPE_THRESHOLD);
    },
    onPointerCancel: () => {
      if (drag.current) finish(false);
    },
    style: {
      // A finger's vertical pan stays the page's; a horizontal one is ours.
      touchAction: enabled ? "pan-y" : undefined,
      userSelect: dragging ? "none" : undefined,
      transform: offset
        ? `translateX(${offset * (mine ? -1 : 1) * (isRtl() ? -1 : 1)}px)`
        : undefined,
    } as CSSProperties,
  };

  return { bind, progress: Math.min(offset / SWIPE_THRESHOLD, 1), dragging };
}

function isRtl(): boolean {
  return typeof document !== "undefined" && document.dir === "rtl";
}
