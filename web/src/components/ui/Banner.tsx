"use client";

// Banner / InlineAlert — design.md §8.2b: tone info / warn / error /
// success · persistent / dismissable · action-link slot (Retry, support,
// explainer). Used for KYC-lapse, offline retry, consent notices.
import { Pressable } from "./Pressable";
import { useState } from "react";
import clsx from "clsx";
import { AlertTriangle, CircleCheck, Info, X } from "@/components/icons";
import { useT } from "@/i18n/I18nProvider";

export type BannerTone = "info" | "warn" | "error" | "success";

export interface BannerProps {
  tone?: BannerTone;
  children: React.ReactNode;
  /** Renders the trailing ✕; the banner unmounts itself + notifies. */
  dismissable?: boolean;
  onDismiss?: () => void;
  /** Action-link slot. */
  actionLabel?: string;
  onAction?: () => void;
  className?: string;
}

// Figma master (95:1220): h-44, 12/10 padding, 13px text, 18px glyph, solid tone border over a 10% tint; info=circled-i, warn/error=triangle, success=check.
const TONE_ICON: Record<BannerTone, typeof Info> = {
  info: Info,
  warn: AlertTriangle,
  error: AlertTriangle,
  success: CircleCheck,
};

// Action links bind to the tone token (Learn more=link, Re-verify=warn…) —
// readable text on the /10 tint, so warn/success bind their AA `-text`
// variants (§2); link/error base values already clear 4.5 there.
const TONE_ACTION: Record<BannerTone, string> = {
  info: "text-link",
  warn: "text-warn-text",
  error: "text-error",
  success: "text-success-text",
};

export function Banner({
  tone = "info",
  children,
  dismissable = false,
  onDismiss,
  actionLabel,
  onAction,
  className,
}: BannerProps) {
  const t = useT();
  const [dismissed, setDismissed] = useState(false);
  if (dismissed) return null;
  const Icon = TONE_ICON[tone];
  return (
    <div
      role={tone === "error" ? "alert" : "status"}
      data-tone={tone}
      className={clsx(
        "flex items-center gap-2.5 rounded-card border px-3 py-2.5 text-caption",
        tone === "info" && "border-link bg-link/10 text-text",
        tone === "warn" && "border-warn bg-warn/10 text-text",
        tone === "error" && "border-error bg-error/10 text-text",
        tone === "success" && "border-success bg-success/10 text-text",
        className,
      )}
    >
      <Icon
        size={18}
        className={clsx(
          "shrink-0",
          tone === "info" && "text-link",
          tone === "warn" && "text-warn",
          tone === "error" && "text-error",
          tone === "success" && "text-success",
        )}
      />
      <div className="flex-1">{children}</div>
      {actionLabel ? (
        <Pressable
          type="button"
          onClick={onAction}
          className={clsx(
            "shrink-0 font-semibold underline-offset-2 hover:underline",
            TONE_ACTION[tone],
          )}
        >
          {actionLabel}
        </Pressable>
      ) : null}
      {dismissable ? (
        <Pressable
          type="button"
          aria-label={t("Dismiss")}
          onClick={() => {
            setDismissed(true);
            onDismiss?.();
          }}
          className="shrink-0 text-text-2 hover:text-text"
        >
          <X size={16} />
        </Pressable>
      ) : null}
    </div>
  );
}
