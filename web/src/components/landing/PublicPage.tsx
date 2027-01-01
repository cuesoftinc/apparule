import type { ReactNode } from "react";
import clsx from "clsx";
import { LandingFooter } from "./LandingFooter";
import { LandingNav } from "./LandingNav";
import { PublicLanguage } from "./PublicLanguage";
import { TermsNotice } from "./TermsNotice";
import { LandingMotion } from "./motion/LandingMotion";
import { landingBody, landingDisplay, landingMono } from "./landing-fonts";

// A public page outside the app (support, account deletion): the landing's
// nav, sections and footer, its tokens in Light and Dark, anchors leading home.
// A client component tree: its words show in the language the visitor picked.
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
      <TermsNotice />
      <main id="main" tabIndex={-1} className="flex-1 outline-none">
        {children}
      </main>
      <PublicLanguage />
      <LandingFooter homeHref="/" />
      <LandingMotion />
    </div>
  );
}
