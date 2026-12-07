"use client";

import { useEffect, useState } from "react";
import clsx from "clsx";
import { BrandWordmark } from "@/components/ui/BrandWordmark";
import { isOpenSourceEdition } from "@/lib/edition";
import { NAV_LINKS } from "./landing-content";
import { CONTROL, STATE, ty } from "./landing-type";
import { OPEN_SOURCE_NAV_LINKS } from "./open-source-content";
import { Container, LandingButton } from "./parts";

// Landing Nav Bar (Figma): the wordmark, four text links from 834 px wide,
// and Get the App (the open-source edition adds four links from 1280 px). At
// the top it sits on the ground with no border; after 8 px of scroll (and
// always with `solid`) it takes the ground at 85% under a 20 px backdrop blur
// and a hairline (spec C85 §1.5), the page's one backdrop filter.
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
  const scrolled = solid || scrolledBy;
  const links = [
    ...NAV_LINKS.map((link) => ({ ...link, extra: false })),
    ...(isOpenSourceEdition()
      ? OPEN_SOURCE_NAV_LINKS.map((link) => ({ ...link, extra: true }))
      : []),
  ];
  useEffect(() => {
    const onScroll = () => setScrolled(window.scrollY > 8);
    onScroll();
    window.addEventListener("scroll", onScroll, { passive: true });
    return () => window.removeEventListener("scroll", onScroll);
  }, []);

  return (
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
      <Container className="flex items-center justify-between gap-4">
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
        <LandingButton href={`${homeHref}#get-the-app`} size="nav">
          Get the App
        </LandingButton>
      </Container>
    </nav>
  );
}
