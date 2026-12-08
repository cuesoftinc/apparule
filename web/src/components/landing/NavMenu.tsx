"use client";

import {
  useEffect,
  useEffectEvent,
  useRef,
  useState,
  type KeyboardEvent as ReactKeyboardEvent,
  type RefObject,
} from "react";
import clsx from "clsx";
import { BrandWordmark } from "@/components/ui/BrandWordmark";
import { CONTROL, EDGE, STATE, ty } from "./landing-type";
import { Container, LandingButton } from "./parts";

export interface NavMenuLink {
  label: string;
  href: string;
}

/** The sheet's fade (§1.5): 200 ms in, 150 ms out; none under Reduce Motion. */
const OUT_MS = 150;

/** The bar's Get the App: under 360 the bar has no room for it beside Menu, and it stays in the sheet. */
export const BAR_CTA = "max-[359px]:hidden";

/** Menu and Close (§1.6): a 44 px circle on the raised fill, hover and pressed overlays, the pointer and the ring. */
export const MENU_CONTROL = clsx(
  "grid size-11 shrink-0 place-items-center rounded-full",
  CONTROL,
  STATE.control,
);

/** The Close glyph: file A's Icon master Name=x (238:706), a 12 px cross at 6, 6 in its 24 px box. */
function CloseGlyph() {
  return (
    <svg
      viewBox="0 0 24 24"
      aria-hidden="true"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.75"
      strokeLinecap="round"
      strokeLinejoin="round"
      data-glyph="x"
      className="size-6 shrink-0 text-ln-text"
    >
      <path d="M0 0L12 12M12 0L0 12" transform="translate(6 6)" />
    </svg>
  );
}

const FOCUSABLE = "a[href], button:not([disabled])";

function lockScroll(on: boolean) {
  document.documentElement.style.overflow = on ? "hidden" : "";
}

/**
 * The nav's Menu sheet under 834 (spec C85 P1, C84, C87): a modal dialog
 * named "Menu" over the whole viewport on the solid ground. Its top row is
 * the bar with Close where Menu was; then the nav links as 56 px rows in the
 * item role, text on the page margin, a hairline between rows; then Get the
 * App across the full width. Focus goes to the first link and stays in the
 * sheet; Escape, Close or a link closes it and returns focus to Menu; a link
 * closes the sheet, then the page jumps at once. The page does not scroll
 * while it is open. It fades in over 200 ms and out over 150 ms, opacity
 * only, at once under Reduce Motion.
 */
export function NavMenu({
  open,
  links,
  homeHref,
  onClose,
  menuButton,
}: {
  open: boolean;
  links: readonly NavMenuLink[];
  homeHref: string;
  /** Called once the sheet is asked to close; the nav sets `open` to false. */
  onClose: () => void;
  /** The Menu button: focus returns to it on close. */
  menuButton: RefObject<HTMLButtonElement | null>;
}) {
  const [mounted, setMounted] = useState(open);
  const [closing, setClosing] = useState(false);
  const sheet = useRef<HTMLDivElement>(null);

  // open: mount at once; close: fade out, then unmount
  if (open && !mounted) setMounted(true);
  if (open && closing) setClosing(false);
  if (!open && mounted && !closing) setClosing(true);

  useEffect(() => {
    if (!closing) return;
    const reduce = window.matchMedia(
      "(prefers-reduced-motion: reduce)",
    ).matches;
    const done = () => {
      setMounted(false);
      setClosing(false);
    };
    if (reduce) {
      done();
      return;
    }
    const timer = window.setTimeout(done, OUT_MS);
    return () => window.clearTimeout(timer);
  }, [closing]);

  // while open: the page holds still and focus starts on the first link
  useEffect(() => {
    if (!open) return;
    lockScroll(true);
    sheet.current
      ?.querySelector<HTMLElement>("[data-menu-link]")
      ?.focus({ preventScroll: true });
    return () => lockScroll(false);
  }, [open]);

  const close = () => {
    // the page scrolls again before a link's jump runs
    lockScroll(false);
    onClose();
    const back = () => menuButton.current?.focus({ preventScroll: true });
    back();
    // a link's jump to its section drops focus: return it once the jump has run
    window.requestAnimationFrame(back);
  };
  const closeWhenWide = useEffectEvent((wide: boolean) => {
    if (wide) close();
  });

  // the sheet exists only under 834: a wider window closes it
  useEffect(() => {
    if (!open) return;
    const wide = window.matchMedia("(min-width: 834px)");
    const onChange = () => closeWhenWide(wide.matches);
    onChange();
    wide.addEventListener("change", onChange);
    return () => wide.removeEventListener("change", onChange);
  }, [open]);

  const onKeyDown = (event: ReactKeyboardEvent<HTMLDivElement>) => {
    if (event.key === "Escape") {
      event.preventDefault();
      close();
      return;
    }
    if (event.key !== "Tab" || !sheet.current) return;
    const items = [
      ...sheet.current.querySelectorAll<HTMLElement>(FOCUSABLE),
    ].filter((el) => getComputedStyle(el).display !== "none");
    if (items.length === 0) return;
    const first = items[0];
    const last = items[items.length - 1];
    const active = document.activeElement;
    if (
      event.shiftKey &&
      (active === first || !sheet.current.contains(active))
    ) {
      event.preventDefault();
      last.focus();
    } else if (
      !event.shiftKey &&
      (active === last || !sheet.current.contains(active))
    ) {
      event.preventDefault();
      first.focus();
    }
  };

  if (!mounted) return null;

  return (
    <div
      ref={sheet}
      id="landing-menu"
      role="dialog"
      aria-modal="true"
      aria-label="Menu"
      data-menu=""
      data-state={closing ? "closing" : "open"}
      onKeyDown={onKeyDown}
      className={clsx(
        "fixed inset-0 z-50 flex flex-col overscroll-contain bg-ln-ground min-[834px]:hidden",
        "opacity-100 transition-opacity duration-200 ease-standard starting:opacity-0",
        "data-[state=closing]:pointer-events-none data-[state=closing]:opacity-0 data-[state=closing]:duration-150",
        "motion-reduce:transition-none",
      )}
    >
      <div className="flex h-(--landing-nav-h) shrink-0 items-center">
        <Container className="flex items-center justify-between gap-2">
          <a
            href={`${homeHref}#top`}
            aria-label="Apparule, back to the top"
            onClick={close}
            className={clsx("rounded-lg", CONTROL, STATE.ghost)}
          >
            <BrandWordmark className="block h-7 w-auto" />
          </a>
          <div className="flex items-center gap-2">
            <LandingButton
              href={`${homeHref}#get-the-app`}
              size="nav"
              onClick={close}
              className={BAR_CTA}
            >
              Get the App
            </LandingButton>
            <button
              type="button"
              aria-label="Close"
              onClick={close}
              className={MENU_CONTROL}
            >
              <CloseGlyph />
            </button>
          </div>
        </Container>
      </div>
      <div className="min-h-0 flex-1 overflow-y-auto overscroll-contain">
        <Container className="pb-[max(24px,env(safe-area-inset-bottom))]">
          <ul className="m-0 list-none p-0">
            {links.map((link) => (
              <li
                key={link.label}
                className="border-t border-ln-line first:border-t-0"
              >
                <a
                  href={`${homeHref}${link.href}`}
                  data-menu-link=""
                  data-text-edge=""
                  onClick={close}
                  className={clsx(
                    ty("item"),
                    "flex h-14 items-center rounded-lg px-2",
                    EDGE.link,
                    CONTROL,
                    STATE.link,
                  )}
                >
                  {link.label}
                </a>
              </li>
            ))}
          </ul>
          <LandingButton
            href={`${homeHref}#get-the-app`}
            onClick={close}
            className="mt-6 w-full"
          >
            Get the App
          </LandingButton>
        </Container>
      </div>
    </div>
  );
}
