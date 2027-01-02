"use client";

import { N_ } from "@/i18n/marker";
import { Pressable } from "@/components/ui/Pressable";
import {
  useEffect,
  useEffectEvent,
  useRef,
  useState,
  type RefObject,
} from "react";
import clsx from "clsx";
import { BrandWordmark } from "@/components/ui/BrandWordmark";
import { CONTROL, STATE, ty } from "./landing-type";
import { AccountButton } from "./account-entry";
import { PublicTheme } from "./PublicTheme";
import { Container, LandingButton } from "./parts";

export interface NavMenuLink {
  label: string;
  href: string;
}

/** The sheet's fade (§1.5): 200 ms in, 150 ms out; none under Reduce Motion. */
const OUT_MS = 150;

/** The bar's Get the App: under 360 the bar has no room for it beside Menu, and it stays in the sheet. */
export const BAR_CTA = "whitespace-nowrap max-[360px]:hidden";

/**
 * Menu and Close (§1.6): drawn 40 tall with the button's 12 px corners, so
 * they share their top and bottom edges and their shape with the 40 tall Get
 * the App beside them; a 2 px band around the fill keeps the hit target 44 by
 * 44. The raised fill, the hover and pressed overlays, the pointer and the
 * ring.
 */
export const MENU_CONTROL = clsx(
  "relative grid size-[40px] shrink-0 place-items-center rounded-(--ln-radius-button) pointer-coarse:size-11",
  "before:absolute before:-inset-[2px] before:content-['']",
  CONTROL,
  STATE.control,
);

/**
 * Where the bar shows the rest of its links and the sheet ends (C84, C87):
 * from 834 in the commercial edition; the open-source edition's four extra
 * links show only from 1280, so up to 1279 its Menu stays and the sheet holds
 * all eight.
 */
export function wideFrom(openSource: boolean) {
  return openSource ? 1280 : 834;
}

/** Hidden from the width where the bar shows every link. */
export function hiddenWhenWide(openSource: boolean, always = false) {
  if (always) return "";
  return openSource ? "min-[1280px]:hidden" : "min-[834px]:hidden";
}

/** The Close glyph: file A's Icon master Name=x (238:706), a 12 px cross at 6, 6 in its 24 px box. */
export function CloseGlyph() {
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
 * Makes everything outside the sheet inert (each sibling of the sheet and of
 * each of its ancestors up to the body), so no click, Tab or reader lands on
 * the page behind it. Returns the release, which touches only what it set.
 */
function inertOutside(sheet: HTMLElement): () => void {
  const set: Element[] = [];
  for (
    let node: HTMLElement | null = sheet;
    node && node !== document.body;
    node = node.parentElement
  ) {
    for (const other of node.parentElement?.children ?? []) {
      if (other === node || other.hasAttribute("inert")) continue;
      other.setAttribute("inert", "");
      set.push(other);
    }
  }
  return () => {
    for (const el of set) el.removeAttribute("inert");
    set.length = 0;
  };
}

/**
 * The nav's Menu sheet (spec C85 P1, C84, C87), under 834, and in the
 * open-source edition up to 1279: a modal dialog named "Menu" over the whole
 * viewport on the solid ground. Its top row is the wordmark and Close, where
 * Menu was; then the nav links in the chapter role (28, 40, then 48 to 56),
 * so the sheet reads as large type, not small type in an empty box. On
 * phones they are 64 px rows, text on the page margin, a hairline between
 * rows; rows and hairlines run the sheet's full width, so the hover and focus
 * fill end where the hairlines do; then Get the App across the content width.
 * From 744 the links are 80 px rows in two columns on the grid (cols 1 to 4
 * and 5 to 8, at desktop 1 to 6 and 7 to 12), read down the first column
 * then the second; text, fill and hairline all start and end on the column
 * lines, so the columns keep the gutter between them; Get the App keeps its
 * own width on the margin. It is 48 tall,
 * 24 (32 from 744) under the links. Focus goes to the first
 * link and stays in the sheet, and the page behind is inert;
 * Escape (wherever focus is), Close or a link closes it and returns focus to
 * Menu; a link closes the sheet, then the page jumps at once. The page does
 * not scroll while it is open. It fades in over 200 ms and out over 150 ms,
 * opacity only, at once under Reduce Motion.
 */
export function NavMenu({
  open,
  links,
  homeHref,
  current,
  onClose,
  menuButton,
  openSource = false,
  always = false,
}: {
  open: boolean;
  links: readonly NavMenuLink[];
  homeHref: string;
  /** The id of the section the page is at: its link is the current one. */
  current?: string;
  /** Called once the sheet is asked to close; the nav sets `open` to false. */
  onClose: () => void;
  /** The Menu button: focus returns to it on close. */
  menuButton: RefObject<HTMLButtonElement | null>;
  /** The open-source edition: the sheet stays up to 1279. */
  openSource?: boolean;
  /** The bar has no room for its links in this language: the sheet stays available at every width. */
  always?: boolean;
}) {
  const [mounted, setMounted] = useState(open);
  const [closing, setClosing] = useState(false);
  const sheet = useRef<HTMLDivElement>(null);
  const release = useRef<() => void>(() => {});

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

  // while open: the page holds still and is inert, and focus starts on the first link
  useEffect(() => {
    if (!open || !sheet.current) return;
    lockScroll(true);
    release.current = inertOutside(sheet.current);
    sheet.current
      .querySelector<HTMLElement>("[data-menu-link]")
      ?.focus({ preventScroll: true });
    return () => {
      release.current();
      lockScroll(false);
    };
  }, [open]);

  const close = () => {
    // the page scrolls again and Menu can take focus before a link's jump runs
    release.current();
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

  // the sheet exists only under the width where the bar shows every link: a wider window closes it
  useEffect(() => {
    if (!open || always) return;
    const wide = window.matchMedia(`(min-width: ${wideFrom(openSource)}px)`);
    const onChange = () => closeWhenWide(wide.matches);
    onChange();
    wide.addEventListener("change", onChange);
    return () => wide.removeEventListener("change", onChange);
  }, [open, openSource, always]);

  // keys are heard on the document, so Escape and Tab work wherever focus is,
  // also after a click on an empty part of the sheet drops it to the body
  const onKeyDown = useEffectEvent((event: KeyboardEvent) => {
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
  });
  useEffect(() => {
    if (!open) return;
    const onKey = (event: KeyboardEvent) => onKeyDown(event);
    document.addEventListener("keydown", onKey);
    return () => document.removeEventListener("keydown", onKey);
  }, [open]);

  if (!mounted) return null;

  return (
    <div
      ref={sheet}
      id="landing-menu"
      role="dialog"
      aria-modal="true"
      aria-label={N_("Menu")}
      data-menu=""
      data-state={closing ? "closing" : "open"}
      className={clsx(
        "fixed inset-0 z-50 flex flex-col overscroll-contain bg-ln-ground",
        hiddenWhenWide(openSource, always),
        "opacity-100 transition-opacity duration-200 ease-standard starting:opacity-0",
        "data-[state=closing]:pointer-events-none data-[state=closing]:opacity-0 data-[state=closing]:duration-150",
        "motion-reduce:transition-none",
      )}
    >
      {/* the bar's own transparent hairline, so Close sits exactly where Menu was */}
      <div className="flex h-(--landing-nav-h) shrink-0 items-center border-b border-transparent">
        <Container className="flex items-center justify-between gap-2">
          <a
            href={`${homeHref}#top`}
            aria-label={N_("Apparule, back to the top")}
            onClick={close}
            className={clsx(
              "inline-flex min-h-11 items-center rounded-lg",
              CONTROL,
              STATE.ghost,
            )}
          >
            <BrandWordmark className="block h-7 w-auto" />
          </a>
          <Pressable
            type="button"
            aria-label={N_("Close")}
            onClick={close}
            className={MENU_CONTROL}
          >
            <CloseGlyph />
          </Pressable>
        </Container>
      </div>
      <div className="flex min-h-0 flex-1 flex-col overflow-y-auto overscroll-contain">
        {/* phones: rows and hairlines run the sheet's full width, the text on
            the page margin; from 744: two columns on the grid, read down and
            centred in the room above the button, which is the sheet's width */}
        <div className="min-[744px]:mx-auto min-[744px]:flex min-[744px]:w-full min-[744px]:max-w-[calc(1200px+2*var(--ln-margin))] min-[744px]:flex-1 min-[744px]:items-center min-[744px]:px-(--ln-margin)">
          <ul
            data-menu-links=""
            className="m-0 grid w-full list-none p-0 min-[744px]:grid-flow-col min-[744px]:grid-cols-2 min-[744px]:gap-x-(--ln-gutter) min-[744px]:pt-4"
            style={{
              gridTemplateRows: `repeat(${Math.ceil(links.length / 2)}, auto)`,
            }}
          >
            {links.map((link, index) => (
              <li
                key={link.label}
                className={clsx(
                  "border-t border-ln-line",
                  index === 0 && "border-t-0",
                  index === Math.ceil(links.length / 2) &&
                    "min-[744px]:border-t-0",
                )}
              >
                <a
                  href={`${homeHref}${link.href}`}
                  aria-current={
                    link.href === `#${current}` ? "location" : undefined
                  }
                  data-menu-link=""
                  data-text-edge=""
                  onClick={close}
                  className={clsx(
                    ty("menuRow"),
                    "flex h-16 items-center px-(--ln-margin) min-[744px]:h-20 min-[744px]:px-0",
                    CONTROL,
                    // the ring inside the row, between its hairlines
                    "focus-visible:-outline-offset-2!",
                    STATE.link,
                  )}
                >
                  {link.label}
                </a>
              </li>
            ))}
          </ul>
        </div>
        <Container className="mt-auto pb-[max(24px,env(safe-area-inset-bottom))]">
          <PublicTheme className="-ms-3 mt-6" />
          <AccountButton
            variant="secondary"
            onClick={close}
            className="mt-3 h-12! w-full"
          />
          <LandingButton
            href={`${homeHref}#get-the-app`}
            onClick={close}
            className="mt-3 h-12! w-full"
          >
            {N_("Get the App")}
          </LandingButton>
        </Container>
      </div>
    </div>
  );
}
