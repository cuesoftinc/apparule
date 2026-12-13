"use client";

import { N_ } from "@/i18n/marker";
import clsx from "clsx";
import { DiscordMark } from "@/components/icons/DiscordMark";
import { GitHubMark } from "@/components/icons/GitHubMark";
import { track } from "@/controllers/use-analytics";
import { useGithubStars } from "@/controllers/use-github-stars";
import { GITHUB_REPO_URL } from "@/models/repositories/github-repo";
import { DEVELOPERS, DISCORD_URL } from "../open-source-content";
import { MEASURE, ty } from "../landing-type";
import { Reveal } from "../motion/Reveal";
import { IconWrap, LandingButton, Section, SectionHeader } from "../parts";
import { keepDash } from "./dash";
import { OBJECTS } from "../landing-objects";

const EXTERNAL = { target: "_blank", rel: "noreferrer" } as const;

// Topic columns (spec C85 P11a): cols 1 to 4, 5 to 8 and 9 to 12 at desktop;
// on tablets one row each, the icon in col 1 and the text in cols 2 to 7;
// stacked on phones. No cards.
const TOPIC = clsx(
  "col-span-full flex min-w-0 flex-col items-start",
  "min-[744px]:max-[1180px]:grid min-[744px]:max-[1180px]:grid-cols-subgrid min-[744px]:max-[1180px]:items-start",
);
const TOPIC_SPAN = [
  "min-[1180px]:col-[1/5]",
  "min-[1180px]:col-[5/9]",
  "min-[1180px]:col-[9/13]",
];

// The link row (P11a): one line from 1180, where every visible gap is the
// same 56 (the ghost padding is invisible, so the star button's fill takes
// that padding as its own start margin); two rows of two on the column lines
// 1 and 5 on tablets, each ghost's text on its line and the star button's
// fill on col 5; stacked on phones with the text on the margin.
const LINKS = clsx(
  "mt-16 flex flex-col items-start gap-4",
  "min-[744px]:grid min-[744px]:grid-cols-2 min-[744px]:gap-x-5 min-[744px]:justify-items-start",
  "min-[1180px]:flex min-[1180px]:flex-row min-[1180px]:flex-wrap min-[1180px]:items-center min-[1180px]:gap-x-4",
);

// For Developers (P11a): the centred header, three topic columns, then the
// contribute links (ghost, text on the column edge where one starts a line
// or a column) and the GitHub star button.
export function DevelopersSection() {
  const stars = useGithubStars();
  const copy = DEVELOPERS;
  return (
    <Section
      id="developers"
      ground="soft"
      objects={OBJECTS.developers}
      screen
      labelledBy="developers-heading"
    >
      <SectionHeader
        eyebrow={copy.eyebrow}
        title={keepDash(copy.title)}
        subtitle={keepDash(copy.subtitle)}
        pattern="centred"
        titleId="developers-heading"
      />
      <ul
        data-grid="dev-topics"
        className="ln-grid m-0 mt-(--ln-header-gap) list-none gap-y-8 p-0 min-[744px]:gap-y-10"
      >
        {copy.topics.map((topic, index) => (
          <Reveal
            as="li"
            key={topic.title}
            data-testid="dev-topic"
            media
            step={index}
            className={clsx(TOPIC, TOPIC_SPAN[index])}
          >
            <span
              data-topic-icon=""
              className="min-[744px]:max-[1180px]:col-[1/2]"
            >
              <IconWrap name={topic.icon} />
            </span>
            <div
              data-topic-text=""
              className="mt-4 min-w-0 min-[744px]:max-[1180px]:col-[2/8] min-[744px]:max-[1180px]:mt-0"
            >
              <h3 className={ty("heading")}>{topic.title}</h3>
              <p className={clsx(ty("body"), MEASURE.body, "mt-2")}>
                {keepDash(topic.body)}
              </p>
            </div>
          </Reveal>
        ))}
      </ul>
      <Reveal data-testid="dev-links" className={LINKS}>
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
          {N_("Good First Issues →")}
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
          {N_("CONTRIBUTING.md →")}
        </LandingButton>
        <LandingButton
          variant="ghost"
          edge="stacked"
          href={DISCORD_URL}
          {...EXTERNAL}
          onClick={() => track("contribute_click", { link: "discord" })}
        >
          <DiscordMark size={20} />
          {N_("#apparule-lab on Discord →")}
        </LandingButton>
        <LandingButton
          variant="secondary"
          href={GITHUB_REPO_URL}
          {...EXTERNAL}
          data-testid="dev-star-badge"
          className="min-[1180px]:ms-5"
          onClick={() => track("github_click", { section: "developers" })}
        >
          <GitHubMark size={20} />
          {N_("Star on GitHub")}
          {/* No count, no slot: the button ends its row or cell, so the count arriving moves nothing. */}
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
    </Section>
  );
}
