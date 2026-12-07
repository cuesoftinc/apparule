"use client";

import { DiscordMark } from "@/components/icons/DiscordMark";
import { GitHubMark } from "@/components/icons/GitHubMark";
import { track } from "@/controllers/use-analytics";
import { useGithubStars } from "@/controllers/use-github-stars";
import { GITHUB_REPO_URL } from "@/models/repositories/github-repo";
import { DEVELOPERS, DISCORD_URL } from "../open-source-content";
import { Reveal } from "../motion/Reveal";
import { FeatureCard, LandingButton, Section, SectionHeader } from "../parts";

const EXTERNAL = { target: "_blank", rel: "noreferrer" } as const;

// For Developers: header, three topic cards, then the contribute links and the GitHub star button.
export function DevelopersSection() {
  const stars = useGithubStars();
  const copy = DEVELOPERS;
  return (
    <Section id="developers" labelledBy="developers-heading">
      <div className="flex flex-col gap-10">
        <div className="max-w-[720px]">
          <SectionHeader
            eyebrow={copy.eyebrow}
            title={copy.title}
            subtitle={copy.subtitle}
            titleId="developers-heading"
          />
        </div>
        <ul className="m-0 grid list-none grid-cols-1 gap-4 p-0 lg:grid-cols-3 lg:gap-6">
          {copy.topics.map((topic, index) => (
            <Reveal
              as="li"
              key={topic.title}
              data-testid="dev-topic-card"
              media
              step={index}
              className="flex min-w-0 flex-col [&>*]:min-w-0 [&>*]:flex-1"
            >
              <FeatureCard
                icon={topic.icon}
                title={topic.title}
                body={topic.body}
                className="w-full"
              />
            </Reveal>
          ))}
        </ul>
        <Reveal className="flex flex-col items-start gap-2 min-[1180px]:flex-row min-[1180px]:flex-wrap min-[1180px]:items-center min-[1180px]:gap-4">
          <LandingButton
            variant="ghost"
            edge
            href={`${GITHUB_REPO_URL}/issues?q=is%3Aissue+is%3Aopen+label%3A%22good+first+issue%22`}
            {...EXTERNAL}
            onClick={() => {
              track("github_click", { section: "developers" });
              track("contribute_click", { link: "good_first_issues" });
            }}
          >
            <GitHubMark size={20} />
            Good First Issues →
          </LandingButton>
          <LandingButton
            variant="ghost"
            edge="stacked"
            href={`${GITHUB_REPO_URL}/blob/main/CONTRIBUTING.md`}
            {...EXTERNAL}
            onClick={() => {
              track("github_click", { section: "developers" });
              track("contribute_click", { link: "contributing" });
            }}
          >
            CONTRIBUTING.md →
          </LandingButton>
          <LandingButton
            variant="ghost"
            edge="stacked"
            href={DISCORD_URL}
            {...EXTERNAL}
            onClick={() => track("contribute_click", { link: "discord" })}
          >
            <DiscordMark size={20} />
            #apparule-lab on Discord →
          </LandingButton>
          <LandingButton
            variant="secondary"
            href={GITHUB_REPO_URL}
            {...EXTERNAL}
            data-testid="dev-star-badge"
            onClick={() => track("github_click", { section: "developers" })}
          >
            <GitHubMark size={20} />
            Star on GitHub
            {/* The count's room is held from the first paint, so the row wraps the same before and after it arrives. */}
            <span
              data-testid="dev-star-count"
              className="min-w-[6ch] text-ln-text-2 [font-variant-numeric:tabular-nums]"
            >
              {stars !== null ? stars.toLocaleString() : null}
            </span>
          </LandingButton>
        </Reveal>
      </div>
    </Section>
  );
}
