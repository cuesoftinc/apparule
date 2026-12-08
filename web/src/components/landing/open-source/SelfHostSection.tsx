"use client";

import clsx from "clsx";
import { track } from "@/controllers/use-analytics";
import { GITBOOK_DEPLOYMENT_URL, SELF_HOST } from "../open-source-content";
import { ty } from "../landing-type";
import { Reveal } from "../motion/Reveal";
import { LandingButton, Pill, Section, SectionHeader } from "../parts";
import { ArchitectureDiagram } from "./ArchitectureDiagram";
import { CARD_INSET, CodeSnippet } from "./CodeSnippet";
import { keepDash } from "./dash";

// Self-Host (spec C85 P11b), header pattern B: the copy in cols 1 to 7, 48
// below it the code card in cols 1 to 7 and the architecture map in cols 8 to
// 12, stretched to one height; under 1180 the code card across the content,
// 32, then the map. The code card holds the tabs, the commands, the note, the
// ships chips and the guide link. Both cards hold their contents 24 in from
// every edge (CARD_INSET), so like parts match.
export function SelfHostSection() {
  const copy = SELF_HOST;
  return (
    <Section id="self-host" labelledBy="self-host-heading">
      <div data-grid="self-host" className="ln-grid gap-y-8">
        <div className="col-span-full mb-2 min-[744px]:mb-4 min-[1180px]:col-[1/8]">
          <SectionHeader
            eyebrow={copy.eyebrow}
            title={keepDash(copy.title)}
            subtitle={keepDash(copy.subtitle)}
            titleId="self-host-heading"
          />
        </div>
        <Reveal
          media
          data-testid="selfhost-snippet"
          className="col-span-full flex min-w-0 min-[1180px]:col-[1/8]"
        >
          <CodeSnippet tabs={copy.tabs} className="w-full">
            <p className={ty("caption")}>{copy.note}</p>
            <div className="flex flex-wrap items-center gap-2">
              <span className={ty("caption")}>Ships</span>
              <ul className="m-0 flex list-none flex-wrap gap-2 p-0">
                {copy.ships.map((name) => (
                  <li key={name}>
                    <Pill>
                      <code className="font-ln-mono">{name}</code>
                    </Pill>
                  </li>
                ))}
              </ul>
            </div>
            <LandingButton
              variant="ghost"
              edge
              href={GITBOOK_DEPLOYMENT_URL}
              target="_blank"
              rel="noreferrer"
              onClick={() => track("self_host_click", { section: "self-host" })}
            >
              {copy.guide}
            </LandingButton>
          </CodeSnippet>
        </Reveal>
        <Reveal
          media
          step={1}
          data-testid="selfhost-map"
          className={clsx(
            "col-span-full flex min-w-0 items-center rounded-[20px] border border-ln-line bg-ln-raised min-[1180px]:col-[8/13]",
            CARD_INSET,
          )}
        >
          <ArchitectureDiagram />
        </Reveal>
      </div>
    </Section>
  );
}
