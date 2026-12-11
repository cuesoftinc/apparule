"use client";

import clsx from "clsx";
import { track } from "@/controllers/use-analytics";
import { TRY_CLOUD_HREF } from "@/lib/cloud";
import { FINAL_CALL } from "../open-source-content";
import { ty } from "../landing-type";
import { Reveal } from "../motion/Reveal";
import { LandingButton, Section } from "../parts";
import { OBJECTS } from "../landing-objects";

// Final call (spec C85 P11e): the page's second ending, a full-bleed band on
// the accent tint like Get the App, centred: the title in the section role
// (balanced, two lines at 1440), 32, Try Cloud and Self Host 16 apart (one
// column on phones), 24, then the MIT line.
export function FinalCallSection() {
  return (
    <Section
      ground="purple"
      objects={OBJECTS.finalCall}
      screen
      labelledBy="final-call-heading"
    >
      <Reveal
        data-testid="final-call"
        className="flex flex-col items-center text-center"
      >
        <h2 id="final-call-heading" className={ty("section")}>
          {FINAL_CALL.title}
        </h2>
        <div className="mt-8 flex w-full flex-col gap-4 min-[744px]:w-auto min-[744px]:flex-row">
          <LandingButton
            href={TRY_CLOUD_HREF}
            onClick={() => track("try_cloud_click", { section: "final-cta" })}
          >
            {FINAL_CALL.cloud}
          </LandingButton>
          <LandingButton
            variant="secondary"
            href="#self-host"
            onClick={() => track("self_host_click", { section: "final-cta" })}
          >
            {FINAL_CALL.selfHost}
          </LandingButton>
        </div>
        <p className={clsx(ty("caption"), "mt-6")}>{FINAL_CALL.note}</p>
      </Reveal>
    </Section>
  );
}
