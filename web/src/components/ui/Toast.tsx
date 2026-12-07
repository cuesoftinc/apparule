"use client";

// Toast — design.md §3/§8.2: icon + text, bottom, auto-dismiss 3s (6s with an action) ·
// variants success / error+retry / neutral. Optimistic-action failures
// re-toast with Retry (MI-18). Entrance/exit use entrance/exit tokens.
import { useEffect, useRef } from "react";
import Link from "next/link";
import clsx from "clsx";
import { Check, X } from "lucide-react";

export type ToastKind = "success" | "error" | "neutral";

export interface ToastProps {
  kind?: ToastKind;
  message: string;
  /** error toasts render a Retry action when provided (MI-18 rollback). */
  onRetry?: () => void;
  /** Trailing action button (Reposted → Undo, C43). */
  action?: { label: string; onClick: () => void };
  /** Trailing link action ("Saved to your looks" → View, MI-3). */
  link?: { href: string; label: string };
  onDismiss?: () => void;
  /** Auto-dismiss delay; 0 disables (default 3s, 6s with an action). */
  autoDismissMs?: number;
  className?: string;
}

const DEFAULT_DISMISS_MS = 3000;
/** A toast with an action stays longer so the action can be reached. */
const ACTION_DISMISS_MS = 6000;

// Figma master (41:2207): success = check, error = x, neutral = no icon.
const ICONS: Record<Exclude<ToastKind, "neutral">, typeof Check> = {
  success: Check,
  error: X,
};

export function Toast({
  kind = "neutral",
  message,
  onRetry,
  action,
  link,
  onDismiss,
  autoDismissMs,
  className,
}: ToastProps) {
  const hasAction = Boolean(action || link || (kind === "error" && onRetry));
  const delay =
    autoDismissMs ?? (hasAction ? ACTION_DISMISS_MS : DEFAULT_DISMISS_MS);
  // The host passes a fresh onDismiss on every render; reading it through a
  // ref keeps a re-render from restarting the timer.
  const dismissRef = useRef(onDismiss);
  useEffect(() => {
    dismissRef.current = onDismiss;
  });
  const dismissible = Boolean(onDismiss);
  useEffect(() => {
    if (!dismissible || delay <= 0) return;
    const t = setTimeout(() => dismissRef.current?.(), delay);
    return () => clearTimeout(t);
  }, [dismissible, delay]);

  const Icon = kind === "neutral" ? null : ICONS[kind];
  return (
    <div
      role="status"
      aria-live="polite"
      data-kind={kind}
      className={clsx(
        "z-50 flex items-center gap-3 rounded-card bg-text px-4 py-3 text-body text-bg shadow-[0_4px_8px_rgba(0,0,0,0.25)]",
        "animate-[toast-in_250ms_var(--ap-ease-standard)] motion-reduce:animate-none",
        className,
      )}
    >
      {Icon ? (
        <Icon
          size={18}
          className={kind === "success" ? "text-success" : "text-error"}
        />
      ) : null}
      <span className="flex-1">{message}</span>
      {kind === "error" && onRetry ? (
        <button
          type="button"
          onClick={onRetry}
          className="font-semibold text-bg underline underline-offset-2"
        >
          Retry
        </button>
      ) : null}
      {action ? (
        <button
          type="button"
          onClick={action.onClick}
          className="cursor-pointer font-semibold text-bg underline underline-offset-2"
        >
          {action.label}
        </button>
      ) : null}
      {link ? (
        <Link
          href={link.href}
          className="font-semibold text-bg underline underline-offset-2"
        >
          {link.label}
        </Link>
      ) : null}
    </div>
  );
}
