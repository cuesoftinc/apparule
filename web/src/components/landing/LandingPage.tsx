"use client";

import type { ReactNode } from "react";
import clsx from "clsx";
import { ForDesigners } from "./ForDesigners";
import { GetTheApp } from "./GetTheApp";
import { Hero } from "./Hero";
import { HowItWorks } from "./HowItWorks";
import { LandingFooter } from "./LandingFooter";
import { LandingNav } from "./LandingNav";
import { Marketplace } from "./Marketplace";
import { PublicLanguage } from "./PublicLanguage";
import { RunwayEvents } from "./RunwayEvents";
import { ScrollScenes } from "./ScrollScenes";
import { TermsNotice } from "./TermsNotice";
import { Trust } from "./Trust";
import { LandingMotion } from "./motion/LandingMotion";
import { landingBody, landingDisplay, landingMono } from "./landing-fonts";

// apparule.com, Figma file A, page Landing · apparule.com: nav, hero, the
// marketplace feed, how it works, scroll scenes (or their Reduced Motion
// stills), for designers, the fashion weeks and runways, trust, get the app and
// the footer. Scoped by `.landing` (design/landing-tokens.css): the page's own
// colours, in Light and Dark. `children` are the open-source edition's extra
// sections, after Get the App.
export function LandingPage({ children }: { children?: ReactNode }) {
  return (
    <div
      className={clsx(
        "landing flex min-h-screen flex-col bg-ln-ground font-ln-body text-ln-text",
        landingDisplay.variable,
        landingBody.variable,
        landingMono.variable,
      )}
    >
      <LandingNav />
      <TermsNotice underNav />
      <main id="main" tabIndex={-1} className="flex-1 outline-none">
        <Hero />
        <Marketplace />
        <HowItWorks />
        <ScrollScenes />
        <ForDesigners />
        <RunwayEvents />
        <Trust />
        <GetTheApp />
        {children}
      </main>
      <PublicLanguage />
      <LandingFooter />
      <LandingMotion />
    </div>
  );
}
