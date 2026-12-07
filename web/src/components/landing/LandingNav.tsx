"use client";

import { useEffect, useState } from "react";
import clsx from "clsx";
import { BrandWordmark } from "@/components/ui/BrandWordmark";
import { isOpenSourceEdition } from "@/lib/edition";
import { NAV_LINKS } from "./landing-content";
import { FOCUS, LOGO_LINK, MOTION, ty } from "./landing-type";
import { OPEN_SOURCE_NAV_LINKS } from "./open-source-content";
import { LandingButton } from "./parts";

// Landing Nav Bar (Figma): the wordmark, four text links from 834 px wide,
// and Get the App (the open-source edition adds four links from 1280 px). Top sits on the hero ground; once the page scrolls the bar
// takes the surface and a hairline.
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
        MOTION,
        scrolled
          ? [solid ? "border-transparent" : "border-ln-line", "bg-ln-surface"]
          : "border-transparent bg-ln-ground",
      )}
    >
      <div className="mx-auto flex w-full max-w-[1264px] items-center justify-between gap-4 px-4 min-[744px]:px-8">
        <a
          href={`${homeHref}#top`}
          aria-label="Apparule, back to the top"
          className={clsx("rounded-lg", LOGO_LINK, FOCUS)}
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
                  ty("bodyStrong"),
                  "block rounded-lg px-3 py-3",
                  MOTION,
                  FOCUS,
                  "hover:bg-ln-accent-tint hover:text-ln-accent-pressed active:bg-ln-line",
                )}
              >
                {link.label}
              </a>
            </li>
          ))}
        </ul>
        <LandingButton href={`${homeHref}#get-the-app`}>
          Get the App
        </LandingButton>
      </div>
    </nav>
  );
}
