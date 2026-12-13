"use client";

import { useEffect } from "react";
import { N_ } from "@/i18n/marker";
import { track } from "@/controllers/use-analytics";
import { GITBOOK_DEPLOYMENT_URL, SELF_HOST } from "../open-source-content";
import { ty } from "../landing-type";
import { Reveal } from "../motion/Reveal";
import { LandingButton, LandingPill, Section, SectionHeader } from "../parts";
import { ArchitectureDiagram } from "./ArchitectureDiagram";
import { NODES, iconSrc } from "./architecture/services";
import { CodeSnippet } from "./CodeSnippet";
import { keepDash } from "./dash";
import { OBJECTS } from "../landing-objects";

// Self-Host (spec C85 P11b), header pattern B: the copy in cols 1 to 7, 48
// below it the code card across the content, 32, then the architecture map
// (C89, the illustrated map, which draws its own card and picks its layout
// from its width) across the content, so from 1024 it has the room for its
// wide layout and never draws the phone's bands on a desktop (C84, C87). The
// code card holds the tabs, the commands, the note, the ships chips and the
// guide link, 24 in from every edge (CARD_INSET).
export function SelfHostSection() {
  const copy = SELF_HOST;
  // the map's illustrations are fetched while the section is still two screens away, so no tile is blank when the map arrives
  useEffect(() => {
    const section = document.getElementById("self-host");
    if (!section || typeof IntersectionObserver !== "function") return;
    const seen = new IntersectionObserver(
      ([entry]) => {
        if (!entry.isIntersecting) return;
        seen.disconnect();
        for (const icon of new Set(NODES.map((node) => node.icon)))
          for (const dark of [false, true]) {
            const image = new Image();
            image.src = iconSrc(icon, dark);
          }
      },
      { rootMargin: "200% 0px 200% 0px" },
    );
    seen.observe(section);
    return () => seen.disconnect();
  }, []);
  return (
    <Section
      id="self-host"
      ground="sand"
      objects={OBJECTS.selfHost}
      screen
      labelledBy="self-host-heading"
    >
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
          className="col-span-full flex min-w-0"
        >
          <CodeSnippet tabs={copy.tabs} className="w-full">
            <p className={ty("caption")}>{copy.note}</p>
            <div className="flex flex-wrap items-center gap-2">
              <span className={ty("caption")}>{N_("Ships")}</span>
              <ul className="m-0 flex list-none flex-wrap gap-2 p-0">
                {copy.ships.map((name) => (
                  <li key={name}>
                    <LandingPill tone="neutral">
                      <code className="font-ln-mono">{name}</code>
                    </LandingPill>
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
          className="col-span-full flex min-w-0"
        >
          <ArchitectureDiagram />
        </Reveal>
      </div>
    </Section>
  );
}
