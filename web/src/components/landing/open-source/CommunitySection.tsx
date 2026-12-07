"use client";

import { DiscordMark } from "@/components/icons/DiscordMark";
import {
  COMMUNITY,
  DISCORD_URL,
  GITBOOK_ROADMAP_URL,
} from "../open-source-content";
import { ty } from "../landing-type";
import { Reveal } from "../motion/Reveal";
import { LandingButton, Section, SectionHeader } from "../parts";

// Community: the Discord card, then the roadmap link and the CueLABS note. The member line stays neutral until a real count exists.
export function CommunitySection() {
  const { card } = COMMUNITY;
  return (
    <Section id="community" tone="surface" labelledBy="community-heading">
      <div className="flex flex-col gap-10">
        <SectionHeader
          eyebrow={COMMUNITY.eyebrow}
          title={COMMUNITY.title}
          titleId="community-heading"
        />
        <div className="flex flex-col items-start gap-4 lg:flex-row lg:items-center lg:gap-10">
          <Reveal className="flex w-full flex-wrap items-center gap-4 rounded-[20px] border border-ln-line bg-ln-surface px-6 py-5 lg:max-w-[480px]">
            <span className="grid size-10 shrink-0 place-items-center rounded-full bg-ln-accent-tint text-ln-text">
              <DiscordMark size={22} />
            </span>
            <div className="min-w-[12rem] flex-1">
              <p className={ty("heading")}>{card.title}</p>
              <p data-testid="member-badge" className={ty("body")}>
                {card.line}
              </p>
            </div>
            <LandingButton
              href={DISCORD_URL}
              target="_blank"
              rel="noreferrer"
              aria-label="Join Discord"
              className="max-[743px]:w-full min-[744px]:shrink-0"
            >
              {card.join}
            </LandingButton>
          </Reveal>
          <div className="flex flex-col items-start gap-1">
            <LandingButton
              variant="ghost"
              className="-ml-5"
              href={GITBOOK_ROADMAP_URL}
              target="_blank"
              rel="noreferrer"
            >
              {COMMUNITY.roadmap}
            </LandingButton>
            <p className={ty("caption")}>{COMMUNITY.note}</p>
          </div>
        </div>
      </div>
    </Section>
  );
}
