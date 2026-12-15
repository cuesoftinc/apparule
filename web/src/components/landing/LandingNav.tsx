"use client";

import { N_ } from "@/i18n/marker";
import { FloatingBar } from "@/components/ui/FloatingBar";
import { Pressable } from "@/components/ui/Pressable";
import {
  useCallback,
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
} from "react";
import clsx from "clsx";
import { BrandWordmark } from "@/components/ui/BrandWordmark";
import { isOpenSourceEdition } from "@/lib/edition";
import { NAV_LINKS } from "./landing-content";
import { Glyph } from "./landing-glyphs";
import { CONTROL, STATE, ty } from "./landing-type";
import { AccountButton, useAccountEntry } from "./account-entry";
import { BAR_CTA, MENU_CONTROL, NavMenu, hiddenWhenWide } from "./NavMenu";
import { OPEN_SOURCE_NAV_LINKS } from "./open-source-content";
import { Container, LandingButton } from "./parts";

// Landing Nav Bar (spec C85 P1): 64 tall from 744, 56 under, on the
// container. The wordmark on the left; from 834 the four text links (the
// open-source edition adds four more from 1280) and Get the App on the right;
// under 834 Get the App, then Menu, which opens the Menu sheet (NavMenu). The
// open-source edition keeps Menu up to 1279, so its four extra sections are
// reachable from the nav at every width (C84, C87). On the home page it floats
// over the hero (#top, C106): clear at the top with no border; after 8 px of
// scroll it is the shared floating glass (FloatingBar: the ground at 88% under
// a 24 px blur and a 1.8 saturation, content showing through, R127) with a
// hairline at its foot, over the hero and past it. The page's one backdrop
// filter.
// With `solid` it is sticky and always glass.
// ui-standard: px-locked (spacing in px so 200% text does not outgrow the 64 px bar)
export function LandingNav({
  homeHref = "",
  solid = false,
}: {
  /** Where the home page lives when the nav sits on another route ("/"). */
  homeHref?: string;
  /** Always on the surface with its hairline (the post permalink). */
  solid?: boolean;
}) {
  const navRef = useRef<HTMLElement>(null);
  const [scrolledBy, setScrolled] = useState(false);
  const [heroUnder, setHeroUnder] = useState(!solid);
  const [menuOpen, setMenuOpen] = useState(false);
  const [under, setUnder] = useState<string | undefined>(undefined);
  const [current, setCurrent] = useState<string | undefined>(undefined);
  // how much of the bar's links fit in this language: 0 all, 1 the first four, 2 none (the Menu holds them)
  const [level, setLevel] = useState<0 | 1 | 2>(0);
  // under 834 the button goes into the Menu when its words and the logo leave no room for both
  const [ctaHidden, setCtaHidden] = useState(false);
  // ... and Sign in goes into the Menu only when the logo and its own words leave no room
  const [signHidden, setSignHidden] = useState(false);
  const entry = useAccountEntry();
  const twin = useRef<HTMLUListElement>(null);
  const menuButton = useRef<HTMLButtonElement>(null);
  const scrolled = solid || scrolledBy;
  const overHero = !solid && heroUnder;
  const openSource = isOpenSourceEdition();
  const links = [
    ...NAV_LINKS.map((link) => ({ ...link, extra: false })),
    ...(openSource
      ? OPEN_SOURCE_NAV_LINKS.map((link) => ({ ...link, extra: true }))
      : []),
  ];
  useEffect(() => {
    const onScroll = () => {
      setScrolled(window.scrollY > 8);
      const hero = document.getElementById("top");
      const bar = navRef.current?.offsetHeight ?? 0;
      setHeroUnder(!!hero && hero.getBoundingClientRect().bottom > bar);
      // the bar takes the ground of the section it floats over
      const line = bar / 2;
      const section = [
        ...document.querySelectorAll<HTMLElement>(
          "main > section[data-ground]",
        ),
      ].find((el) => {
        const box = el.getBoundingClientRect();
        return box.top <= line && box.bottom > line;
      });
      setUnder(section?.dataset.ground);
      // the link of the section showing just under the bar: a nav jump puts
      // its section's top at the bar's foot, so the bar's middle line would
      // still sit in the section before it
      const below = bar + 2;
      setCurrent(
        [...document.querySelectorAll<HTMLElement>("main > section[id]")].find(
          (el) => {
            const box = el.getBoundingClientRect();
            return box.top <= below && box.bottom > below;
          },
        )?.id,
      );
    };
    onScroll();
    window.addEventListener("scroll", onScroll, { passive: true });
    window.addEventListener("resize", onScroll);
    return () => {
      window.removeEventListener("scroll", onScroll);
      window.removeEventListener("resize", onScroll);
    };
  }, []);
  const closeMenu = useCallback(() => setMenuOpen(false), []);

  // the links are measured in an invisible twin; the bar drops its extra links, then all of them, before it would run off the screen
  useLayoutEffect(() => {
    const bar = navRef.current;
    const measure = twin.current;
    const inner = bar?.firstElementChild as HTMLElement | null;
    if (!bar || !measure || !inner) return;
    const fit = () => {
      const view = window.innerWidth;
      const style = getComputedStyle(inner);
      const room =
        inner.clientWidth -
        parseFloat(style.paddingLeft) -
        parseFloat(style.paddingRight);
      const label = (
        measure.children[measure.children.length - 2] as HTMLElement
      ).offsetWidth;
      const signLabel = (measure.lastElementChild as HTMLElement).offsetWidth;
      if (view < 834) {
        const logoWidth = (inner.firstElementChild as HTMLElement).offsetWidth;
        // Sign in keeps its place before Get the App does
        const noSign = logoWidth + signLabel + 48 + 44 + 2 * 8 > room;
        setSignHidden(noSign);
        setCtaHidden(
          noSign
            ? logoWidth + label + 48 + 44 + 2 * 8 > room
            : logoWidth + signLabel + label + 2 * 48 + 44 + 3 * 8 > room,
        );
        return setLevel(0);
      }
      setCtaHidden(false);
      setSignHidden(false);
      const widths = [...measure.children].slice(0, -2).map((li, i) => ({
        extra: links[i]?.extra ?? false,
        width: (li as HTMLElement).offsetWidth,
      }));
      const sum = (list: typeof widths) =>
        list.reduce((total, item) => total + item.width, 0) +
        Math.max(list.length - 1, 0) * 8;
      const logo = (inner.firstElementChild as HTMLElement).offsetWidth;
      const cta =
        (inner.querySelector("a[href$='#get-the-app']") as HTMLElement | null)
          ?.offsetWidth ?? 0;
      const sign =
        (inner.querySelector("[data-account-entry]") as HTMLElement | null)
          ?.offsetWidth ?? 0;
      const menu = 44 + 8;
      const spare = room - logo - cta - sign - 2 * 8 - 2 * 16;
      const core = widths.filter((item) => !item.extra);
      const wantExtras = openSource && view >= 1280;
      const menuShown = openSource ? view < 1280 : view < 834;
      if (sum(wantExtras ? widths : core) + (menuShown ? menu : 0) <= spare)
        return setLevel(0);
      if (openSource && wantExtras && sum(core) + menu <= spare)
        return setLevel(1);
      setLevel(2);
    };
    fit();
    const watch = new ResizeObserver(fit);
    watch.observe(inner);
    watch.observe(measure);
    return () => watch.disconnect();
    // the links change with the language, which the twin's own size reports
  }, [links.length, openSource]);

  return (
    <>
      <FloatingBar
        as="nav"
        ref={navRef}
        shadow={false}
        aria-label={N_("Home")}
        data-state={scrolled ? "scrolled" : "top"}
        data-over={overHero ? "hero" : "page"}
        data-ground={solid || !overHero ? undefined : under}
        className={clsx(
          "top-0 z-10 flex h-(--landing-nav-h) items-center rounded-none border-x-0 border-t-0 border-b border-solid",
          solid ? "sticky" : "fixed inset-x-0",
          "transition-[background-color,border-color,backdrop-filter] duration-(--ap-duration-slow) ease-standard motion-reduce:transition-none",
          scrolled
            ? "border-ln-line/60 bg-ln-ground/88 [@media(prefers-reduced-transparency:reduce)]:bg-ln-ground"
            : "border-transparent bg-transparent backdrop-filter-none",
        )}
      >
        <Container className="flex items-center justify-between gap-[8px]">
          <a
            href={`${homeHref}#top`}
            aria-label={N_("Apparule, back to the top")}
            className={clsx(
              "inline-flex min-h-11 items-center rounded-lg",
              CONTROL,
              STATE.ghost,
            )}
          >
            <BrandWordmark className="block h-[28px] w-auto" />
          </a>
          <ul
            className={clsx(
              "m-0 hidden list-none items-center gap-[8px] p-0",
              level < 2 && "min-[834px]:flex",
            )}
          >
            {links.map((link) => (
              <li
                key={link.label}
                className={
                  link.extra
                    ? level === 0
                      ? "hidden min-[1280px]:block"
                      : "hidden"
                    : undefined
                }
              >
                <a
                  href={`${homeHref}${link.href}`}
                  aria-current={
                    link.href === `#${current}` ? "location" : undefined
                  }
                  className={clsx(
                    ty("bodyStrong"),
                    "block rounded-lg px-[12px] py-[12px] whitespace-nowrap",
                    CONTROL,
                    STATE.link,
                    "aria-[current=location]:bg-ln-pressed aria-[current=location]:text-ln-text",
                  )}
                >
                  {link.label}
                </a>
              </li>
            ))}
          </ul>
          <div className="flex items-center gap-[8px]">
            <AccountButton
              size="nav"
              className={clsx("whitespace-nowrap", signHidden && "hidden!")}
            />
            <LandingButton
              href={`${homeHref}#get-the-app`}
              size="nav"
              className={clsx(BAR_CTA, ctaHidden && "hidden!")}
            >
              {N_("Get the App")}
            </LandingButton>
            <Pressable
              ref={menuButton}
              type="button"
              aria-label={N_("Menu")}
              aria-haspopup="dialog"
              aria-expanded={menuOpen}
              aria-controls={menuOpen ? "landing-menu" : undefined}
              onClick={() => setMenuOpen(true)}
              className={clsx(
                MENU_CONTROL,
                hiddenWhenWide(openSource, level > 0),
              )}
            >
              <Glyph name="menu" />
            </Pressable>
          </div>
        </Container>
        {/* the links' widths, read where nothing sees them: outside the bar's row and out of the reading order */}
        <ul
          aria-hidden="true"
          inert
          ref={twin}
          className="pointer-events-none invisible absolute -z-10 m-0 flex w-max list-none gap-[8px] p-0 [inset-inline-start:-9999px]"
        >
          {links.map((link) => (
            <li key={link.label}>
              <span
                className={clsx(
                  ty("bodyStrong"),
                  "block px-[12px] py-[12px] whitespace-nowrap",
                )}
              >
                {link.label}
              </span>
            </li>
          ))}
          <li>
            <span className={clsx(ty("bodyStrong"), "block whitespace-nowrap")}>
              {N_("Get the App")}
            </span>
          </li>
          <li>
            <span className={clsx(ty("bodyStrong"), "block whitespace-nowrap")}>
              {entry.label}
            </span>
          </li>
        </ul>
      </FloatingBar>
      <NavMenu
        open={menuOpen}
        links={links}
        homeHref={homeHref}
        current={current}
        onClose={closeMenu}
        menuButton={menuButton}
        openSource={openSource}
        always={level > 0}
      />
    </>
  );
}
