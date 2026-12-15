"use client";

// Toast — design.md §3/§8.2: icon + text, bottom, auto-dismiss 3s (6s with an action) ·
// variants success / error+retry / neutral. Optimistic-action failures
// re-toast with Retry (MI-18). Entrance/exit use entrance/exit tokens.
import { Pressable } from "./Pressable";
import { useEffect, useRef } from "react";
import Link from "next/link";
import clsx from "clsx";
import { Bell, Check, CircleAlert } from "@/components/icons/first-load";
import { useT } from "@/i18n/I18nProvider";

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

// Figma master (Toast 1148:4248, Platform=iOS; the web takes the iOS shapes,
// C91): a glass pill, 52 px tall, a 20 px icon (success check, error alert,
// info bell), Body text and a bold accent action.
const ICONS: Record<ToastKind, typeof Check> = {
  success: Check,
  error: CircleAlert,
  neutral: Bell,
};
const ICON_TONE: Record<ToastKind, string> = {
  success: "text-success",
  error: "text-error",
  neutral: "text-accent",
};
const ACTION =
  "-me-2 inline-flex h-11 min-w-11 shrink-0 cursor-pointer items-center justify-center rounded-card px-3 text-body font-bold leading-5 text-accent-pressed transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none";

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
  const t = useT();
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

  const Icon = ICONS[kind];
  return (
    <div
      role="status"
      aria-live="polite"
      data-kind={kind}
      data-toast=""
      className={clsx(
        "z-50 flex min-h-[52px] w-full max-w-[361px] items-center gap-2.5 rounded-pill border border-border bg-bg/72 px-4 py-1 text-body text-text shadow-[0_4px_20px_rgba(14,18,32,0.14)] backdrop-blur-[12px]",
        "md:w-max md:min-w-[320px] md:max-w-[480px]",
        "animate-[toast-in_250ms_var(--ap-ease-standard)] motion-reduce:animate-none",
        className,
      )}
    >
      <Icon
        size={20}
        aria-hidden
        className={clsx("shrink-0", ICON_TONE[kind])}
      />
      <span className="min-w-0 flex-1 py-2">{message}</span>
      {kind === "error" && onRetry ? (
        <Pressable type="button" onClick={onRetry} className={ACTION}>
          {t("Retry")}
        </Pressable>
      ) : null}
      {action ? (
        <Pressable type="button" onClick={action.onClick} className={ACTION}>
          {action.label}
        </Pressable>
      ) : null}
      {link ? (
        <Link href={link.href} className={ACTION}>
          {link.label}
        </Link>
      ) : null}
    </div>
  );
}
