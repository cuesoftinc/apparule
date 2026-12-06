import { useLayoutEffect, type RefObject } from "react";
import { motionMode } from "./env";
import { watch } from "./reveal-observer";

const NUMBER = /(\d[\d,]*(?:\.\d+)?)/;
export const COUNT_MS = 1000;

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

// Counts up to the text the server rendered when the element scrolls in. Until
// then (and for anything already on screen at load) the markup stays the final
// text, so crawlers, screen readers and the page before it is seen read the
// real figures. The final width is reserved first (a min-width from the
// measured final text) so the count never shifts the layout, and the element
// ends on its final text again.
export function useCounter(ref: RefObject<HTMLElement | null>, text: string) {
  useLayoutEffect(() => {
    const el = ref.current;
    const parsed = parseCount(text);
    if (!el || !parsed || motionMode() !== "on") return;
    if (el.getBoundingClientRect().top < window.innerHeight) return;
    let frame = 0;
    const previousMinWidth = el.style.minWidth;

    const run = () => {
      el.style.minWidth = `${el.offsetWidth}px`;
      el.style.fontVariantNumeric = "tabular-nums";
      el.textContent = formatCount(parsed, 0);
      const started = performance.now();
      const step = (now: number) => {
        const t = Math.min((now - started) / COUNT_MS, 1);
        const eased = 1 - Math.pow(1 - t, 4);
        el.textContent = formatCount(parsed, parsed.value * eased);
        if (t < 1) frame = requestAnimationFrame(step);
        else el.style.removeProperty("font-variant-numeric");
      };
      frame = requestAnimationFrame(step);
    };

    const stop = watch(el, run, { ranked: false, once: true });
    return () => {
      stop();
      cancelAnimationFrame(frame);
      el.textContent = text;
      el.style.minWidth = previousMinWidth;
      el.style.removeProperty("font-variant-numeric");
    };
  }, [ref, text]);
}
