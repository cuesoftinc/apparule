"use client";

import clsx from "clsx";
import { track } from "@/controllers/use-analytics";
import { GITBOOK_DEPLOYMENT_URL, SELF_HOST } from "../open-source-content";
import { ty } from "../landing-type";
import { Reveal } from "../motion/Reveal";
import { LandingButton, Section, SectionHeader } from "../parts";
import { ArchitectureDiagram } from "./ArchitectureDiagram";
import { CodeSnippet } from "./CodeSnippet";

// Self-Host: header, the Docker Compose | Helm snippet with its notes and guide link, and the architecture card beside it from lg.
export function SelfHostSection() {
  const copy = SELF_HOST;
  return (
    <Section id="self-host" tone="surface" labelledBy="self-host-heading">
      <div className="flex flex-col gap-10">
        <div className="max-w-[720px]">
          <SectionHeader
            eyebrow={copy.eyebrow}
            title={copy.title}
            subtitle={copy.subtitle}
            titleId="self-host-heading"
          />
        </div>
        <div className="grid items-start gap-6 lg:grid-cols-[minmax(0,1fr)_400px] lg:gap-10">
          <div className="flex min-w-0 flex-col items-start gap-4">
            <div data-testid="selfhost-snippet" className="w-full">
              <CodeSnippet tabs={copy.tabs} />
            </div>
            <div className="flex flex-col gap-1">
              <p className={ty("caption")}>{copy.note}</p>
              <p className={ty("caption")}>
                Ships{" "}
                {copy.ships.map((name, index) => (
                  <span key={name}>
                    {index > 0 ? " · " : null}
                    <code>{name}</code>
                  </span>
                ))}
              </p>
            </div>
            <LandingButton
              variant="ghost"
              className="-ml-5"
              href={GITBOOK_DEPLOYMENT_URL}
              target="_blank"
              rel="noreferrer"
              onClick={() => track("self_host_click", { section: "self-host" })}
            >
              {copy.guide}
            </LandingButton>
          </div>
          <Reveal
            className={clsx(
              "rounded-[20px] border border-ln-line bg-ln-raised p-6",
            )}
          >
            <ArchitectureDiagram />
          </Reveal>
        </div>
      </div>
    </Section>
  );
}
