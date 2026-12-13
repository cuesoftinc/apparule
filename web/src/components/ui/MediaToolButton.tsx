"use client";

// MediaToolButton — a tool over a photograph or a camera view (flash, flip,
// text, crop): a glyph, a pressed state and a name. `bare` is the glyph alone
// (the camera); `disc` sits on a glass disc (the story editor).
import clsx from "clsx";
import { Pressable } from "./Pressable";
import { iconButtonClass } from "./IconButton";
import type { IconComponent } from "@/components/icons";

export function MediaToolButton({
  icon: Icon,
  label,
  variant = "bare",
  disabled,
  pressed,
  onClick,
}: {
  icon: IconComponent;
  label: string;
  variant?: "bare" | "disc";
  disabled?: boolean;
  pressed?: boolean;
  onClick?: () => void;
}) {
  return (
    <Pressable
      type="button"
      aria-label={label}
      aria-pressed={pressed}
      disabled={disabled}
      onClick={onClick}
      className={
        variant === "disc"
          ? clsx(
              "grid size-12 place-items-center rounded-pill bg-media-pill text-on-media transition-colors duration-120 ease-standard motion-reduce:transition-none",
              "enabled:cursor-pointer enabled:hover:bg-scrim/60 enabled:active:bg-scrim/70",
              "disabled:cursor-not-allowed disabled:text-on-media/70",
              pressed && "bg-scrim/60",
            )
          : iconButtonClass("md", "on-media", pressed && "bg-media-pill")
      }
    >
      <Icon
        size={variant === "disc" ? 22 : 20}
        aria-hidden
        className="drop-shadow-[0_1px_2px_rgba(14,18,32,0.55)]"
      />
    </Pressable>
  );
}
