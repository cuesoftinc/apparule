"use client";

// RemoveBadge — the small round ✕ that takes a picture away: a 28px scrim disc
// on a picture inside a 44px target, or (corner) a 24px chip on the picture's
// corner. The caller places it with className.
import clsx from "clsx";
import { X } from "@/components/icons";
import { Pressable } from "./Pressable";

export function RemoveBadge({
  label,
  onClick,
  disabled,
  variant = "scrim",
  className,
}: {
  label: string;
  onClick: () => void;
  disabled?: boolean;
  variant?: "scrim" | "corner";
  className?: string;
}) {
  return (
    <Pressable
      type="button"
      aria-label={label}
      disabled={disabled}
      onClick={onClick}
      className={clsx(
        "group absolute cursor-pointer place-items-center",
        variant === "scrim"
          ? "end-1 top-1 grid size-11"
          : "-end-1.5 -top-1.5 grid size-6 rounded-pill border border-border bg-bg text-text-2 hover:bg-hover active:bg-pressed",
        className,
      )}
    >
      {variant === "scrim" ? (
        <span className="grid size-7 place-items-center rounded-pill bg-scrim/70 text-on-media transition-colors duration-120 ease-standard group-hover:bg-scrim motion-reduce:transition-none">
          <X size={16} aria-hidden />
        </span>
      ) : (
        <X size={14} aria-hidden />
      )}
    </Pressable>
  );
}
