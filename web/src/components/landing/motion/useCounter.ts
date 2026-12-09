import { useLayoutEffect, type RefObject } from "react";
import { standardEase } from "./ease";
import { motionMode } from "./env";
import { watchOnce } from "./reveal-observer";

const NUMBER = /(\d[\d,]*(?:\.\d+)?)/;
export const COUNT_MS = 700;

export interface ParsedCount {
  prefix: string;
  suffix: string;
  value: number;
  decimals: number;
  grouped: boolean;
}

/** "12.4k followers" -> 12.4 with suffix "k followers"; "₦142,000" -> 142000, grouped; no number -> null. */
export function parseCount(text: string): ParsedCount | null {
  const match = NUMBER.exec(text);
  if (!match) return null;
  const raw = match[1];
  const value = Number.parseFloat(raw.replaceAll(",", ""));
  if (!Number.isFinite(value)) return null;
  return {
    prefix: text.slice(0, match.index),
    suffix: text.slice(match.index + raw.length),
    value,
    decimals: raw.includes(".") ? raw.split(".")[1].length : 0,
    grouped: raw.includes(","),
  };
}

export function formatCount(parsed: ParsedCount, current: number): string {
  const body = current.toLocaleString("en-US", {
    minimumFractionDigits: parsed.decimals,
    maximumFractionDigits: parsed.decimals,
    useGrouping: parsed.grouped,
  });
  return `${parsed.prefix}${body}${parsed.suffix}`;
}

// Counts up to the text the server rendered, once, when the element is
// reached (the reveal's line), on the app's one easing. The text stays the
// final text until then, so nothing reads a half count; the final width is
// reserved first (tabular figures while counting, and a min-width from the
// measured final text) so the count never shifts the layout; and the element's text is the
// final text again when it ends. An element on screen at load stays as is, and
// Reduce Motion never counts.
export function useCounter(ref: RefObject<HTMLElement | null>, text: string) {
  useLayoutEffect(() => {
    const el = ref.current;
    const parsed = parseCount(text);
    if (!el || !parsed || motionMode() !== "on") return;
    if (el.getBoundingClientRect().top < window.innerHeight) return;
    let frame = 0;
    const previousMinWidth = el.style.minWidth;

    const finish = () => {
      delete el.dataset.counting;
      el.style.minWidth = previousMinWidth;
    };
    const run = () => {
      el.dataset.counting = "";
      const width = el.getBoundingClientRect().width;
      if (width > 0) el.style.minWidth = `${width}px`;
      el.textContent = formatCount(parsed, 0);
      const started = performance.now();
      const step = (now: number) => {
        const t = Math.min((now - started) / COUNT_MS, 1);
        el.textContent = formatCount(parsed, parsed.value * standardEase(t));
        if (t < 1) frame = requestAnimationFrame(step);
        else finish();
      };
      frame = requestAnimationFrame(step);
    };
    const stop = watchOnce(el, run);
    return () => {
      stop();
      cancelAnimationFrame(frame);
      el.textContent = text;
      finish();
    };
  }, [ref, text]);
}
