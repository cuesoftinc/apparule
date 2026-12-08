"use client";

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
// reachable from the nav at every width (C84, C87). At
// the top it sits on the ground with no border; after 8 px of scroll (and
// always with `solid`) it takes the ground at 85% under a 20 px backdrop blur
// and a hairline (§1.5), the page's one backdrop filter.
export function LandingNav({
  homeHref = "",
  solid = false,
}: {
  /** Where the home page lives when the nav sits on another route ("/"). */
  homeHref?: string;
  /** Always on the surface with its hairline (the post permalink). */
  solid?: boolean;
}) {
  const [scrolledBy, setScrolled] = useState(false);
  const [menuOpen, setMenuOpen] = useState(false);
  const menuButton = useRef<HTMLButtonElement>(null);
  const scrolled = solid || scrolledBy;
  const openSource = isOpenSourceEdition();
  const links = [
    ...NAV_LINKS.map((link) => ({ ...link, extra: false })),
    ...(openSource
      ? OPEN_SOURCE_NAV_LINKS.map((link) => ({ ...link, extra: true }))
      : []),
  ];
  useEffect(() => {
    const onScroll = () => setScrolled(window.scrollY > 8);
    onScroll();
    window.addEventListener("scroll", onScroll, { passive: true });
    return () => window.removeEventListener("scroll", onScroll);
  }, []);
  const closeMenu = useCallback(() => setMenuOpen(false), []);

  return (
    <>
      <nav
        aria-label="Home"
        data-state={scrolled ? "scrolled" : "top"}
        className={clsx(
          "sticky top-0 z-10 flex h-(--landing-nav-h) items-center border-b",
          "transition-[background-color,border-color] duration-200 ease-standard motion-reduce:transition-none",
          scrolled
            ? "border-ln-line bg-ln-ground/85 backdrop-blur-[20px]"
            : "border-transparent bg-ln-ground",
        )}
      >
        <Container className="flex items-center justify-between gap-2">
          <a
            href={`${homeHref}#top`}
            aria-label="Apparule, back to the top"
            className={clsx("rounded-lg", CONTROL, STATE.ghost)}
          >
            <BrandWordmark className="block h-7 w-auto" />
          </a>
          <ul className="m-0 hidden list-none items-center gap-2 p-0 min-[834px]:flex">
            {links.map((link) => (
              <li
                key={link.label}
                className={link.extra ? "hidden min-[1280px]:block" : undefined}
              >
                <a
                  href={`${homeHref}${link.href}`}
                  className={clsx(
                    ty("link"),
                    "block rounded-lg px-3 py-3",
                    CONTROL,
                    STATE.link,
                  )}
                >
                  {link.label}
                </a>
              </li>
            ))}
          </ul>
          <div className="flex items-center gap-2">
            <LandingButton
              href={`${homeHref}#get-the-app`}
              size="nav"
              className={BAR_CTA}
            >
              Get the App
            </LandingButton>
            <button
              ref={menuButton}
              type="button"
              aria-label="Menu"
              aria-haspopup="dialog"
              aria-expanded={menuOpen}
              aria-controls={menuOpen ? "landing-menu" : undefined}
              onClick={() => setMenuOpen(true)}
              className={clsx(MENU_CONTROL, hiddenWhenWide(openSource))}
            >
              <Glyph name="menu" />
            </button>
          </div>
        </Container>
      </nav>
      <NavMenu
        open={menuOpen}
        links={links}
        homeHref={homeHref}
        onClose={closeMenu}
        menuButton={menuButton}
        openSource={openSource}
      />
    </>
  );
}
