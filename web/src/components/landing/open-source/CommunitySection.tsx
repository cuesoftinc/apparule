"use client";

import { N_ } from "@/i18n/marker";
import clsx from "clsx";
import { DiscordMark } from "@/components/icons/DiscordMark";
import {
  COMMUNITY,
  DISCORD_URL,
  GITBOOK_ROADMAP_URL,
  communityLine,
} from "../open-source-content";
import { ty } from "../landing-type";
import { Reveal } from "../motion/Reveal";
import { LandingButton, Section, SectionHeader } from "../parts";
import { OBJECTS } from "../landing-objects";

// Community (spec C85 P11d), header pattern A: one card across the content
// (cols 1 to 12) in the card frame, the Discord mark in its 40 circle, the
// title and the line, then Join and Roadmap side by side on the right (the
// Roadmap text on the card's right edge); 16 below it the CueLABS note,
// centred. Under 744 the card stacks and both actions are one width across
// the card, their labels centred, as the Final call's are. The member line
// stays neutral until a real count is read from Discord.
export function CommunitySection({
  memberCount = null,
}: {
  /** Discord's approximate member count; null keeps the neutral line. */
  memberCount?: number | null;
}) {
  const { card } = COMMUNITY;
  return (
    <Section
      id="community"
      ground="ink"
      objects={OBJECTS.community}
      screen
      labelledBy="community-heading"
    >
      <SectionHeader
        eyebrow={COMMUNITY.eyebrow}
        title={COMMUNITY.title}
        pattern="centred"
        titleId="community-heading"
      />
      <Reveal
        media
        data-testid="community-card"
        className="mt-(--ln-header-gap) flex flex-col gap-5 rounded-(--ln-radius-card) border border-ln-line bg-ln-surface p-5 min-[744px]:flex-row min-[744px]:items-center min-[744px]:gap-6 min-[744px]:p-6"
      >
        <div className="flex min-w-0 flex-1 items-center gap-4">
          <span className="grid size-10 shrink-0 place-items-center rounded-full bg-ln-accent-tint text-ln-text">
            <DiscordMark size={22} />
          </span>
          <div className="min-w-0">
            <p className={ty("heading")}>{card.title}</p>
            <p data-testid="member-badge" className={ty("body")}>
              {communityLine(memberCount)}
            </p>
          </div>
        </div>
        <div className="flex flex-col gap-3 min-[744px]:flex-row min-[744px]:items-center min-[744px]:gap-4">
          <LandingButton
            href={DISCORD_URL}
            target="_blank"
            rel="noreferrer"
            aria-label={N_("Join Discord")}
            className="shrink-0"
          >
            {card.join}
          </LandingButton>
          <LandingButton
            variant="ghost"
            href={GITBOOK_ROADMAP_URL}
            target="_blank"
            rel="noreferrer"
            className="shrink-0 min-[744px]:-me-5"
          >
            {COMMUNITY.roadmap}
          </LandingButton>
        </div>
      </Reveal>
      <p className={clsx(ty("caption"), "mt-4 text-center")}>
        {COMMUNITY.note}
      </p>
    </Section>
  );
}
