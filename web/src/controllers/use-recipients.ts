"use client";

// Recipients controller (DM5, DM6): the people you follow, or a name search,
// answered a moment after the last keystroke.
import { useCallback, useEffect, useState } from "react";
import type { Recipient } from "@/models";
import { messagesRepo } from "@/models/repositories/messages-repo";
import { useOnBlockChange } from "./block-events";

export const SEARCH_DEBOUNCE_MS = 250;

interface Result {
  q: string;
  items: Recipient[];
  failed: boolean;
}

export function useRecipients(query: string, enabled: boolean) {
  const [result, setResult] = useState<Result | null>(null);
  const [attempt, setAttempt] = useState(0);
  // The post-block step: a blocked person leaves the people list.
  useOnBlockChange(() => setAttempt((n) => n + 1));

  useEffect(() => {
    if (!enabled) return;
    const q = query.trim();
    let cancelled = false;
    const timer = setTimeout(
      () => {
        messagesRepo.recipients(q).then(
          (page) => {
            if (!cancelled) setResult({ q, items: page.items, failed: false });
          },
          () => {
            if (!cancelled) setResult({ q, items: [], failed: true });
          },
        );
      },
      q === "" ? 0 : SEARCH_DEBOUNCE_MS,
    );
    return () => {
      cancelled = true;
      clearTimeout(timer);
    };
  }, [query, enabled, attempt]);

  const retry = useCallback(() => {
    setResult(null);
    setAttempt((n) => n + 1);
  }, []);

  const current = result && result.q === query.trim() ? result : null;
  return {
    items: current?.items ?? [],
    loading: current === null,
    error: current?.failed === true,
    retry,
  };
}
