// Public home page `/`: apparule.com, Figma file A, page Landing ·
// apparule.com (Desktop, Phone, Reduced Motion and the fashion weeks
// frames, Light and Dark). Fixed content; the open-source edition reads the
// Discord member count on the server, cached for an hour (pages.md A8).
import type { Metadata } from "next";
import { LandingPage } from "@/components/landing/LandingPage";
import { DISCORD_URL } from "@/components/landing/open-source-content";
import { OpenSourceSections } from "@/components/landing/open-source/OpenSourceSections";
import { PageViewTracker } from "@/components/home/PageViewTracker";
import { SITE_DESCRIPTION, SITE_TITLE, pageMetadata } from "@/data/seo";
import { isOpenSourceEdition } from "@/lib/edition";
import { discordRepo } from "@/models/repositories/discord-repo";

export function generateMetadata(): Metadata {
  return pageMetadata("/", SITE_TITLE, SITE_DESCRIPTION);
}

export default async function HomePage() {
  const discordMembers = isOpenSourceEdition()
    ? await discordRepo.memberCount(DISCORD_URL)
    : null;
  return (
    <>
      <PageViewTracker path="/" />
      <LandingPage>
        {isOpenSourceEdition() ? (
          <OpenSourceSections discordMembers={discordMembers} />
        ) : null}
      </LandingPage>
    </>
  );
}
