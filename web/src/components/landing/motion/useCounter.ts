import { useLayoutEffect, type RefObject } from "react";
import { motionMode } from "./env";
import { watch } from "./reveal-observer";

const NUMBER = /(\d[\d,]*(?:\.\d+)?)/;
export const COUNT_MS = 1000;
const HERO_DELAY_MS = 900;

export interface ParsedCount {
  prefix: string;
  suffix: string;
  value: number;
  decimals: number;
  grouped: boolean;
}

/** "2.4k" -> 2.4 with suffix "k"; "₦142,000" -> 142000, grouped; no number -> null. */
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

// Counts up to the text the server rendered when the element scrolls in. The
// final width is reserved first (tabular figures, a min-width from the
// measured final text), so the count never shifts the layout, and the
// element's text is the final text again when it ends.
export function useCounter(ref: RefObject<HTMLElement | null>, text: string) {
  useLayoutEffect(() => {
    const el = ref.current;
    const parsed = parseCount(text);
    if (!el || !parsed || motionMode() !== "on") return;
    let frame = 0;
    const previousMinWidth = el.style.minWidth;
    el.style.minWidth = `${el.getBoundingClientRect().width}px`;
    el.textContent = formatCount(parsed, 0);

    const run = () => {
      const started = performance.now();
      const step = (now: number) => {
        const t = Math.min((now - started) / COUNT_MS, 1);
        const eased = 1 - Math.pow(1 - t, 4);
        el.textContent = formatCount(parsed, parsed.value * eased);
        if (t < 1) frame = requestAnimationFrame(step);
      };
      frame = requestAnimationFrame(step);
    };

    // Already on screen at mount (the hero): count once its entrance has played.
    let later: ReturnType<typeof setTimeout> | undefined;
    let stop = () => {};
    if (el.getBoundingClientRect().top < window.innerHeight)
      later = setTimeout(run, HERO_DELAY_MS);
    else stop = watch(el, run, { ranked: false, once: true });
    return () => {
      stop();
      clearTimeout(later);
      cancelAnimationFrame(frame);
      el.textContent = text;
      el.style.minWidth = previousMinWidth;
    };
  }, [ref, text]);
}
