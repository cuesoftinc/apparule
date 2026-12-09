// Public home page `/`: apparule.com, Figma file A, page Landing ·
// apparule.com (Desktop, Phone, Reduced Motion and the fashion weeks
// frames, Light and Dark). Fixed content, no network call; the fashion weeks
// section reads the events data file.
import type { Metadata } from "next";
import { LandingPage } from "@/components/landing/LandingPage";
import { todayIso } from "@/data/fashion-events";
import { OpenSourceSections } from "@/components/landing/open-source/OpenSourceSections";
import { PageViewTracker } from "@/components/home/PageViewTracker";
import { SITE_DESCRIPTION, SITE_TITLE, pageMetadata } from "@/data/seo";
import { isOpenSourceEdition } from "@/lib/edition";

export function generateMetadata(): Metadata {
  return pageMetadata("/", SITE_TITLE, SITE_DESCRIPTION);
}

// Regenerated at most hourly; the fashion weeks dates are set at each regeneration.
export const revalidate = 3600;

export default function HomePage() {
  return (
    <>
      <PageViewTracker path="/" />
      <LandingPage today={todayIso()}>
        {isOpenSourceEdition() ? <OpenSourceSections /> : null}
      </LandingPage>
    </>
  );
}
