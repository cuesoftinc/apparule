"use client";

// The "Starting the safety check, up to four minutes" line of an upload: on
// while the first file after a quiet spell waits for the check to start.
import { useCallback, useState } from "react";

export function useSafetyCheckLine() {
  const [starting, setStarting] = useState(false);
  const onStarting = useCallback(() => setStarting(true), []);
  const clear = useCallback(() => setStarting(false), []);
  return { starting, onStarting, clear };
}
