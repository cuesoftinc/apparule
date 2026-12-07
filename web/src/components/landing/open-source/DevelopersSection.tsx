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

// For Developers: header with the GitHub star button beside it from 1280
// (under the lead, as a header's action, below that), three topic cards, then the contribute links, their text on the
// content edge (the row pulls back by the ghost padding); a column below lg.
export function DevelopersSection() {
  const stars = useGithubStars();
  const copy = DEVELOPERS;
  return (
    <Section id="developers" tone="ground" labelledBy="developers-heading">
      <div className="flex flex-col gap-10">
        <div className="flex flex-col items-start gap-6 xl:flex-row xl:items-end xl:justify-between xl:gap-8">
          <div className="min-w-0 flex-1">
            <SectionHeader
              eyebrow={copy.eyebrow}
              title={copy.title}
              subtitle={copy.subtitle}
              titleId="developers-heading"
            />
          </div>
          <Reveal className="shrink-0">
            <LandingButton
              variant="secondary"
              href={GITHUB_REPO_URL}
              {...EXTERNAL}
              data-testid="dev-star-badge"
              className="shrink-0"
              onClick={() => track("github_click", { section: "developers" })}
            >
              <GitHubMark size={20} />
              Star on GitHub
              {stars !== null ? (
                <span
                  data-testid="dev-star-count"
                  className="text-ln-text-2 [font-variant-numeric:tabular-nums]"
                >
                  {stars.toLocaleString()}
                </span>
              ) : null}
            </LandingButton>
          </Reveal>
        </div>
        <ul className="m-0 grid list-none grid-cols-1 gap-4 p-0 lg:grid-cols-3 lg:gap-6">
          {copy.topics.map((topic) => (
            <Reveal
              as="li"
              key={topic.title}
              data-testid="dev-topic-card"
              tilt
              radius={20}
              fill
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
        <Reveal className="-ml-5 flex flex-col items-start gap-2 lg:flex-row lg:flex-wrap lg:items-center lg:gap-4">
          <LandingButton
            variant="ghost"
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
            href={DISCORD_URL}
            {...EXTERNAL}
            onClick={() => track("contribute_click", { link: "discord" })}
          >
            <DiscordMark size={20} />
            #apparule-lab on Discord →
          </LandingButton>
        </Reveal>
      </div>
    </Section>
  );
}
