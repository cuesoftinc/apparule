"use client";

// FloatingBar — the one glass surface of every bar that floats at an edge
// (tab bar, composers): content shows through and around it, nothing is
// drawn under it. `media` is the dark glass over photographs and video.
// FloatingBarDock — where such a bar rests (web twin of mobile
// FloatingBarHost): fixed at the screen's foot, absolute in its positioned
// parent, sticky above the foot of its scroller, or inline. A fixed dock
// rides above the on-screen keyboard. A fixed or absolute dock publishes its
// height as --ap-floating-bar-inset on its scroller (the parent when not
// given) so the last item clears it: use `pb-bar-inset` there.
import {
  useEffect,
  useRef,
  type HTMLAttributes,
  type ReactNode,
  type Ref,
  type RefObject,
} from "react";
import clsx from "clsx";

export type FloatingBarTag = "div" | "nav" | "form" | "header" | "section";

export interface FloatingBarProps extends HTMLAttributes<HTMLElement> {
  as?: FloatingBarTag;
  /** Dark glass over photographs and video. */
  media?: boolean;
  /** The soft float shadow; off for glass that already sits on a shadowed bar. */
  shadow?: boolean;
  ref?: Ref<HTMLElement>;
}

export function FloatingBar({
  as: Tag = "div",
  media = false,
  shadow = true,
  className,
  ref,
  ...rest
}: FloatingBarProps) {
  return (
    <Tag
      ref={ref as Ref<never>}
      data-floating-bar={media ? "media" : "glass"}
      className={clsx(
        "ap-glass",
        media && "ap-glass-media",
        !shadow && "ap-glass-flat",
        className,
      )}
      {...rest}
    />
  );
}

/**
 * The bar at the top edge of a phone screen: glass, held at the top of the
 * page (pair it with useHideOnScroll({ below: 744 })), and a plain row again
 * from 744, where the rail and the page frame take over.
 */
export const PHONE_TOP_BAR =
  "ap-glass-top sticky top-0 z-10 md:static md:border-0 md:bg-transparent md:backdrop-blur-none md:backdrop-saturate-100";

export type FloatingBarPlacement = "fixed" | "absolute" | "sticky" | "inline";

export interface FloatingBarDockProps {
  children: ReactNode;
  placement?: FloatingBarPlacement;
  /** Where --ap-floating-bar-inset is published; the dock's parent when not given. */
  scrollRef?: RefObject<HTMLElement | null>;
  className?: string;
}

/** The inset's own formula, in tokens: bar height + its offset + a gap. */
function insetFor(
  height: number,
  placement: FloatingBarPlacement,
): string | null {
  if (height <= 0) return null;
  const rest =
    placement === "fixed"
      ? "var(--ap-dock-rest)"
      : "var(--ap-layout-bar-bottom)";
  const room = [`${height}px`, rest, "var(--ap-space-8)"];
  return `calc(${room.join(" + ")})`;
}

export function FloatingBarDock({
  children,
  placement = "fixed",
  scrollRef,
  className,
}: FloatingBarDockProps) {
  const dock = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const el = dock.current;
    if (!el || (placement !== "fixed" && placement !== "absolute")) return;
    const owner = scrollRef?.current ?? el.parentElement;
    if (!owner) return;
    const publish = () => {
      const inset = insetFor(el.getBoundingClientRect().height, placement);
      if (inset) owner.style.setProperty("--ap-floating-bar-inset", inset);
      else owner.style.removeProperty("--ap-floating-bar-inset");
    };
    publish();
    if (typeof ResizeObserver === "undefined") {
      return () => owner.style.removeProperty("--ap-floating-bar-inset");
    }
    const observer = new ResizeObserver(publish);
    observer.observe(el);
    return () => {
      observer.disconnect();
      owner.style.removeProperty("--ap-floating-bar-inset");
    };
  }, [placement, scrollRef]);

  useEffect(() => {
    const el = dock.current;
    const viewport = window.visualViewport;
    if (!el || placement !== "fixed" || !viewport) return;
    const follow = () => {
      // Pinch zoom also resizes the visual viewport: only the keyboard counts.
      const keyboard =
        viewport.scale > 1
          ? 0
          : Math.max(
              0,
              window.innerHeight - viewport.height - viewport.offsetTop,
            );
      if (keyboard > 0) {
        el.style.setProperty("--ap-dock-keyboard", `${keyboard}px`);
        el.setAttribute("data-keyboard", "");
      } else {
        el.style.removeProperty("--ap-dock-keyboard");
        el.removeAttribute("data-keyboard");
      }
    };
    follow();
    viewport.addEventListener("resize", follow);
    viewport.addEventListener("scroll", follow);
    return () => {
      viewport.removeEventListener("resize", follow);
      viewport.removeEventListener("scroll", follow);
    };
  }, [placement]);

  return (
    <div
      ref={dock}
      data-testid="floating-bar-dock"
      data-placement={placement}
      className={clsx("ap-dock", className)}
    >
      {children}
    </div>
  );
}
