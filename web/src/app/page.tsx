// Public home page `/`: apparule.com, Figma file A, page Landing ·
// apparule.com (Desktop, Phone, Reduced Motion and the fashion weeks
// frames, Light and Dark). Fixed content, no network call.
import type { Metadata } from "next";
import { LandingPage } from "@/components/landing/LandingPage";
import { OpenSourceSections } from "@/components/landing/open-source/OpenSourceSections";
import { PageViewTracker } from "@/components/home/PageViewTracker";
import { SITE_DESCRIPTION, SITE_TITLE, pageMetadata } from "@/data/seo";
import { isOpenSourceEdition } from "@/lib/edition";

export function generateMetadata(): Metadata {
  return pageMetadata("/", SITE_TITLE, SITE_DESCRIPTION);
}

export default function HomePage() {
  return (
    <>
      <PageViewTracker path="/" />
      <LandingPage>
        {isOpenSourceEdition() ? <OpenSourceSections /> : null}
      </LandingPage>
    </>
  );
}
