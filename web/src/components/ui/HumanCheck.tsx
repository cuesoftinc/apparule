"use client";

// HumanCheck — the Cloudflare Turnstile widget behind the email code form. It
// shows nothing until Cloudflare needs the person to do something, then draws
// its own card in the page's theme; the token it produces is single-use, so
// the form bumps `resetSignal` after every request.
import { useEffect, useRef } from "react";
import clsx from "clsx";
import {
  loadTurnstile,
  TURNSTILE_ACTION,
  type TurnstileApi,
} from "@/auth/turnstile";

export interface HumanCheckProps {
  siteKey: string;
  /** A fresh token, or null when it expired or was reset. */
  onToken: (token: string | null) => void;
  /** The widget could not load or run (a blocked script, an offline browser). */
  onUnavailable: () => void;
  /** Bump to discard the current token and run the check again. */
  resetSignal?: number;
  className?: string;
}

export function HumanCheck({
  siteKey,
  onToken,
  onUnavailable,
  resetSignal = 0,
  className,
}: HumanCheckProps) {
  const host = useRef<HTMLDivElement>(null);
  const widget = useRef<{ api: TurnstileApi; id: string } | null>(null);
  const callbacks = useRef({ onToken, onUnavailable });
  useEffect(() => {
    callbacks.current = { onToken, onUnavailable };
  });

  useEffect(() => {
    let cancelled = false;
    loadTurnstile()
      .then((api) => {
        if (cancelled || !host.current) return;
        const id = api.render(host.current, {
          sitekey: siteKey,
          action: TURNSTILE_ACTION,
          theme:
            document.documentElement.dataset.theme === "dark"
              ? "dark"
              : "light",
          size: "flexible",
          appearance: "interaction-only",
          retry: "auto",
          "refresh-expired": "auto",
          callback: (token) => callbacks.current.onToken(token),
          "expired-callback": () => callbacks.current.onToken(null),
          "timeout-callback": () => callbacks.current.onToken(null),
          "error-callback": () => {
            callbacks.current.onToken(null);
            callbacks.current.onUnavailable();
          },
        });
        widget.current = { api, id };
      })
      .catch(() => {
        if (!cancelled) callbacks.current.onUnavailable();
      });
    return () => {
      cancelled = true;
      const held = widget.current;
      widget.current = null;
      if (held) {
        try {
          held.api.remove(held.id);
        } catch {
          // the widget was already gone
        }
      }
    };
  }, [siteKey]);

  useEffect(() => {
    if (resetSignal === 0) return;
    const held = widget.current;
    if (!held) return;
    try {
      held.api.reset(held.id);
    } catch {
      // the next render of the widget starts a new check
    }
  }, [resetSignal]);

  return (
    <div
      ref={host}
      data-testid="human-check"
      className={clsx("w-full empty:hidden", className)}
    />
  );
}
