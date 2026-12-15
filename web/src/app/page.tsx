// Public home page `/`: apparule.com, Figma file A, page Landing ·
// apparule.com (Desktop, Phone, Reduced Motion and the fashion weeks
// frames, Light and Dark). Fixed content; the open-source edition reads the
// Discord member count on the server, cached for an hour (pages.md A8).
import type { Metadata } from "next";
import { LandingPage } from "@/components/landing/LandingPage";
import { DISCORD_URL } from "@/components/landing/open-source-content";
import { PageViewTracker } from "@/components/home/PageViewTracker";
import {
  localizedPageMetadata,
  type PageSearchParams,
} from "@/data/localized-seo";
import { SITE_DESCRIPTION, SITE_TITLE } from "@/data/seo";
import { isOpenSourceEdition } from "@/lib/edition";
import { freshImport } from "@/lib/fresh-import";
import { discordRepo } from "@/models/repositories/discord-repo";

export function generateMetadata({
  searchParams,
}: {
  searchParams: PageSearchParams;
}): Promise<Metadata> {
  return localizedPageMetadata("/", SITE_TITLE, SITE_DESCRIPTION, searchParams);
}

// The open-source sections are loaded only for that edition, so the commercial home page does not import their code
// (a diagram layout, code snippets, an FAQ).
async function openSourceSections() {
  if (!isOpenSourceEdition()) return null;
  const [{ OpenSourceSections }, discordMembers] = await Promise.all([
    freshImport(() => import("@/components/landing/open-source")),
    discordRepo.memberCount(DISCORD_URL),
  ]);
  return <OpenSourceSections discordMembers={discordMembers} />;
}

export default async function HomePage() {
  return (
    <>
      <PageViewTracker path="/" />
      <LandingPage>{await openSourceSections()}</LandingPage>
    </>
  );
}
