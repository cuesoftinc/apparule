"use client";

// Pressable — the unstyled interactive surface (tile, row, card, overlay
// hit area, radio or menu item). Every clickable thing that is not a Button,
// IconButton or Chip is a Pressable: it owns the pointer cursor, the
// not-allowed disabled state and type="button"; callers add hover, pressed
// and layout tokens. A Pressable never looks like a button: filled or
// outlined actions are Button (check:ui-standard fails on lookalikes).
import { forwardRef, type ButtonHTMLAttributes } from "react";
import clsx from "clsx";

export type PressableProps = ButtonHTMLAttributes<HTMLButtonElement>;

export const Pressable = forwardRef<HTMLButtonElement, PressableProps>(
  function Pressable({ type = "button", className, ...rest }, ref) {
    return (
      <button
        ref={ref}
        type={type}
        className={clsx(
          "cursor-pointer disabled:cursor-not-allowed",
          "motion-reduce:transition-none",
          className,
        )}
        {...rest}
      />
    );
  },
);
