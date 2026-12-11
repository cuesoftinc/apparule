"use client";

import { N_ } from "@/i18n/marker";
import { FloatingBar } from "@/components/ui/FloatingBar";
import { Pressable } from "@/components/ui/Pressable";
import { useCallback, useEffect, useRef, useState } from "react";
import clsx from "clsx";
import { BrandWordmark } from "@/components/ui/BrandWordmark";
import { isOpenSourceEdition } from "@/lib/edition";
import { NAV_LINKS } from "./landing-content";
import { Glyph } from "./landing-glyphs";
import { CONTROL, STATE, ty } from "./landing-type";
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
      // the link of the section the bar floats over
      setCurrent(
        [...document.querySelectorAll<HTMLElement>("main > section[id]")].find(
          (el) => {
            const box = el.getBoundingClientRect();
            return box.top <= line && box.bottom > line;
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
          <ul className="m-0 hidden list-none items-center gap-[8px] p-0 min-[834px]:flex">
            {links.map((link) => (
              <li
                key={link.label}
                className={link.extra ? "hidden min-[1280px]:block" : undefined}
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
                    "aria-[current=location]:bg-ln-accent-tint aria-[current=location]:text-ln-accent-pressed",
                  )}
                >
                  {link.label}
                </a>
              </li>
            ))}
          </ul>
          <div className="flex items-center gap-[8px]">
            <LandingButton
              href={`${homeHref}#get-the-app`}
              size="nav"
              className={BAR_CTA}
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
              className={clsx(MENU_CONTROL, hiddenWhenWide(openSource))}
            >
              <Glyph name="menu" />
            </Pressable>
          </div>
        </Container>
      </FloatingBar>
      <NavMenu
        open={menuOpen}
        links={links}
        homeHref={homeHref}
        current={current}
        onClose={closeMenu}
        menuButton={menuButton}
        openSource={openSource}
      />
    </>
  );
}
