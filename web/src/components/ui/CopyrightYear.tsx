"use client";

import { useEffect, useRef } from "react";

/**
 * The year of the legal line. A page built ahead of time carries the year of its build for as long as it is served, so once the
 * reader's clock is in a later year the browser writes that year in, after the page has started.
 */
export function CopyrightYear() {
  const line = useRef<HTMLSpanElement>(null);
  useEffect(() => {
    const now = new Date().getFullYear();
    const span = line.current;
    if (span && Number(span.textContent) < now) span.textContent = `${now}`;
  }, []);
  return (
    <span ref={line} suppressHydrationWarning>
      {new Date().getFullYear()}
    </span>
  );
}
