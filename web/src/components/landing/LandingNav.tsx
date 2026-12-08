"use client";

import { useEffect, useRef, useState } from "react";
import clsx from "clsx";
import { BrandWordmark } from "@/components/ui/BrandWordmark";
import { isOpenSourceEdition } from "@/lib/edition";
import { NAV_LINKS } from "./landing-content";
import { FOCUS, MOTION, ty } from "./landing-type";
import { OPEN_SOURCE_NAV_LINKS } from "./open-source-content";
import { LandingButton } from "./parts";
import { useHeroFit } from "./useHeroFit";

// Landing Nav Bar (Figma): the wordmark, four text links from 834 px wide,
// and Get the App (the open-source edition adds four links from 1280 px).
// On the home page it floats over the hero (#top): clear at the top, the
// surface at 85% over a blur while the hero is still under it, then the
// surface and a hairline once the hero has passed.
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
  const scrolled = solid || scrolledBy;
  const overHero = !solid && heroUnder;
  useHeroFit(!solid);
  const links = [
    ...NAV_LINKS.map((link) => ({ ...link, extra: false })),
    ...(isOpenSourceEdition()
      ? OPEN_SOURCE_NAV_LINKS.map((link) => ({ ...link, extra: true }))
      : []),
  ];
  useEffect(() => {
    const onScroll = () => {
      setScrolled(window.scrollY > 8);
      const hero = document.getElementById("top");
      const bar = navRef.current?.offsetHeight ?? 0;
      setHeroUnder(!!hero && hero.getBoundingClientRect().bottom > bar);
    };
    onScroll();
    window.addEventListener("scroll", onScroll, { passive: true });
    window.addEventListener("resize", onScroll);
    return () => {
      window.removeEventListener("scroll", onScroll);
      window.removeEventListener("resize", onScroll);
    };
  }, []);

  return (
    <nav
      ref={navRef}
      aria-label="Home"
      data-state={scrolled ? "scrolled" : "top"}
      data-over={overHero ? "hero" : "page"}
      className={clsx(
        "top-0 z-10 flex h-(--landing-nav-h) items-center border-b",
        solid ? "sticky" : "fixed inset-x-0",
        MOTION,
        !scrolled
          ? "border-transparent bg-transparent"
          : overHero
            ? "border-transparent bg-ln-surface/85 backdrop-blur-[16px] backdrop-saturate-150"
            : [
                solid ? "border-transparent" : "border-ln-line",
                "bg-ln-surface",
              ],
      )}
    >
      <div className="mx-auto flex w-full max-w-[1264px] items-center justify-between gap-[16px] px-[16px] min-[744px]:px-[32px]">
        <a
          href={`${homeHref}#top`}
          aria-label="Apparule, back to the top"
          className={clsx("rounded-lg", FOCUS)}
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
                className={clsx(
                  ty("bodyStrong"),
                  "block rounded-lg px-[12px] py-[12px] whitespace-nowrap",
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
        <LandingButton
          href={`${homeHref}#get-the-app`}
          className="shrink-0 px-[20px]! whitespace-nowrap"
        >
          Get the App
        </LandingButton>
      </div>
    </nav>
  );
}
