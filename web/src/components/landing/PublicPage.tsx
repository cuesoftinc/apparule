import type { ReactNode } from "react";
import clsx from "clsx";
import { LandingFooter } from "./LandingFooter";
import { LandingNav } from "./LandingNav";
import { LandingMotion } from "./motion/LandingMotion";
import { landingBody, landingDisplay, landingMono } from "./landing-fonts";

// A public page outside the app (support, account deletion): the landing's
// nav, sections and footer, its tokens in Light and Dark, anchors leading home.
export function PublicPage({ children }: { children: ReactNode }) {
  return (
    <div
      className={clsx(
        "landing flex min-h-screen flex-col bg-ln-ground font-ln-body text-ln-text",
        landingDisplay.variable,
        landingBody.variable,
        landingMono.variable,
      )}
    >
      <LandingNav homeHref="/" solid />
      <main id="main" tabIndex={-1} className="flex-1 outline-none">
        {children}
      </main>
      <LandingFooter homeHref="/" />
      <LandingMotion />
    </div>
  );
}
